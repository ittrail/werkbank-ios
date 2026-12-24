/** node engen.mjs <kt jar | sw> <Saat …>: kürzt einen abweichenden Fall auf das Nötigste und zeigt, worin sich die Bilder unterscheiden */
import { spawn } from 'node:child_process'; import { readFileSync } from 'node:fs';
import { fall } from './gen.mjs'; import { pack } from './format.mjs'; import { run } from './ref.mjs';
export function talker(what) {
  const p = what === 'sw' ? spawn(new URL('lauf', import.meta.url).pathname, ['rede'], { stdio: ['pipe', 'pipe', 'inherit'] })
    : spawn((process.env.JAVA_HOME ?? 'C:/Program Files (x86)/Android/openjdk/jdk-17.0.12') + '/bin/java.exe', ['-Xss2m', '-cp', `${what};${readFileSync(what + '.std', 'utf8').trim()}`, 'at.ittrail.werkbank.terminal.emu.Lauf', 'rede'], { stdio: ['pipe', 'pipe', 'inherit'] });
  let buf = Buffer.alloc(0), wait = null;
  const look = () => { if (wait && buf.length >= 4) { const n = buf.readUInt32LE(0); if (buf.length >= 4 + n) { const t = buf.subarray(4, 4 + n).toString('utf8'); buf = buf.subarray(4 + n); const w = wait; wait = null; w(t.split('\x01')); } } };
  p.stdout.on('data', (d) => { buf = Buffer.concat([buf, d]); look(); });
  p.on('exit', () => { if (wait) { const w = wait; wait = null; w(['ABSTURZ Prozess weg']); } });
  return { ask: (f) => new Promise((r) => { wait = r; p.stdin.write(pack(f)); look(); }), end: () => p.stdin.end() };
}
export function differ(a, b) {
  for (let i = 0; i < Math.max(a.length, b.length); i++) if (a[i] !== b[i]) {
    if (b[i] === undefined || b[i].startsWith('ABSTURZ')) return { bild: i, zeile: -1, soll: '', ist: b[i] ?? 'fehlt' };
    const x = a[i].split('\n'), y = b[i].split('\n'), k = x.findIndex((l, n) => l !== y[n]);
    return { bild: i, zeile: k, soll: x[k], ist: y[k] };
  }
  return null;
}
const safe = (f) => { try { return run(f); } catch { return null; } };
/** Zerlegt in Einheiten: ein Byte, eine Größe, ein Bild; Schnitte zwischen Stücken als 'cut' */
const flat = (f) => { const u = []; f.steps.forEach((s, i) => { if (s === null || Array.isArray(s)) u.push(s === null ? 'look' : s); else { if (i && Buffer.isBuffer(f.steps[i - 1])) u.push('cut'); u.push(...s); } }); return u; };
const thick = (f, u) => { const steps = []; let b = []; const end = () => { if (b.length) steps.push(Buffer.from(b)); b = []; }; for (const x of u) if (typeof x === 'number') b.push(x); else { end(); if (x !== 'cut') steps.push(x === 'look' ? null : x); } end(); return { ...f, steps }; };
export async function shrink(f, t, same = () => true) {
  const bad = async (g) => { const a = safe(g); if (!a) return false; const d = differ(a, await t.ask(g)); return d && same(d) ? d : false; };
  if (!await bad(f)) return null;
  let u = flat(f);
  for (let n = Math.max(1, u.length >> 1); ;) {
    let gone = false;
    for (let i = 0; i < u.length;) { const v = [...u.slice(0, i), ...u.slice(i + n)]; if (await bad(thick(f, v))) { u = v; gone = true; } else i += n; }
    if (n === 1 && !gone) break; if (!gone || n > 1) n = Math.max(1, n >> 1);
  }
  for (const [k, list] of [['cols', [2, 3, 5, 10]], ['rows', [1, 2, 3, 5]], ['scrollback', [1000, 40, 5]], ['conpty', [true]]]) for (const v of list) if (v !== f[k] && (typeof v === 'boolean' || v < f[k] || k === 'scrollback')) { if (await bad(thick({ ...f, [k]: v }, u))) { f = { ...f, [k]: v }; break; } }
  const g = thick(f, u); return { fall: g, d: await bad(g), soll: safe(g), ist: await t.ask(g) };
}
export const show = (s) => s === null ? 'BILD' : Array.isArray(s) ? `[${s}]` : JSON.stringify(s.toString('latin1').length === s.toString('utf8').length || !s.toString('utf8').includes('\ufffd') ? s.toString('utf8') : 'latin1:' + s.toString('latin1')).replaceAll('\\u001b', 'ESC');
if (process.argv[1].endsWith('engen.mjs')) {
  const [what, ...seeds] = process.argv.slice(2), t = talker(what), seen = new Map();
  for (const s of seeds) {
    const r = await shrink(fall(+s), t);
    if (!r) { console.log(s, 'weicht nicht ab'); continue; }
    console.log(`#${s} ${r.fall.cols}x${r.fall.rows} verlauf ${r.fall.scrollback} ${r.fall.conpty ? 'windows' : 'unix'}: ${r.fall.steps.map(show).join(' ')}\n   Bild ${r.d.bild} Zeile ${r.d.zeile}\n   soll ${r.d.soll.slice(0, 200)}\n   ist  ${r.d.ist.slice(0, 200)}`);
  }
  t.end();
}
