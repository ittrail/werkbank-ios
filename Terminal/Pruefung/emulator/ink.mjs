// Ahmt die Oberfläche von Claude Code nach: wächst, löscht die letzten Zeilen und schreibt sie neu, Rahmen, Emoji, 24 Bit, Drehzeichen, DEC 2026
const w = () => Math.max(20, process.stdout.columns ?? 80), E = '\x1b[', out = (s) => process.stdout.write(s), wait = (n) => new Promise((r) => setTimeout(r, n));
const rgb = (n, s) => `${E}38;2;${n}m${s}${E}39m`, spin = ['·', '✢', '✳', '✶', '✻', '✽'], words = 'Prüfung läuft über 日本語 und 👩‍💻 Zeichen, Größe ändern, Übertrag öffnen, naïve café 🇦🇹 ✔ ✘ → ⎿ ⏺ ⚠️ fertig'.split(' ');
let last = 0; const width = (s) => [...s.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, '')].reduce((a, c) => a + (/[\u{1100}-\u{115f}\u{2e80}-\u{a4cf}\u{ac00}-\u{d7a3}\u{ff00}-\u{ff60}\u{1f300}-\u{1faff}]/u.test(c) ? 2 : /[\u0300-\u036f\u200d\ufe0f]/.test(c) ? 0 : 1), 0);
function draw(lines) { out(`${E}?2026h` + (last ? `${E}2K` + `${E}1A${E}2K`.repeat(last - 1) + `${E}G` : '') + lines.join('\r\n') + `${E}?2026l`); last = lines.length; }
function done(s) { out(`${E}?2026h` + (last ? `${E}2K` + `${E}1A${E}2K`.repeat(last - 1) + `${E}G` : '') + s + '\r\n'); last = 0; out(`${E}?2026l`); }
const box = (t) => { const n = w() - 2, p = Math.max(0, n - 2 - width(t)); return [rgb('136;136;136', '╭' + '─'.repeat(n) + '╮'), rgb('136;136;136', '│') + ' ' + t + ' '.repeat(p) + ' ' + rgb('136;136;136', '│'), rgb('136;136;136', '╰' + '─'.repeat(n) + '╯')]; };
out(`${E}?2004h${E}?1004h${E}?25l\x1b]0;✳ Probe\x07`);
for (let k = 0; k < 14; k++) {
  const text = Array.from({ length: 6 + k * 5 % 40 }, (_, i) => words[(i * 7 + k) % words.length]).join(' ');
  for (let i = 0; i < 9; i++) {
    const c = `${215 - i * 6};${119 + i * 9};87`;
    draw([`${rgb('177;185;249', '⏺')} ${E}1mBash${E}22m(echo ${k})`, `  ⎿  ${text.slice(0, i * 24)}`, '', `${rgb(c, spin[i % 6])} ${rgb(c, 'Denke …')} ${E}2m(${i}s · ↓ ${i * 137} Tokens · esc)${E}22m`, '', ...box(`> ${text.slice(0, 5 + i * 3)}${E}7m ${E}27m`), `  ${E}2m? für Kürzel${E}22m`]);
    await wait(12);
  }
  done(`${rgb('78;186;101', '⏺')} ${text}\r\n${E}48;2;34;92;43m${E}38;2;255;255;255m + Zeile ${k}: ${words[k % words.length]}${E}K${E}49m${E}39m\r\n${E}48;2;122;41;54m - Zeile ${k}${E}K${E}49m\r\n`);
}
out(`${E}?25h${E}?2004l${E}?1004l`);
