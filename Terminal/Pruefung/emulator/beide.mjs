/** node beide.mjs <jar|sw> '<JSON {cols,rows,scrollback,conpty,steps}>': beide Bilder nebeneinander. In Text steht \e für ESC. */
import { talker, differ } from './engen.mjs'; import { run } from './ref.mjs';
const f = JSON.parse(process.argv[3]); f.scrollback ??= 1000; f.conpty ??= true; f.steps = f.steps.map((s) => typeof s === 'string' ? Buffer.from(s, 'utf8') : s);
const t = talker(process.argv[2]), a = run(f), b = await t.ask(f); t.end();
a.forEach((x, i) => { const l = x.split('\n'), m = (b[i] ?? '').split('\n'); for (let k = 0; k < Math.max(l.length, m.length); k++) console.log((l[k] === m[k] ? '  ' : '! ') + (l[k] ?? '').padEnd(60) + ' # ' + (l[k] === m[k] ? '' : m[k] ?? '')); });
