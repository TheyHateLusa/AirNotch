import { parseLRC } from './lyrics.js';

const median = a => a.sort((x, y) => x - y)[a.length >> 1];

// Start time of every sung line, keyed by its words and how many times they have come up.
function marks(record) {
  const seen = {}, out = new Map();
  for (const l of parseLRC(record.syncedLyrics)) {
    const key = l.text.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, '');
    if (key) out.set(key + (seen[key] = (seen[key] || 0) + 1), l.start);
  }
  return out;
}

function agree(a, b) {
  const gaps = [...a].filter(([k]) => b.has(k)).map(([k, t]) => Math.abs(t - b.get(k)));
  return gaps.length >= Math.min(a.size, b.size) / 2 && median(gaps) <= 400;
}

// Drops timed versions that most other versions of the same length disagree with.
// Identical copies count once, so one bad upload can't win by being reposted.
export function trusted(records, seconds) {
  const timed = records.filter(r => r.syncedLyrics && Math.abs(r.duration - seconds) <= 2.5);
  const unique = [...new Map(timed.map(r => [r.syncedLyrics, marks(r)]))];
  if (unique.length < 3) return records;
  const votes = new Map(unique.map(([text, m]) => [text, unique.filter(([t, n]) => t !== text && agree(m, n)).length]));
  const top = Math.max(...votes.values());
  if (!top) return records;
  return records.filter(r => !votes.has(r.syncedLyrics) || votes.get(r.syncedLyrics) >= top * 0.6);
}
