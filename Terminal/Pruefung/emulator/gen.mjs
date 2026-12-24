/** Fälle mit fester Saat. fall(saat) liefert immer denselben. Die Art hängt an saat % 10. */
import { existsSync, readFileSync, readdirSync } from 'node:fs';
const E = '\x1b', CSI = E + '[';
export function random(seed) {
  let a = (seed * 2654435761) >>> 0;
  const next = () => { a = (a + 0x6d2b79f5) | 0; let t = Math.imul(a ^ (a >>> 15), 1 | a); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
  const int = (a, b) => a + Math.floor(next() * (b - a + 1));
  return { next, int, pick: (l) => l[int(0, l.length - 1)], chance: (p) => next() < p };
}
const GLYPHS = ['a', 'b', 'Z', ' ', '  ', '0', '~', '─', '│', '╭', '█', '░', '日', '本', '한', 'ｆ', 'ﾊ', '🚠', '😀', '🧪', '🪛', '🫠', '👷‍♀️', '👨‍👩‍👧‍👦', '👍🏿', '🇦🇹', '🇨', '❤️', '✳️', '⚠️', '1️⃣', '⏺', '⎿', '❯', 'é', 'e\u0301', '\u0301', '\u0308\u0301', 'ö', 'ß', 'กำ', 'नि', 'ش', '\u200b', '\u200d', '\u200e', '\ufe0f', '\ufe0e', '\u00ad', '\ufeff', '\u3000', '\u2028', '\ufffd', '\uffff', '\u{10ffff}', '\u{e0100}', '\u{1fae8}', '\u1160', '\ue0b0', '\u{20000}', '\u007f'];
const WORDS = ['Die Raupe', ' steht ', 'npm run test', 'C:\\Projects\\seilbahn', 'server/alarm/store.ts', '────────', '│ ', '漢字かな', '⏺ ', 'https://example.com/a?b=c', 'x'.repeat(30), '            '];
/** Alles, was eines der drei Terminals kennt, und Nachbarn davon */
const PLAIN = '@ABCDEFGHIJKLMPSTXZ`abcdefghlmnrsuqpt'.split('');
const SPECIAL = ['?J', '?K', '?h', '?l', '?n', '>c', '=c', '!p', ' q', '"q', '$p', '?$p', ' @', ' A', "'}", "'~", '>q', '?u', '>u', '<u', '=u', '>m', '?m', '$x', '$r', '$z', '&w', '#p', '#q', '*x', '"p', '?W', '?r', '?s', ' t', '!!p', '?  q', '$$$p'];
const PRIVATE = [1, 2, 3, 4, 5, 6, 7, 8, 9, 12, 25, 40, 45, 47, 66, 67, 69, 1000, 1001, 1002, 1003, 1004, 1005, 1006, 1007, 1015, 1016, 1047, 1048, 1049, 2004, 2026, 2031, 9001];
const COLOURS = ['?', 'rgb:12/34/56', 'rgb:1/2/3', 'rgb:fff/000/abc', 'rgb:1234/5678/9abc', '#123', '#102030', '#111222333', '#111122223333', '#12', '#1234', 'rgb:1/22/333', 'rgb:/1/2', 'rgb:1/2', 'rgb:g/1/2', 'red', '', 'RGB:FF/00/FF', 'rgb:1/2/3/4', 'rgba:1/2/3/4', '# 12', 'rgb:+1/-1/01', 'rgb:１/２/３', '#ＡＢＣ', 'rgb:٣/٣/٣', '#0x10x1', 'rgb: 1/ 2/ 3', '\u0130', 'rgb:12345/12345/12345'];

export function maker(r, cols, rows) {
  const num = () => r.pick([() => '', () => '0', () => '1', () => '2', () => '3', () => String(r.int(0, 9)), () => String(r.int(0, cols + 2)), () => String(r.int(0, rows + 2)), () => String(r.int(0, 2 * cols)), () => r.pick(['99', '999', '65535', '65536', '2147483647', '2147483648', '4294967295', '4294967296', '99999999999999999999', '-1', '007'])])();
  const small = () => r.pick(['', '0', '1', '2', '3', String(r.int(0, 9)), String(r.int(0, cols + 1)), String(r.int(0, rows + 1))]);
  const text = (n = 12) => { let s = ''; for (let i = r.int(1, n); i > 0; i--) s += r.pick(r.chance(0.2) ? WORDS : GLYPHS); return s; };
  const colour = () => { const c = r.pick(['38', '48', '58']), b = () => String(r.int(0, 255)); return r.pick([
    () => `${c};5;${b()}`, () => `${c};2;${b()};${b()};${b()}`, () => `${c}:2:${b()}:${b()}:${b()}`, () => `${c}:2::${b()}:${b()}:${b()}`, () => `${c}:5:${b()}`, () => `${c};2;${b()};${b()}`, () => `${c};5`, () => c,
    () => `${c};2`, () => `${c}:2`, () => `${c}:2:1:2:3:4:5:6:7`, () => `${c};2:${b()}:${b()}:${b()}`, () => `${c};5:${b()}`, () => `${c};2;${b()}:${b()};${b()}`, () => `${c};2;1;2;3:4`, () => `${c};2;1;2:3:4:5:6`, () => `${c};5;1:2`, () => `${c}:5`, () => `${c}:`, () => `${c}::`, () => `${c};;5;3`, () => `${c}:2:300:-1:999`, () => `${c}:1`, () => `${c}:3:1:2:3`, () => `${c};5;999`, () => `${c}:6:1`,
  ])(); };
  const attr = () => r.pick([() => r.pick(['0', '', '1', '2', '3', '4', '5', '6', '7', '8', '9', '21', '22', '23', '24', '25', '27', '28', '29', '39', '49', '53', '55', '59', '10', '26', '51', '73', '221', '225']), () => String(r.int(30, 37)), () => String(r.int(40, 47)), () => String(r.int(90, 97)), () => String(r.int(100, 107)), colour, colour, () => `4:${r.int(0, 7)}`, () => '4:', () => '4:3:2', () => `${r.int(0, 60)}:${r.int(0, 9)}`, num])();
  const sgr = () => `${CSI}${Array.from({ length: r.pick([1, 1, 1, 2, 3, 5, 8, 34, 40]) }, attr).join(r.chance(0.05) ? ':' : ';')}m`;
  const params = (n = small) => Array.from({ length: r.pick([0, 1, 1, 1, 2, 2, 3, 40]) }, n).join(r.chance(0.07) ? ':' : ';');
  const osc = (s) => `${E}]${s}${r.pick(['\x07', E + '\\', E + '\\', '\x07', '\x9c', '\x18', '\x1a', ''])}`;
  const special = (n) => { const f = r.pick(SPECIAL), m = /^[?>=<]/.test(f) ? 1 : 0; return `${CSI}${f.slice(0, m)}${params(n)}${f.slice(m)}`; };
  const hardAttr = () => { const n = r.int(1, 40); let s = ''; for (let i = 0; i < n; i++) s += r.pick(['38', '48', '58', '2', '5', '4', '1', '', '255', '3', '0']) + r.pick([';', ';', ':', ':', '::', ';;']); return `${CSI}${s}${r.pick(['', '1', '7'])}m`; };
  return {
    text, num, small, sgr, osc,
    any: (n = small) => r.pick([
      text, text, text, text, text, sgr, sgr, sgr,
      () => r.pick(['\r\n', '\r\n', '\n', '\r', '\b', '\t', '\v', '\f', '\x0e', '\x0f', '\x07', '\0', '\n\n\n', '\b\b\b', '\t\t']),
      () => ('\r\n' + text()).repeat(r.int(1, 8)),
      () => `${CSI}${n()};${n()}H`, () => `${CSI}${n()};${n()}H`,
      () => `${CSI}${params(n)}${r.pick(PLAIN)}`, () => `${CSI}${n()}${r.pick(PLAIN)}`, () => `${CSI}${n()}${r.pick(PLAIN)}`, () => `${CSI}${n()}${r.pick('LMST@PXJKb'.split(''))}`,
      () => special(n), () => special(n),
      () => `${CSI}${n()};${n()}r`, () => `${CSI}r`,
      () => `${CSI}?${r.pick(PRIVATE)}${r.pick(['h', 'l'])}`, () => `${CSI}?${r.pick(PRIVATE)}${r.pick(['h', 'l'])}`, () => `${CSI}?${r.pick([6, 7, 45])}${r.pick(['h', 'h', 'l'])}`, () => `${CSI}?${r.pick(PRIVATE)};${r.pick(PRIVATE)}${r.pick(['h', 'l'])}`, () => `${CSI}?${r.pick(PRIVATE)}$p`,
      () => `${CSI}?${r.pick([47, 1047, 1049, 1049])}${r.pick(['h', 'h', 'l'])}`,
      () => `${CSI}${r.pick([4, 20, 2, 12])}${r.pick(['h', 'l', '$p'])}`,
      () => E + r.pick(['7', '8', 'D', 'E', 'H', 'M', '=', '>', 'n', 'o', '|', '}', '~', 'c', 'N', 'O', 'Z', '6', '9', 'l', 'm', '#8', '#3', '#6', '%G', '%@', ' F', '(0', '(B', ')0', '*0', '+0', '-A', '.A', '/A', '(A', '(K', '(%5', '(1', '((0', '(\x01']),
      () => osc(`8;${r.pick(['', 'id=1', 'id=2', 'x=1:id=1', 'id=', ' '])};${r.pick(['', 'https://a.example', 'https://b.example/?a=1;b=2', 'file:///C:/x'])}`),
      () => osc(`${r.pick(['0', '1', '2', '7', '9', '133', '1337', '777', '52', '', '00', '02', 'x'])};${text(4)}`),
      () => osc(`4;${r.pick(['0', '1', '255', '256', '', '-1', '1x'])};${r.pick(COLOURS)}${r.chance(0.3) ? `;2;${r.pick(COLOURS)}` : ''}`),
      () => osc(`${r.pick(['10', '11', '12', '13', '19'])};${r.pick(COLOURS)}${r.chance(0.3) ? `;${r.pick(COLOURS)};${r.pick(COLOURS)}` : ''}`),
      () => osc(r.pick(['104', '104;', '104;1', '104;1;2;x', '110', '111', '112', '110;', '111;x', '105', '4', '8', '10', '8;', '4;', '11;'])),
      () => `${E}P${r.pick(['$q', '1;2|', '+q', 'q', '1$q', '=1s', '', '>|'])}${r.pick(['m', 'r', '"q', '"p', ' q', 'x', '', text(3), 'm\0', '544e'])}${r.pick([E + '\\', E + '\\', '\x9c', '\x18', ''])}`,
      () => r.pick([`${CSI}12;`, `${CSI}?`, `${E}]0;abc`, `${E}Pxyz`, `${E}_apc${E}\\`, `${E}^pm${E}\\`, `${E}Xsos${E}\\`, `${CSI}<1h`, `${E}(`, `${CSI}1;2<m`, '\x9b3m', '\x84', '\x85', '\x8d', '\x88', '\x90', '\x9d0;t\x07', '\x18', '\x1a', E, E + E, `${E}]`, `${E}]8`, `${E}]\x07`, `${CSI}3\n1m`, `${CSI}\x7f5m`, `${CSI}1 2q`]),
    ])(),
    hardAttr, params, special,
  };
}
/** Zerschneidet Bytes an beliebigen Stellen, auch mitten im Zeichen */
export function split(r, bytes, mean) {
  if (!mean) return [bytes];
  const out = []; let i = 0;
  while (i < bytes.length) { const n = Math.min(bytes.length - i, r.chance(0.3) ? 1 : r.int(1, mean * 2)); out.push(bytes.subarray(i, i + n)); i += n; }
  return out;
}
const bytesOf = (s) => Buffer.from(s, 'utf8');
/** latin1: Steuerzeichen als rohe Bytes, also auch ungültiges UTF-8 */
function dirt(r) {
  return r.pick([
    () => Buffer.from(Array.from({ length: r.int(1, 12) }, () => r.int(0, 255))),
    () => Buffer.from(r.pick([[0xc3], [0xe2, 0x82], [0xf0, 0x9f, 0x98], [0xc0, 0x80], [0xed, 0xa0, 0x80], [0xed, 0xb0, 0x80], [0xf4, 0x90, 0x80, 0x80], [0xf8, 0x88, 0x80, 0x80, 0x80], [0xff], [0xfe], [0x80], [0xbf, 0xbf], [0xe0, 0x80, 0x80], [0xf0, 0x80, 0x80, 0x80], [0xef, 0xbb, 0xbf], [0x9b, 0x33, 0x31, 0x6d], [0xc2, 0x9b, 0x33, 0x31, 0x6d], [0xc1, 0x41], [0xe1, 0x41, 0x42], [0xf1, 0x80, 0x41], [0xc2]])),
    () => Buffer.from(Array.from({ length: r.int(1, 6) }, () => r.pick([0xc2, 0xe2, 0xf0, 0x80, 0x9f, 0x98, 0x41, 0x1b, 0x5b]))),
  ])();
}
const dir = new URL('./mitschnitte/', import.meta.url);
let taped;
function tapes() { return taped ??= existsSync(dir) ? readdirSync(dir).filter((f) => f.endsWith('.json')).sort().map((f) => { const j = JSON.parse(readFileSync(new URL(f, dir), 'utf8')); return { name: f, cols: j.cols, rows: j.rows, bytes: Buffer.concat(j.steps.filter((s) => typeof s === 'string').map((s) => Buffer.from(s, j.latin1 ? 'latin1' : 'utf8'))) }; }) : []; }

export function fall(seed) {
  const r = random(seed), kind = seed % 10;
  // 1..3 Zeilen und 2..5 Spalten sind Grenzfälle, die eigens oft vorkommen
  let cols = r.pick([() => r.int(1, 6), () => r.int(5, 24), () => r.int(5, 24), () => r.int(20, 90)])(), rows = r.pick([() => r.int(1, 4), () => r.int(3, 14), () => r.int(3, 14), () => r.int(10, 40)])();
  const f = { cols: Math.max(2, cols), rows, scrollback: r.pick([1, 2, 5, 12, 40, 200, 1000]), conpty: r.chance(0.5), steps: [] };
  const size = () => { cols = r.chance(0.7) ? r.pick([() => r.int(1, 6), () => r.int(5, 30), () => r.int(20, 100), () => cols + r.int(-2, 2)])() : cols; rows = r.chance(0.6) ? r.pick([() => r.int(1, 4), () => r.int(3, 20), () => r.int(10, 45), () => rows + r.int(-2, 2)])() : rows; cols = Math.max(2, cols); rows = Math.max(1, rows); return [cols, rows]; };
  const add = (b, mean) => f.steps.push(...split(r, b, mean));
  if (kind === 8 && tapes().length) {
    // Mitschnitt echter Programme: Ausschnitte, Fehler darin, Größenwechsel dazwischen
    const t = r.pick(tapes()); cols = f.cols = t.cols; rows = f.rows = t.rows; f.scrollback = r.pick([5, 40, 1000]);
    let b = t.bytes; const from = r.chance(0.4) ? 0 : r.int(0, b.length); b = Buffer.from(b.subarray(from, from + r.int(200, 6000)));
    for (let n = r.pick([0, 0, 1, 3, 20]); n > 0 && b.length; n--) { const at = r.int(0, b.length - 1); r.pick([() => { b[at] = r.int(0, 255); }, () => { b = Buffer.concat([b.subarray(0, at), b.subarray(at + r.int(1, 40))]); }, () => { b = Buffer.concat([b.subarray(0, at), bytesOf(maker(r, cols, rows).any()), b.subarray(at)]); }])(); }
    const parts = split(r, b, r.pick([0, 3, 60, 500]));
    if (r.chance(0.5)) for (let n = r.int(1, 4); n > 0; n--) parts.splice(r.int(0, parts.length), 0, size());
    f.steps = parts; return f;
  }
  const rounds = r.int(1, kind < 6 ? 4 : 8);
  for (let k = 0; k < rounds; k++) {
    const m = maker(r, cols, rows), list = [];
    for (let i = r.int(1, kind < 3 ? 6 : 25); i > 0; i--) {
      if (kind === 5) list.push(r.chance(0.35) ? dirt(r) : bytesOf(m.any()));
      else if (kind === 6) list.push(bytesOf(r.chance(0.3) ? m.any(m.num) : r.chance(0.2) ? m.hardAttr() + 'x' : m.any()));
      else if (kind === 7) list.push(bytesOf(r.pick([() => m.hardAttr() + m.text(3), m.sgr, () => m.text(3)])()));
      else if (kind === 9) list.push(bytesOf(r.pick([() => m.text(40), () => m.text(40), () => '\r\n', () => m.any()])()));
      else list.push(bytesOf(m.any()));
    }
    add(Buffer.concat(list), r.pick([0, 0, 0, 2, 9, 40]));
    if (r.chance(0.5)) f.steps.push(null);
    if (r.chance(kind === 9 ? 0.9 : 0.4)) { f.steps.push(size()); if (r.chance(0.5)) f.steps.push(null); }
  }
  return f;
}
