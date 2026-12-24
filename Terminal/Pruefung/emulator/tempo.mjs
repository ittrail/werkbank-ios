/** node tempo.mjs: Eingaben für die Zeitmessung nach tempo/, 5 MB Gewöhnliches und 256 KB Böswilliges. Dann Tempo.kt oder `lauf tempo`. */
import { mkdirSync, writeFileSync, readFileSync } from 'node:fs'; mkdirSync('tempo', { recursive: true });
const E = '\x1b[', MB = 1 << 20, fill = (n, f) => { const a = []; let k = 0; for (let i = 0; k < n; i++) { const s = Buffer.from(f(i)); a.push(s); k += s.length; } return Buffer.concat(a).subarray(0, n); }, w = (n, b) => writeFileSync(`tempo/${n}.bin`, b);
const text = 'Die Prüfung läuft, src/main.rs:42 warning: unused variable `größe` ';
w('a-log', fill(5 * MB, (i) => `${E}3${i % 8}m[${i}]${E}0m ${text}${'x'.repeat(i % 60)}\r\n`));
const ink = JSON.parse(readFileSync('mitschnitte/ink80.json', 'utf8')).steps.filter((s) => typeof s === 'string').join('');
w('b-ink', fill(5 * MB, () => ink));
w('c-einezeile', fill(5 * MB, (i) => `{"k${i}":"https://example.com/a/${i}",`));
w('d-farben', fill(5 * MB, (i) => `${E}38;2;${i & 255};${i >> 3 & 255};90m${E}48;2;9;${i & 127};30m▀`));
w('e-breit', fill(5 * MB, (i) => `日本語 👩‍💻 e\u0301 한국어 ✳️ ${i} \r\n`));
w('f-nurumbruch', Buffer.alloc(5 * MB, '\n'));
const Q = 256 * 1024;
for (const [n, s] of Object.entries({ rep: 'a\x1b[65535b', repkurz: 'a\x1b[9999b', repbreit: '日\x1b[65535b', repbeizeichen: 'e' + '\u0301'.repeat(8) + '\x1b[65535b', reset: '\x1bc', decaln: '\x1b#8', altwechsel: '\x1b[?1049h\x1b[?1049l', loeschen: 'a\x1b[2J', verlauf: 'a\x1b[3J', rolleRunter: '\x1b[999T', rolleHoch: '\x1b[999S', zeilenRein: '\x1b[999L', zeichenRein: '\x1b[999@', ruecklauf: '\x1bM', tab: '\x1b[999I', softreset: '\x1b[!p', farbfrage: '\x1b]4;1;?\x07', farbsetzen: '\x1b]4;1;#abc\x07', farbeZurueck: '\x1b]104\x07', titel: '\x1b]2;' + 't'.repeat(900) + '\x07', links: '\x1b]8;id=1;http://a.b/\x07a', linksviele: null, dcs: '\x1bP$qm\x1b\\', oscoffen: null, beizeichen: null, einfuegemodus: '\x1b[4hab' }))
  w('x-' + n, s ? fill(Q, () => s) : n === 'linksviele' ? fill(Q, (i) => `\x1b]8;;http://a.b/${i}\x07a`) : n === 'oscoffen' ? Buffer.concat([Buffer.from('\x1b]2;'), Buffer.alloc(5 * MB, 'x')]) : Buffer.concat([Buffer.from('e'), fill(MB, () => '\u0301')]));
