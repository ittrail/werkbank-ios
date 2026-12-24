/** node tasten.mjs <Ordner mit node_modules/@xterm/xterm und esbuild>: Soll für alle Tasten mit allen Zusatztasten aus xterm.js, dazu Mausmeldungen, nach tasten.soll. Daneben legen, was Tasten.kt oder Tasten.swift schreibt, und vergleichen. */
import { createRequire } from 'node:module'; import { writeFileSync } from 'node:fs';
const root = process.argv[2].replaceAll('\\', '/'), req = createRequire(root + '/package.json');
req('esbuild').buildSync({ stdin: { contents: "export { evaluateKeyboardEvent } from './src/common/input/Keyboard'; export { CoreMouseService } from './src/common/services/CoreMouseService';", resolveDir: root + '/node_modules/@xterm/xterm', loader: 'ts' }, bundle: true, format: 'esm', platform: 'node', outfile: 'kb.mjs', alias: { common: root + '/node_modules/@xterm/xterm/src/common', vs: root + '/node_modules/@xterm/xterm/src/vs' }, tsconfigRaw: { compilerOptions: { experimentalDecorators: true } } });
const { evaluateKeyboardEvent, CoreMouseService } = await import('./kb.mjs');
const codes = { UP: 38, DOWN: 40, RIGHT: 39, LEFT: 37, HOME: 36, END: 35, PAGE_UP: 33, PAGE_DOWN: 34, INSERT: 45, DELETE: 46, BACKSPACE: 8, TAB: 9, ENTER: 13, ESCAPE: 27 }; for (let i = 1; i <= 12; i++) codes['F' + i] = 111 + i;
const out = [], j = (s) => JSON.stringify(s ?? null);
for (const [n, c] of Object.entries(codes)) for (let m = 0; m < 8; m++) for (const app of [false, true]) {
  const r = evaluateKeyboardEvent({ type: 'keydown', keyCode: c, key: n.length > 3 ? '' : n, code: '', shiftKey: !!(m & 1), altKey: !!(m & 2), ctrlKey: !!(m & 4), metaKey: false }, app, false, false);
  out.push(`${n} ${m} ${app} ${j(r.key)}${r.type ? ' rollt' : ''}`);
}
for (const mode of ['NONE', 'X10', 'VT200', 'DRAG', 'ANY']) for (const enc of ['DEFAULT', 'SGR', 'SGR_PIXELS']) for (const [b, bn] of [[0, 'LEFT'], [1, 'MIDDLE'], [2, 'RIGHT'], [3, 'NONE'], [4, 'WHEEL']]) for (const [a, an] of [[0, 'UP'], [1, 'DOWN'], [32, 'MOVE']]) for (let m = 0; m < 8; m++) for (const [col, row] of [[0, 0], [9, 4], [90, 10], [94, 3], [99, 29]]) {
  let got = null; const core = { triggerDataEvent: (d) => { got = d; }, triggerBinaryEvent: (d) => { got = d; } };
  const s = new CoreMouseService({ cols: 100, rows: 30, buffer: {} }, core, { rawOptions: {} }); s.activeProtocol = mode; s.activeEncoding = enc;
  if (bn === 'WHEEL' && an === 'MOVE') continue;
  s.triggerMouseEvent({ col, row, x: col * 8, y: row * 17, button: b, action: a, ctrl: !!(m & 4), alt: !!(m & 2), shift: !!(m & 1) });
  out.push(`maus ${mode} ${enc} ${bn} ${an} ${m} ${col},${row} ${j(got)}`);
}
writeFileSync('tasten.soll', out.join('\n') + '\n'); console.log(out.length);
