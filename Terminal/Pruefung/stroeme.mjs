/** Ausgaben für den Vergleich: erfundene, wie Claude Code und vttest sie schreiben, und eine echte vom Startbildschirm. Nichts stammt aus einer Sitzung. */
import { readFileSync } from 'node:fs';
const E = '\x1b', CSI = E + '[', ST = E + '\\';
const rgb = (r, g, b) => `${CSI}38;2;${r};${g};${b}m`, on = (r, g, b) => `${CSI}48;2;${r};${g};${b}m`, R = `${CSI}0m`, B = `${CSI}1m`, I = `${CSI}3m`, D = `${CSI}2m`;
const G = rgb(140, 203, 155), GR = rgb(126, 140, 131), Y = rgb(233, 196, 106), OR = rgb(215, 119, 87), VI = rgb(177, 185, 249);
const nl = '\r\n', pad = (s, n) => s + ' '.repeat(Math.max(0, n - [...s].length));
const link = (url, text) => `${E}]8;;${url}${E}\\${text}${E}]8;;${E}\\`;

const start = (w) => [
  `${CSI}?2004h${CSI}?1004h${CSI}?25l${E}]0;✳ Claude Code\x07`,
  `${OR}╭─── ${R}${OR}Claude Code${R} ${GR}v2.1.356${R} ${OR}${'─'.repeat(w - 29)}╮${R}`,
  `${OR}│${R}${pad('', w - 2)}${OR}│${R}`,
  `${OR}│${R}  ${B}Willkommen zurück!${R}${pad('', w - 22)}${OR}│${R}`,
  `${OR}│${R}   ${OR}▐${on(0, 0, 0)}▛███▜${CSI}49m▌${R}${pad('', w - 12)}${OR}│${R}`,
  `${OR}│${R}  ${OR}▝▜${on(0, 0, 0)}█████${CSI}49m▛▘${R}${pad('', w - 13)}${OR}│${R}`,
  `${OR}│${R}    ${OR}▘▘ ▝▝${R}${pad('', w - 11)}${OR}│${R}`,
  `${OR}│${R}  ${GR}C:\\Projects\\seilbahn-leitstand${R}${pad('', w - 34)}${OR}│${R}`,
  `${OR}╰${'─'.repeat(w - 2)}╯${R}`, '',
].join(nl);
const box = (w, text, hint) => [`${GR}${'─'.repeat(w)}${R}`, `> ${text}${CSI}7m ${CSI}27m`, `${GR}${'─'.repeat(w)}${R}`, `  ${GR}${hint}${R}`].join(nl);
const talk = [
  `${on(55, 55, 55)}${GR}> ${CSI}39mgruppier die störmeldungen nach stütze und zeig pro stütze nur die letzte ${R}`, '',
  `${G}⏺${R} Ich schaue mir zuerst an, wie die Meldungen gespeichert werden.`, '',
  `${G}⏺${R} ${B}Read${R}(${link('file:///C:/Projects/seilbahn-leitstand/server/alarm/store.ts', 'server/alarm/store.ts')})`,
  `  ⎿  ${GR}214 Zeilen gelesen (ctrl+o für alles)${R}`, '',
  `${G}⏺${R} ${B}Update${R}(server/alarm/group.ts)`, `  ⎿  ${GR}38 Zeilen dazu, 4 entfernt${R}`,
  `      ${GR}12${R}  ${rgb(197, 134, 192)}export function${R} ${rgb(220, 220, 170)}latestByTower${R}(rows: Alarm[]) {`,
  `      ${on(34, 92, 43)}13 +  const byTower = new Map<string, Alarm>();                 ${R}`,
  `      ${on(34, 92, 43)}14 +  ${on(56, 166, 96)}for (const r of rows)${on(34, 92, 43)} {                                 ${R}`,
  `      ${on(122, 41, 54)}15 -  return rows.filter((r) => ${on(179, 89, 107)}r.tower === last${on(122, 41, 54)});            ${R}`,
  `      ${GR}16${R}    }`, '',
  `${rgb(78, 186, 101)}⏺${R} ${B}Bash${R}(npm test -- alarm)`, `  ⎿  ${G}48 bestanden${R}, 0 fehlgeschlagen`, '',
  `${CSI}37m⏺${R} Fertig. Pro Stütze steht jetzt nur die ${B}letzte${B} Meldung, ${I}ein Klick${R} klappt die früheren auf.`, '',
  `  ┌──────────────────────┬───────────┬──────────┐`, `  │ ${B}Fall${R}                 │ ${B}Vorher${R}    │ ${B}Jetzt${R}    │`, `  ├──────────────────────┼───────────┼──────────┤`,
  `  │ Auslösung am 14.     │ 63 Zeilen │ 5 Zeilen │`, `  │ Normaler Betrieb     │ 12 Zeilen │ 4 Zeilen │`, `  └──────────────────────┴───────────┴──────────┘`, '',
].join(nl);
const spin = ['·', '✢', '✳', '✶', '✻', '✽', '✻', '✶', '✳', '✢'];
const frames = (w, n) => Array.from({ length: n }, (_, i) => `${CSI}?2026h${i ? `${CSI}2K${CSI}1A`.repeat(5) + `${CSI}2K${CSI}G` : ''}${E}]0;${i % 2 ? '◐' : '◑'} Störmeldungen nach Stütze\x07${OR}${spin[i % 10]}${R} ${OR}Prüfe die Anzeige${rgb(235, 159, 127)} im${R}${OR} Browser…${R} ${GR}(${i + 1}s · ↓ ${(i * 0.3).toFixed(1)}k tokens · esc zum Abbrechen)${R}${nl}${nl}${box(w, '', '⏵⏵ Änderungen annehmen an (Umschalt+Tab)')}${CSI}?2026l`).join('');
const ask = (w) => [
  `${VI}${'─'.repeat(w)}${R}`, ` ${VI}${B}Bash command${R}`, '', '   npm run deploy -- --ziel probe', `   ${GR}Bringt den Leitstand auf den Probeserver${R}`, '',
  ' Do you want to proceed?', ` ${VI}❯ ${GR}1.${VI} Yes${R}`, `   ${GR}2.${R} Yes, and don’t ask again for ${B}npm run deploy${R} commands`, `   ${GR}3.${R} No, and tell Claude what to do differently ${GR}(esc)${R}`, '', ` ${GR}Esc to cancel · Tab to amend · ctrl+e to explain${R}`,
].join(nl);

const widths = [
  '✳ ◐ ◑ ⏺ ⎿ ● ○ ◉ ❯ ⏵⏵ ⏸ ✔ ✘ ☐ ☒ ☑ ✓ ✗ → ← ↑ ↓ … — „“ ‚‘ « »|',
  '✳️ ⏺️ ⚠️ ⚠ ℹ️ ▶️ ❤️ ☎️ ✅ ❌ ⭐ ⏳ ⌛ ☕ ⚡|',
  '😀 🚀 🧪 🪛 🧰 🫠 🪿 🛝 🏗️ 🗑️ 🅰️ 🆗 🈚 🀄 🃏|',
  '👨‍👩‍👧‍👦 👩🏽‍💻 🏳️‍🌈 🇦🇹 🇨🇭 🇩🇪 👍🏿 1️⃣ #️⃣|',
  '漢字かな交じり文 한국어 中文 ｆｕｌｌ ﾊﾝｶｸ ㎏ ㊙|',
  'e\u0301 u\u0308 a\u030a\u0301 o\u0302\u0323 n\u0303| z\u200bw\u200cx\u200dy s\u00adh ae\u0361|',
  'नमस्ते สวัสดี שלום مرحبا ﷽ ༀ|',
  '░▒▓█▀▄▌▐▖▗▘▙▚▛▜▝▞▟ ▁▂▃▄▅▆▇█ ▏▎▍▌▋▊▉█|',
  '─━│┃┄┅┆┇┈┉┊┋┌┍┎┏┐┓└┗┘┛├┣┤┫┬┳┴┻┼╋═║╒╔╗╚╝╠╣╦╩╬╭╮╯╰╱╲╳╴╵╶╷╸╹╺╻|',
  '\ue0b0\ue0b1\ue0b2\ue0b3 \uf015 ⠁⠃⠇⡇⣇⣧⣷⣿ 𝔘𝔫𝔦 𝟙𝟚𝟛 🯰🯱|',
].join(nl);
const colors = [
  Array.from({ length: 16 }, (_, i) => `${CSI}${i < 8 ? 30 + i : 82 + i}m${i.toString(16)}${CSI}${i < 8 ? 40 + i : 92 + i}m ${R}`).join(''),
  Array.from({ length: 256 }, (_, i) => `${CSI}48;5;${i}m ${CSI}38;5;${255 - i}mx`).join('') + R,
  Array.from({ length: 70 }, (_, i) => `${CSI}38;2;${i * 3};${255 - i * 3};128m█`).join('') + R,
  `${CSI}38:2::10:20:30mA${CSI}38:2:40:50:60mB${CSI}38:5:99mC${CSI}48:2::1:2:3mD${CSI}58:2::200:0:0;4:3mE${CSI}58;5;9;4:2mF${CSI}59mG${CSI}4:4mH${CSI}4:5mI${CSI}4:0mJ${R}`,
  `${B}fett${R} ${D}blass${R} ${I}kursiv${R} ${CSI}4munter${R} ${CSI}21mdoppelt${R} ${CSI}5mblink${R} ${CSI}7mumgekehrt${R} ${CSI}8munsichtbar${R} ${CSI}9mdurch${R} ${CSI}53müber${R} ${B}${I}${CSI}4;9malles${R}`,
  `${CSI}1;2mbeides${CSI}22mkeins${CSI}3;7mx${CSI}23;27my${CSI}38;5mz${CSI}38;2;1mq${CSI}mw${CSI}31;42;1;;4mv${R}`,
  `${CSI}38;2;40;40;40mdunkel auf dunkel${R} ${CSI}38;2;200;200;200;48;2;230;230;230mhell auf hell${R} ${CSI}30;40mschwarz auf schwarz${R} ${CSI}34mblau${R}`,
].join(nl);

const moves = [
  `${CSI}2J${CSI}H1${CSI}5;10H2${CSI}3A3${CSI}4B4${CSI}6C5${CSI}20D6${CSI}2E7${CSI}1F8${CSI}40G9${CSI}7dA${CSI}3eB${CSI}4aC${CSI}12\`D${CSI}99;99HE${CSI}0;0HF`,
  `${CSI}H${CSI}2J${Array.from({ length: 12 }, (_, i) => `Zeile ${i + 1} ${'abcdefghij'.repeat(4)}`).join(nl)}${CSI}3;8r${CSI}5;1H${CSI}2L${CSI}7;1H${CSI}1M${CSI}8;1H\n\n${CSI}3;1H${E}M${E}M${CSI}2S${CSI}1T${CSI}r`,
  `${CSI}5;5H${CSI}3@${CSI}6;5H${CSI}4P${CSI}7;5H${CSI}5X${CSI}8;10H${CSI}K${CSI}9;10H${CSI}1K${CSI}10;1H${CSI}2K${CSI}4h${CSI}11;3HEIN${CSI}4l`,
  `${CSI}5;8r${CSI}?6h${CSI}1;1HO${CSI}9;9HP${CSI}?6l${CSI}r${CSI}2;2HQ`,
  `${E}7${CSI}31;1m${CSI}12;30Hrot${E}8nach${CSI}s${CSI}1;1Hx${CSI}uy`,
  `\r\ta\tb\t\tc${CSI}3Id${CSI}2Ze${CSI}13;17H${E}H${CSI}13;1H\tf${CSI}g${CSI}3g${CSI}13;1H\tg`,
  `${E}(0lqqqk${E}(B ${E})0\x0emqqj\x0f x${E}(Kä[]{}${E}(B`,
  `${CSI}14;78Habcdef${CSI}?7l${CSI}15;78Habcdef漢${CSI}?7h${CSI}16;79H漢字`,
  `${CSI}17;1Hx${CSI}5bab${CSI}3b漢${CSI}2b`,
  `${CSI}18;5H漢字漢字${CSI}18;6Hx${CSI}18;9Hy${CSI}19;5H漢字漢字${CSI}19;6H${CSI}1@${CSI}19;8H${CSI}1P${CSI}20;5H漢字漢字${CSI}20;6H${CSI}2X`,
  `${CSI}1"q${CSI}21;1Hgeschützt${CSI}0"q offen${CSI}21;1H${CSI}?2K${CSI}22;1Hweg${CSI}22;1H${CSI}?0J`,
  `${CSI}?45h${CSI}23;1H\b\b\b!${CSI}?45l${CSI}2 @${CSI}1 A${CSI}10;10H${CSI}2'}${CSI}1'~`,
];
const answers = [`${CSI}c${CSI}>c${CSI}0c${CSI}5n${CSI}6n${CSI}?6n${CSI}?2026$p${CSI}?1$p${CSI}4$p${CSI}?9999$p${CSI}18t${CSI}>q${CSI}?u`, `${E}P$qm${ST}${E}P$qr${ST}${E}P$q q${ST}${E}P$q"p${ST}${E}P$qx${ST}${E}P+q544e${ST}`, `${E}]4;1;?${ST}${E}]10;?\x07${E}]11;?${ST}${E}]12;?${ST}${E}]4;1;rgb:12/34/56${ST}${E}]4;1;?${ST}${E}]104;1${ST}${E}]11;#102030${ST}${E}]111${ST}`];
const odd = [`${E}]0;halb`, `er Titel\x07ok`, `${CSI}3`, `1mrot${CSI}`, `0m`, '\xe2'.length ? 'ä' : '', `${CSI}38;2;300;-1;5mx${CSI}999999999999C|${CSI}?1;2;3zq${CSI}<1h${CSI}1;2 !pz`, `${E}_apc${ST}${E}^pm${ST}${E}Xsos${ST}hier${E}P1;2|dcs${ST}da`, `\x9b31mC1\x9b0m\x85neu\x84ind\x88`, `${E}]8;;https://x.example/?a=1;b=2\x07L${E}]8;;\x07${E}]8;id=1;https://a.example\x07M${E}]8;;\x07N${E}]8;id=1;https://a.example\x07O${E}]8;;\x07`, `${E}[31${E}[32mgrün\x18${CSI}4\x1a1m`, `${E}#8${CSI}2;2H${E}c nach RIS`];

const long = 'Die Raupe steht seit gestern an der Talstation und wartet auf das Seil, das erst am Freitag kommt; bis dahin prüft die Schicht die Rollen von Stütze 4 bis 9. ';
const wide = '漢字とかなの混じった長い行は折り返しの境目で割れてはいけない。'.repeat(3);

/** Echte Ausgabe: Startbildschirm von Claude Code 2.1.352, aufgenommen in einem leeren HOME, mit zwei Wechseln der Größe */
const real = JSON.parse(readFileSync(new URL('aufnahmen/claude-start.json', import.meta.url), 'utf8'));
export const STROEME = [
  { name: 'claude-start', ...real },
  { name: 'start', cols: 80, rows: 24, steps: [start(80), box(80, 'Try "fix lint errors"', '? für Kürzel')] },
  { name: 'arbeit', cols: 92, rows: 40, steps: [talk, frames(92, 14)] },
  { name: 'arbeit-schmal', cols: 46, rows: 30, steps: [talk, frames(46, 6)] },
  { name: 'freigabe', cols: 80, rows: 30, steps: [talk, ask(80)] },
  { name: 'vollbild', cols: 80, rows: 24, steps: [talk, `${CSI}?1049h${CSI}2J${CSI}H${CSI}?1000h${CSI}?1002h${CSI}?1006h${CSI}?1h`, talk.replaceAll(nl, nl + CSI + 'K'), `${CSI}24;1H${CSI}7mStatus${CSI}0m`] },
  { name: 'vollbild-zurueck', cols: 80, rows: 24, steps: ['vorher\r\nzwei', `${CSI}31m${CSI}?1049h${CSI}44m${CSI}2Jdrin${CSI}?1049l`, 'nachher'] },
  { name: 'breiten', cols: 80, rows: 24, steps: [widths] },
  { name: 'breiten-rand', cols: 11, rows: 30, steps: [widths] },
  { name: 'farben', cols: 80, rows: 24, steps: [colors] },
  { name: 'bewegung', cols: 80, rows: 24, steps: moves },
  { name: 'antworten', cols: 80, rows: 24, steps: answers },
  { name: 'seltsam', cols: 40, rows: 12, steps: odd },
  { name: 'umbruch', cols: 80, rows: 12, steps: [long.repeat(3), nl, wide, nl, `${G}${long}${R}`, [50, 12], [31, 20], 'mehr' + nl, [120, 8], [80, 24], 'ende', [33, 6], [77, 40]] },
  { name: 'umbruch-schirm', cols: 60, rows: 16, steps: [talk, [40, 30], frames(40, 3), [100, 10], frames(100, 2), [60, 16]] },
  { name: 'umbruch-unix', windows: false, cols: 80, rows: 12, steps: [long.repeat(9), nl, wide, nl, [50, 9], [31, 26], 'mehr' + nl, [120, 6], [80, 24], 'ende', [80, 40], [33, 6], [77, 40]] },
  { name: 'umbruch-schirm-unix', windows: false, cols: 60, rows: 16, steps: [talk, [60, 30], frames(60, 3), [100, 10], [100, 34], frames(100, 2), `${CSI}?1049h${CSI}Hdrin`, [60, 16], [60, 28], `${CSI}?1049l`, 'zurück'] },
  { name: 'verlauf', cols: 30, rows: 10, steps: [Array.from({ length: 12300 }, (_, i) => `${i % 7 === 0 ? G : ''}Zeile ${i}${R}${i % 50 === 0 ? ' ' + long : ''}`).join(nl), [24, 14], `${nl}noch eine`, `${CSI}3J`, 'weg'], tail: 60 },
];
export const lines = { talk, start, frames, ask, box, widths, colors, long, wide, nl };
