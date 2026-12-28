// Runs inside JavaScriptCore. Swift does the network calls; this picks and parses the lyrics.
import { cleanTitle, pickBest, parseLRC, parseLyricsfile, withGaps } from './lyrics.js';
import { load, FAILSAFE_SCHEMA } from './js-yaml.mjs';

globalThis.cleanTitle = cleanTitle;
globalThis.chooseLyrics = (exactJSON, searchJSON, trackJSON) => {
  const track = JSON.parse(trackJSON), exact = exactJSON ? JSON.parse(exactJSON) : null;
  const best = pickBest([...(exact ? [exact] : []), ...(searchJSON ? JSON.parse(searchJSON) : [])], track) || exact;
  if (!best) return JSON.stringify({ kind: 'none', lines: [] });
  if (Math.abs(best.duration - track.duration / 1000) <= 2.5) {
    let lines = [];
    if (best.hasWordSync && best.lyricsfile) try { lines = parseLyricsfile(load(best.lyricsfile, { schema: FAILSAFE_SCHEMA })); } catch {}
    if (!lines.length) lines = parseLRC(best.syncedLyrics);
    lines = withGaps(lines);
    if (lines.length) return JSON.stringify({ kind: 'synced', lines });
  }
  if (best.plainLyrics) return JSON.stringify({ kind: 'plain', lines: best.plainLyrics.split(/\r?\n/).map(text => ({ text, start: 0, end: 0 })) });
  return JSON.stringify({ kind: best.instrumental ? 'instrumental' : 'none', lines: [] });
};
