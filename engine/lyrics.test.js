import { test, expect } from 'bun:test';
import { parseLRC, parseLyricsfile } from './lyrics.js';

test('line timing: repeated lines, any order, and tags that are not lyrics', () => {
  expect(parseLRC('[ar:Test Band]\r\n[00:20.50][01:05.00] Chorus\r\n\r\nno time\r\n[00:03] First\n[00:09.00]')).toEqual([
    { start: 3000, text: 'First' }, { start: 9000, text: '' }, { start: 20500, text: 'Chorus' }, { start: 65000, text: 'Chorus' },
  ]);
  expect([parseLRC(''), parseLRC(null)]).toEqual([[], []]);
});
test('word timing: fills in missing word ends, skips lines and words without a time', () => {
  const doc = { lines: [
    { start_ms: '5000', text: 'last' },
    { start_ms: '1000', end_ms: '3000', text: ' one two three ', words: [{ text: 'one ', start_ms: '1000' }, { text: 'two ', start_ms: '1500', end_ms: '1900' }, { text: 'lost', start_ms: 'x' }, { text: 'three', start_ms: '2000' }] },
    { text: 'no time' }, { start_ms: 'soon', text: 'bad time' },
  ] };
  expect(parseLyricsfile(doc)).toEqual([
    { start: 1000, end: 3000, text: 'one two three', words: [{ text: 'one ', start: 1000, end: 1500 }, { text: 'two ', start: 1500, end: 1900 }, { text: 'three', start: 2000, end: 3000 }] },
    { start: 5000, text: 'last' },
  ]);
  expect([parseLyricsfile(null), parseLyricsfile({})]).toEqual([[], []]);
});
