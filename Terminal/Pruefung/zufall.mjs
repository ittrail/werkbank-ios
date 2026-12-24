/** Zufällige Ströme samt Abbild von xterm.js: `node zufall.mjs <ordner> <anzahl> [saat]`. Der Kern vergleicht sich damit in `testZufall`. */
import { mkdirSync, writeFileSync } from 'node:fs';
import { abbild } from './abbild.mjs';

const [dir, count = '500', seed = '1'] = process.argv.slice(2);
let s = +seed >>> 0;
const rnd = () => { s = (s + 0x6d2b79f5) >>> 0; let t = Math.imul(s ^ (s >>> 15), 1 | s); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
const int = (a, b) => a + Math.floor(rnd() * (b - a + 1)), pick = (a) => a[int(0, a.length - 1)], times = (n, f) => Array.from({ length: n }, f);


const WORDS = ['Die ', 'Raupe', ' steht', '. ', 'Größe', '   ', 'x', '─────', '│ ', '╭──╮', '█▓▒░', '漢字', 'かな', '😀', '👩🏽‍💻', '✳️', '⏺', '⎿ ', '❤️', '🇦🇹', 'é', 'ọ̈', '\u200b', '\u0301', '한국어', 'ｆｕ', '🧪', '🪛', '…', '„“', '\u00ad', 'กำ'];
const text = () => times(int(1, 12), () => pick(WORDS)).join('');
const n = (max) => pick(['', '', '0', '1', '2', '3', String(int(0, max)), String(int(0, max * 2))]);
const color = () => pick([() => `${int(30, 37)}`, () => `${int(90, 97)}`, () => `${int(40, 47)}`, () => `${int(100, 107)}`, () => `38;5;${int(0, 255)}`, () => `48;5;${int(0, 255)}`, () => `38;2;${int(0, 255)};${int(0, 255)};${int(0, 255)}`, () => `48;2;${int(0, 255)};${int(0, 255)};${int(0, 255)}`, () => `38:2::${int(0, 255)}:${int(0, 255)}:${int(0, 255)}`, () => `58:5:${int(0, 255)}`, () => `58;2;${int(0, 255)};1;2`, () => `38;5`, () => `48;2;1`])();
const sgr = () => `\x1b[${times(int(0, 4), () => pick([() => String(pick([0, 0, 1, 2, 3, 4, 5, 7, 8, 9, 21, 22, 23, 24, 25, 27, 28, 29, 39, 49, 53, 55, 59])), color, color, () => `4:${int(0, 6)}`])()).join(';')}m`;

function part(cols, rows) {
  const move = `\x1b[${int(1, rows)};${int(1, cols - 1)}H`;
  return pick([
    text, text, text, text, sgr, sgr,
    () => pick(['\r\n', '\r\n', '\n', '\r', '\b', '\t', '\v', '\x0e', '\x0f', '\x07']),
    () => `\r\n${text()}`.repeat(int(1, 6)),
    () => `\x1b[${n(rows)};${n(cols)}H`,
    () => `\x1b[${n(9)}${pick('ABCDEFGIZadeXP@LMST`'.split(''))}`,
    () => `\x1b[${pick(['', '0', '2'])}J`, () => `${move}\x1b[1J`, () => `\x1b[?${pick(['0', '1', '2'])}K`,
    () => `\x1b[${pick(['', '0', '1', '2'])}K`,
    () => `\x1b[${int(1, rows)};${int(1, rows)}r`, () => '\x1b[r',
    () => `\x1b[${pick([4, 20])}${pick(['h', 'l', 'l'])}`,
    () => `\x1b[?${pick([1, 6, 7, 7, 25, 45, 66, 1000, 1002, 1003, 1004, 1006, 1016, 2004, 2026, 9, 12])}${pick(['h', 'l'])}`,
    () => `\x1b[?${pick([47, 1047, 1049, 1049])}${pick(['h', 'l'])}`, () => `\x1b[?1048${pick(['h', 'l'])}`,
    () => pick(['\x1b7', '\x1b8', '\x1bD', '\x1bE', '\x1bM', '\x1bM', '\x1bH', '\x1b=', '\x1b>', '\x1b[s', '\x1b[u']),
    () => `\x1b[${n(3)}g`, () => `\x1b[${int(1, 5)}b`, () => `${text()}\x1b[${int(1, 12)}b`,
    () => `\x1b${pick(['(', ')', '*', '+'])}${pick(['0', 'B', 'K', 'A', '7'])}`, () => `\x1b${pick(['n', 'o', '|', '}', '~'])}`,
    () => `\x1b[${int(1, 4)} ${pick(['@', 'A', 'q'])}`, () => `\x1b[${int(1, 4)}'${pick(['}', '~'])}`,
    () => `\x1b[${int(0, 2)}"q`, () => `\x1b[?${pick(['J', 'K'])}`,
    () => pick(['\x1b[c', '\x1b[>c', '\x1b[5n', '\x1b[6n', '\x1b[?6n', `\x1b[?${pick([1, 6, 7, 25, 1049, 2004, 2026, 1006, 5])}$p`, '\x1b[4$p', '\x1bP$qm\x1b\\', '\x1bP$qr\x1b\\', '\x1bP$q q\x1b\\']),
    () => `\x1b]8;${pick(['', `id=${int(1, 3)}`])};${pick(['', 'https://example.com/a', 'https://example.com/b'])}${pick(['\x07', '\x1b\\'])}`,
    () => `\x1b]${pick([0, 1, 2, 9, 777])};${text().replace(/[\u0000-\u001f]/g, '')}${pick(['\x07', '\x1b\\', '\x18'])}`,
    () => pick(['\x1b[!p', '\x1b[?6l\x1b#8', '\x1bc\x1b[?25h\x1b[?12h\x1b[20l', '\x1b[3J']),
    () => pick(['\x1b[12;', '\x1b[?', '\x1b]0;abc', '\x1bPxyz', '\x1b_apc\x1b\\', '\x1b^pm\x1b\\', '\x1b[<1h', '\x1b[1$$x', '\x1b(', '\x1b[1;2<m', '\x9b3m', '\x84', '\x85', '\x8d', '\x7f', '\x18', '\x1a']),
  ])();
}

mkdirSync(dir, { recursive: true });
for (let i = 0; i < +count; i++) {
  let cols = int(4, 40), rows = int(2, 14);
  const strom = { cols, rows, steps: [], windows: rnd() < 0.5 };
  for (let k = int(1, 8); k > 0; k--) {
    strom.steps.push(times(int(1, 25), () => part(cols, rows)).join(''));
    if (rnd() < 0.4) { cols = rnd() < 0.7 ? int(4, 40) : cols; rows = rnd() < 0.6 ? int(2, 14) : rows; strom.steps.push([cols, rows]); }
  }
  const name = `${dir}/${String(i).padStart(5, '0')}`;
  writeFileSync(`${name}.strom`, JSON.stringify(strom)); writeFileSync(`${name}.abbild`, await abbild(strom));
}
console.log(`${count} Ströme`);
