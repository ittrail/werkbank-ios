/** node ganze.mjs <Ordner>: ganze Mitschnitte Stück für Stück, mit Bildern unterwegs */
import { readdirSync, readFileSync, writeFileSync, mkdirSync } from 'node:fs'; import { createHash } from 'node:crypto'; import { pack } from './format.mjs'; import { run } from './ref.mjs';
const d = process.argv[2]; mkdirSync(d, { recursive: true }); const cases = [], names = [];
for (const f of readdirSync('mitschnitte').sort()) { const j = JSON.parse(readFileSync('mitschnitte/' + f, 'utf8'));
  for (const conpty of [true, false]) for (const scrollback of [30, 12000]) { const steps = []; j.steps.forEach((s, i) => { steps.push(typeof s === 'string' ? Buffer.from(s, j.latin1 ? 'latin1' : 'utf8') : s); if (i % 5 === 4) steps.push(null); }); cases.push({ cols: j.cols, rows: j.rows, scrollback, conpty, steps }); names.push(f); } }
writeFileSync(d + '/0.fall', Buffer.concat(cases.map(pack)));
const sum = (s) => createHash('md5').update(s).digest('hex').slice(0, 16);
writeFileSync(d + '/0.soll', cases.map((c) => { try { return run(c).map(sum).join(' '); } catch (e) { return 'FEHLER ' + e.message; } }).join('\n') + '\n'); writeFileSync(d + '/namen.txt', names.join('\n')); console.log(cases.length, 'Fälle');
