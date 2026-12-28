import { test, expect } from 'bun:test';
import { trusted } from './agree.js';
const lrc = (shift, words = ['one', 'two', 'three', 'four']) => words.map((w, i) => `[00:${String(10 + i * 4 + shift).padStart(5, '0')}] ${w}`).join('\n');
const rec = (id, shift, extra) => ({ id, duration: 200, syncedLyrics: lrc(shift), ...extra });

test('drops the version that is out of step, even when it is reposted', () => {
  const kept = trusted([rec(1, 0), rec(2, 0.1), rec(3, 0.2), rec(4, 3), rec(5, 3), rec(6, 3)], 200);
  expect(kept.map(r => r.id)).toEqual([1, 2, 3]);
});
test('keeps everything when there is no majority to trust', () => {
  expect(trusted([rec(1, 0), rec(2, 3)], 200).length).toBe(2);
  expect(trusted([rec(1, 0), rec(2, 3), rec(3, 6)], 200).length).toBe(3);
});
test('leaves untimed and other-length versions alone', () => {
  const plain = { id: 9, duration: 200, syncedLyrics: null };
  expect(trusted([rec(1, 0), rec(2, 0), rec(3, 0.1), rec(4, 0.2), plain, rec(5, 9, { duration: 240 })], 200).map(r => r.id)).toEqual([1, 2, 3, 4, 9, 5]);
});
