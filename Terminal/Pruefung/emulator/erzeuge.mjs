/** node erzeuge.mjs <Ordner> <erste Saat> <Dateien> [Fälle je Datei=1000] [Fäden=24]: schreibt N.fall und N.soll (eine Zeile je Fall, eine Prüfsumme je Bild) */
import { isMainThread, parentPort, Worker, workerData } from 'node:worker_threads';
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, writeFileSync } from 'node:fs';
import { fall } from './gen.mjs'; import { pack } from './format.mjs'; import { run } from './ref.mjs';
export const sum = (s) => createHash('md5').update(s, 'utf8').digest('hex').slice(0, 16);
if (isMainThread) {
  const [dir, first, files, per = 1000, threads = 24] = process.argv.slice(2); mkdirSync(dir, { recursive: true });
  let next = +first; const end = next + +files, t = Date.now(); let bad = 0;
  await Promise.all(Array.from({ length: Math.min(+threads, +files) }, () => new Promise((done) => {
    const w = new Worker(new URL(import.meta.url), { workerData: { dir, per: +per } });
    const more = () => { while (next < end && existsSync(`${dir}/${next}.soll`)) next++; if (next < end) w.postMessage(next++); else { w.terminate(); done(); } };
    w.on('message', (n) => { bad += n; more(); }); w.on('error', (e) => { console.log('Faden', e); done(); }); more();
  })));
  console.log(`${files * per} Fälle in ${((Date.now() - t) / 1000).toFixed(0)} s, xterm.js selbst gescheitert: ${bad}`);
} else parentPort.on('message', (k) => {
  const { dir, per } = workerData, parts = [], sums = []; let bad = 0;
  for (let i = 0; i < per; i++) {
    const seed = k * per + i, f = fall(seed); parts.push(pack(f));
    try { sums.push(run(f).map(sum).join(' ')); } catch (e) { bad++; sums.push('FEHLER ' + e.message); }
  }
  writeFileSync(`${dir}/${k}.fall`, Buffer.concat(parts)); writeFileSync(`${dir}/${k}.soll`, sums.join('\n') + '\n');
  parentPort.postMessage(bad);
});
