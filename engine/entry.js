// Runs inside JavaScriptCore. Swift does the network calls; this picks and parses the lyrics.
import { cleanTitle, pickBest, parseLRC, parseLyricsfile, withGaps } from './lyrics.js';
import { trusted } from './agree.js';
import { load, FAILSAFE_SCHEMA } from './js-yaml.mjs';

globalThis.cleanTitle = cleanTitle;
// Which of the songs Music saved is this one? -1 if none.
globalThis.pickSaved = (songsJSON, trackJSON) => { const songs = JSON.parse(songsJSON); return songs.indexOf(pickBest(songs, JSON.parse(trackJSON))); };
globalThis.addGaps = linesJSON => JSON.stringify(withGaps(JSON.parse(linesJSON)));
globalThis.chooseLyrics = (exactJSON, searchJSON, trackJSON) => {
  const track = JSON.parse(trackJSON), exact = exactJSON ? JSON.parse(exactJSON) : null;
  const found = [...(exact ? [exact] : []), ...(searchJSON ? JSON.parse(searchJSON) : [])];
  const best = pickBest(trusted(found.filter(r => pickBest([r], track)), track.duration / 1000), track) || exact;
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
