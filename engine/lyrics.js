// Picking and parsing lyrics from LRCLIB.
const GAP_MS = 4500; // shorter silences don't get the "..." interlude

export function cleanTitle(title) {
  return title
    .replace(/\s*[([](?:feat\.?|ft\.?|with)\s[^)\]]*[)\]]/gi, '')
    .replace(/\s+-\s+(?:.*\b(?:remaster(?:ed)?|version|edit|mix|mono|stereo)\b.*|(?:feat|ft)\..*)$/i, '')
    .trim() || title;
}

export function parseLRC(text) {
  const lines = [];
  for (const raw of (text || '').split(/\r?\n/)) {
    const stamps = [...raw.matchAll(/\[(\d+):(\d+(?:\.\d+)?)\]/g)];
    if (!stamps.length) continue;
    const words = raw.replace(/\[\d+:\d+(?:\.\d+)?\]/g, '').trim();
    for (const s of stamps) lines.push({ start: Math.round((+s[1] * 60 + +s[2]) * 1000), text: words });
  }
  return lines.sort((a, b) => a.start - b.start);
}

// `doc` is LRCLIB's lyricsfile, already read from YAML with every value left as a string.
export function parseLyricsfile(doc) {
  return (doc?.lines || [])
    .filter(l => l.start_ms != null && Number.isFinite(+l.start_ms))
    .map(l => {
      const line = { start: +l.start_ms, text: String(l.text ?? '').trim() };
      if (l.end_ms != null && Number.isFinite(+l.end_ms)) line.end = +l.end_ms;
      const words = (l.words || []).filter(w => Number.isFinite(+w.start_ms));
      if (words.length) line.words = words.map((w, i) => ({
        text: String(w.text ?? ''),
        start: +w.start_ms,
        end: w.end_ms != null ? +w.end_ms : words[i + 1] ? +words[i + 1].start_ms : line.end ?? +w.start_ms + 500,
      }));
      return line;
    })
    .sort((a, b) => a.start - b.start);
}

// Gives every line an end, and turns long silences into gap entries.
export function withGaps(lines) {
  const out = [];
  let quietFrom = 0;
  for (let i = 0; i < lines.length; i++) {
    const l = lines[i];
    if (!l.text) continue;
    if (l.start - quietFrom >= GAP_MS) out.push({ gap: true, start: quietFrom, end: l.start });
    const next = lines[i + 1];
    const end = l.end ?? next?.start ?? l.start + 5000;
    out.push({ ...l, end });
    quietFrom = Math.max(quietFrom, end);
  }
  return out;
}

const norm = s => (s || '').normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^\p{L}\p{N}]+/gu, '');

// Timed lyrics are only trustworthy when the recording is the same length.
export function pickBest(results, track) {
  const title = norm(cleanTitle(track.title)), artist = norm(track.artist);
  let best = null, bestScore = 0;
  for (const r of results) {
    const t = norm(cleanTitle(r.trackName || '')), a = norm(r.artistName);
    if (t !== title || !a || !(a.includes(artist) || artist.includes(a))) continue;
    const off = Math.abs(r.duration - track.duration / 1000);
    const timed = off <= 2.5 && r.syncedLyrics;
    const score = timed ? (r.hasWordSync ? 30 : 20) - off
      : r.plainLyrics ? 5 : r.instrumental && off <= 2.5 ? 2 : 0;
    if (score > bestScore) { best = r; bestScore = score; }
  }
  return best;
}
