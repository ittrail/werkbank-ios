/** Schreibt die Vorlagen der Swift-Prüfungen neu: `node schreiben.mjs` (Ordner `../Tests/TerminalKernTests/Vorlagen`). */
import { mkdirSync, writeFileSync } from 'node:fs';
import { STROEME } from './stroeme.mjs';
import { abbild } from './abbild.mjs';

const dir = new URL('../Tests/TerminalKernTests/Vorlagen/', import.meta.url);
mkdirSync(dir, { recursive: true });
for (const s of STROEME) {
  writeFileSync(new URL(`${s.name}.strom`, dir), JSON.stringify(s) + '\n');
  writeFileSync(new URL(`${s.name}.abbild`, dir), await abbild(s));
}
console.log(`${STROEME.length} Vorlagen`);
