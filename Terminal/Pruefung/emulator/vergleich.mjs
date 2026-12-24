/** node vergleich.mjs <Ordner> <kt|sw> [je Datei=1000]: welche Fälle weichen ab */
import { readFileSync, readdirSync } from 'node:fs';
const [dir, ext, per = 1000] = process.argv.slice(2);
let n = 0, looks = 0; const bad = [], crash = {}; let skip = 0;
for (const f of readdirSync(dir).filter((f) => f.endsWith('.' + ext))) {
  const k = +f.slice(0, -ext.length - 1), a = readFileSync(`${dir}/${k}.soll`, 'utf8').trimEnd().split('\n'), b = readFileSync(`${dir}/${f}`, 'utf8').trimEnd().split('\n');
  if (a.length !== b.length) console.log(f, 'Zeilen', a.length, b.length);
  for (let i = 0; i < a.length; i++) {
    n++; looks += (b[i] ?? '').split(' ').length;
    const c = /ABSTURZ\S*|HAENGT\S*/.exec(b[i] ?? 'ABSTURZ_fehlt'); if (c) { (crash[c[0]] ??= []).push(k * per + i); continue; }
    if (a[i].startsWith('FEHLER')) { skip++; continue; }
    if (a[i] !== b[i]) bad.push(k * per + i);
  }
}
console.log(`${n} Fälle, ${looks} Bilder, ${skip} ohne Soll, ${bad.length} abweichend, Abstürze:`);
for (const [k, v] of Object.entries(crash).sort((x, y) => y[1].length - x[1].length)) console.log(v.length, k, v.slice(0, 5).join(' '));
console.log('abweichend je Art', bad.reduce((m, s) => (m[s % 10] = (m[s % 10] ?? 0) + 1, m), {})); console.log(bad.slice(0, 60).join(' '));
