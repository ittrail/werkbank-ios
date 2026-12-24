/** Schriftfarben, wie xterm.js sie für den Mindestkontrast nachrechnet: `node --experimental-transform-types kontrast.mjs` schreibt die Vorlage dafür. */
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

// Color.ts steht nicht in der ausgelieferten Fassung, aber bei den Quellen im Paket; sein einziger Import sind Typen
const src = readFileSync(new URL('node_modules/@xterm/xterm/src/common/Color.ts', import.meta.url), 'utf8').replace(/^import .*$/m, '');
const file = join(mkdtempSync(join(tmpdir(), 'kontrast-')), 'Color.ts');
writeFileSync(file, src);
const { rgba } = await import(file);

let s = 7;
const next = () => (s = (Math.imul(s, 1103515245) + 12345) >>> 0) >>> 8;
const hex = (n) => (n >>> 0).toString(16).padStart(6, '0'), rows = [];
for (let i = 0; i < 600; i++) {
  const bg = i % 3 ? next() & 0xffffff : 0x141b17, fg = next() & 0xffffff, ratio = i % 4 ? 4.5 : 2.25;
  const r = rgba.ensureContrastRatio(((bg << 8) | 0xff) >>> 0, ((fg << 8) | 0xff) >>> 0, ratio);
  rows.push(`${hex(bg)} ${hex(fg)} ${ratio} ${hex(r === undefined ? fg : r >>> 8)}`);
}
writeFileSync(new URL('../Tests/TerminalKernTests/Vorlagen/kontrast.txt', import.meta.url), rows.join('\n') + '\n');
console.log(rows.length, 'Farbpaare');
