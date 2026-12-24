/** Ein Fall durch xterm.js 6.0 (Einstellungen des Desktops), danach das Bild als Text. Fehler von xterm.js, die beide Apps bewusst nicht nachmachen, sind hier behoben. */
import headless from '@xterm/headless';
import unicode from '@xterm/addon-unicode11';

// Was iOS anders oder gleich wie das unveränderte xterm.js macht, steht unten bei den Namen. Mit leerem Wert gilt, was Android macht.
for (const k of ['EINZEILE', 'RISFARBEN', 'REPREST']) process.env[k] ??= '1';

const THEME = { ansi: [0x1E2722, 0xF08070, 0x8CCB9B, 0xE9C46A, 0x7FB2E5, 0xC9A0DC, 0x7CCBC4, 0xDCE3DA, 0x7E8C83, 0xFF9F90, 0xA9E0B5, 0xFFDE8A, 0xA5CCF3, 0xDEBDEB, 0xA0E2DC, 0xFFFFFF], fg: 0xDCE3DA, bg: 0x141B17, cursor: 0xFFD02B };
const LEVELS = [0, 95, 135, 175, 215, 255];
export const BASE = [...THEME.ansi];
for (let i = 0; i < 216; i++) BASE.push(LEVELS[i / 36 | 0] << 16 | LEVELS[(i / 6 | 0) % 6] << 8 | LEVELS[i % 6]);
for (let i = 0; i < 24; i++) BASE.push((8 + i * 10) * 0x010101);
BASE.push(THEME.fg, THEME.bg, THEME.cursor);

const hex = (n) => (n >>> 0).toString(16);
let patched = false;
function repair(term) {
  const core = term._core, line = Object.getPrototypeOf(core._bufferService.buffers.normal.lines.get(0)), buffer = Object.getPrototypeOf(core._bufferService.buffers.normal);
  if (!patched) {
    patched = true;
    // 1. Beim Umordnen gerieten verbundene Zeichen an fremde Stellen
    line.copyCellsFrom = function (src, srcCol, destCol, length, reverse) {
      for (let n = 0; n < length; n++) {
        const c = reverse ? length - 1 - n : n, from = (srcCol + c) * 3, to = (destCol + c) * 3;
        for (let i = 0; i < 3; i++) this._data[to + i] = src._data[from + i];
        if (src._data[from + 2] & 0x10000000) this._extendedAttrs[destCol + c] = src._extendedAttrs[srcCol + c];
        if (src._data[from] & 0x200000) this._combined[destCol + c] = src._combined[srcCol + c];
      }
    };
    // 4. Beim Umordnen schrieb es über den Anfang des vollen Verlaufs hinaus und traf im Ring die untersten Zeilen
    const list = Object.getPrototypeOf(core._bufferService.buffers.normal.lines), put = list.set;
    list.set = function (i, v) { if (i >= 0) put.call(this, i, v); };
    // 5. Alternative Ansicht mit einer einzigen Zeile: Beim Rollen war die neue Zeile dieselbe wie die alte, und beide wurden beschrieben
    // EINZEILE=1: so lassen, wie xterm.js es macht (iOS macht es gleich)
    const recycle = list.recycle;
    if (!process.env.EINZEILE) list.recycle = function () { if (this.maxLength === 1) { this.set(0, this.get(0).clone()); this.onTrimEmitter.fire(1); return this.get(0); } return recycle.call(this); };
    // 3. Die leere alternative Ansicht behielt nach einem Größenwechsel ihre alte Höhe
    const resize = buffer.resize;
    buffer.resize = function (c, r) { resize.call(this, c, r); if (!this.lines.length) this.lines.maxLength = this._getCorrectBufferLength(r); };
  }
  // 2. CSI 1 J hob den Umbruch einer Zeile im Verlauf auf statt der nächsten am Schirm
  const input = core._inputHandler, erase = Object.getPrototypeOf(input).eraseInDisplay;
  input.eraseInDisplay = function (params, keep) {
    const b = this._activeBuffer;
    if (params.params[0] !== 1) return erase.call(this, params, keep);
    this._restrictCursor(term.cols);
    if (b.x + 1 < term.cols) return erase.call(this, params, keep);
    const y = b.y, wrong = b.lines.get(y + 1), was = wrong?.isWrapped;
    if (!wrong) b.lines.get = function (i) { return Object.getPrototypeOf(this).get.call(this, i) ?? {}; };
    try { erase.call(this, params, keep); } finally { delete b.lines.get; }
    if (wrong) wrong.isWrapped = was;
    if (y + 1 < term.rows) b.lines.get(b.ybase + y + 1).isWrapped = false;
    for (let i = 0; i <= y; i++) b.lines.get(b.ybase + i).isWrapped = false;
    return true;
  };
}
/** 6. ESC c zeigt die Schreibmarke wieder; 7. ESC # 8 füllt den ganzen Schirm, auch bei verschobenem Ursprung */
function more(term) {
  const input = term._core._inputHandler, reset = input.fullReset;
  input.fullReset = function () { const r = reset.call(this); term._core.coreService.isCursorHidden = false; return r; };
  input.screenAlignmentPattern = function () {
    const b = () => this._activeBuffer; this._setCursor(0, 0);
    const pen = this._curAttrData;
    for (let y = 0; y < term.rows; y++) { const l = b().lines.get(b().ybase + y); for (let x = 0; x < l.length; x++) { l._combined[x] = ''; l._data[x * 3] = 1 << 22 | 69; l._data[x * 3 + 1] = pen.fg; l._data[x * 3 + 2] = pen.bg & ~0x10000000; } l.isWrapped = false; }
    this._setCursor(0, 0); return true;
  };
}
/** Mehr als der ganze Schirm bewirkt nichts mehr; xterm.js zählt bei zwei Milliarden trotzdem bis zum Ende. Beide Apps begrenzen gleich. */
function bound(term) {
  const input = term._core._inputHandler, limit = (name, most) => { const own = Object.getPrototypeOf(input)[name]; input[name] = function (p) { p.params[0] = Math.min(p.params[0], most()); return own.call(this, p); }; };
  for (const n of ['scrollUp', 'scrollDown', 'insertLines', 'deleteLines']) limit(n, () => term.rows);
  for (const n of ['cursorForwardTab', 'cursorBackwardTab']) limit(n, () => term.cols);
  const full = () => term.cols * term.rows, rest = (n) => n > full() ? full() + (n - full()) % term.cols : n;
  if (!process.env.REPREST) limit('repeatPrecedingCharacter', () => process.env.REPALT ? 65536 : full());
  // REPREST=1: iOS zählt den Rest der letzten Zeile noch mit, damit die Schreibmarke dort steht wie ohne Grenze
  else { const own = Object.getPrototypeOf(input).repeatPrecedingCharacter; input.repeatPrecedingCharacter = function (p) { p.params[0] = rest(Math.min(p.params[0], 65536)); return own.call(this, p); }; }
}
const pair = (v) => { const s = (v & 255).toString(16).padStart(2, '0'); return s + s; };

export function run(f, opt = {}) {
  const term = new headless.Terminal({ allowProposedApi: true, cols: f.cols, rows: f.rows, scrollback: f.scrollback, cursorBlink: true, logLevel: 'off', ...(f.conpty ? { windowsPty: { backend: 'conpty', buildNumber: 26200 } } : {}) });
  term.loadAddon(new unicode.Unicode11Addon()); term.unicode.activeVersion = '11';
  if (!opt.roh) { repair(term); more(term); bound(term); }
  const core = term._core, links = new Map(), service = core._oscLinkService, register = service.registerLink;
  service.registerLink = function (d) { const id = register.call(this, d); links.set(id, d.uri); return id; };
  let replies = '', title = '', out = '';
  const palette = [...BASE];
  term.onData((d) => { replies += d; }); term.onTitleChange((t) => { title = t; });
  // iOS stellt bei ESC c auch geänderte Farben und den Zeilenmodus (CSI 20 h) zurück, xterm.js und Android behalten beides
  if (process.env.RISFARBEN) { const h = core._inputHandler, reset = h.fullReset; h.fullReset = function () { palette.splice(0, 259, ...BASE); term.options.convertEol = false; return reset.call(this); }; }
  // Was im Browser CoreBrowserTerminal mit Farbbefehlen macht
  core._inputHandler.onColor((events) => {
    for (const e of events) {
      const slot = e.index;
      if (e.type === 0) { const c = palette[slot]; replies += `\x1b]${slot < 256 ? '4;' + slot : slot - 246};rgb:${pair(c >> 16)}/${pair(c >> 8)}/${pair(c)}\x1b\\`; }
      else if (e.type === 1) palette[slot] = e.color[0] << 16 | e.color[1] << 8 | e.color[2];
      else if (slot === undefined) for (let i = 0; i < 256; i++) palette[i] = BASE[i];
      else palette[slot] = BASE[slot];
    }
  });
  const looks = [];
  // Am Desktop bekommt xterm.js Text, den Node schon zusammengesetzt hat. Sein eigener Leser für Bytes verliert Zeichen, die über zwei
  // Stücke gehen; darum wartet ein angefangenes Zeichen hier auf das nächste Stück.
  let kept = Buffer.alloc(0);
  const whole = (b) => {
    b = Buffer.concat([kept, b]); let cut = b.length;
    for (let k = 1; k <= 3 && k <= b.length; k++) { const c = b[b.length - k]; if ((c & 0xc0) === 0x80) continue; const need = (c & 0xe0) === 0xc0 ? 2 : (c & 0xf0) === 0xe0 ? 3 : (c & 0xf8) === 0xf0 ? 4 : 1; if (need > k) cut = b.length - k; break; }
    kept = b.subarray(cut); return b.subarray(0, cut);
  };
  for (const s of [...f.steps, null]) {
    if (s === null) looks.push(dump(term, { replies, title, links, palette }));
    else if (Array.isArray(s)) term.resize(Math.max(2, s[0]), Math.max(1, s[1]));
    else { const b = whole(s); if (b.length) core.writeSync(b); }
  }
  term.dispose();
  return looks;
}
/** Ob die Schreibmarke blinkt, ist getrennt geprüft: Dafür hat xterm.js zwei Schalter, die Apps zum Teil einen */
const plain = (s) => s.replace(/\x1b\[\?12;\d\$y|\x1bP1\$r\d q\x1b\\/g, '');
const bit = (v) => (v ? 1 : 0);
/** Farbe der Unterstreichung: keine, eine aus der Tabelle (nur die Nummer zählt) oder 24 Bit */
const shade = (c) => c === 0x3ffffff || !(c & 0x3000000) ? 0 : (c & 0x3000000) === 0x3000000 ? c : c & 0x30000ff;
const cut = (s, n) => [...s].slice(0, n).join('');
function dump(term, { replies, title, links, palette }) {
  const c = term._core, set = c._bufferService.buffers, b = set.active, m = c.coreService.decPrivateModes, mouse = c.coreMouseService;
  let diff = ''; for (let i = 0; i < 259; i++) if (palette[i] !== BASE[i]) diff += ` ${i}=${hex(palette[i])}`;
  let s = `groesse ${term.cols}x${term.rows} marke ${b.x},${b.y} alt ${bit(b === set.alt)}\n`
    + `schalter versteckt${bit(c.coreService.isCursorHidden)} app${bit(m.applicationCursorKeys)} block${bit(m.applicationKeypad)} klammer${bit(m.bracketedPasteMode)} fokus${bit(m.sendFocus)} sync${bit(m.synchronizedOutput)} maus ${mouse.activeProtocol} ${mouse.activeEncoding} form ${m.cursorStyle ?? 'block'}\n`
    + `titel ${JSON.stringify(cut(title, 200))}\nfarben${diff}\nantworten ${JSON.stringify(plain(replies))}\n`;
  for (const [name, buf] of [['normal', set.normal], ['alt', set.alt]]) {
    s += `${name} ${buf.lines.length} ab ${buf.ybase} bereich ${buf.scrollTop}-${buf.scrollBottom}\n`;
    for (let y = 0; y < buf.lines.length; y++) s += line(buf.lines.get(y), term.cols, links) + '\n';
  }
  return s;
}
function line(l, cols, links) {
  if (!l) return 'FEHLT';
  let s = l.isWrapped ? '>' : '|', last = '0,0';
  for (let x = 0; x < cols; x++) {
    const bg = l.getBg(x), e = bg & 0x10000000 ? l._extendedAttrs[x] : undefined;
    const u = e ? (e._ext >> 26) & 7 : 0, colour = e ? shade(e._ext & 0x3ffffff) : 0, link = e?.urlId ? links.get(e.urlId) ?? '?' : '';
    const attr = `${hex(l.getFg(x))},${hex(bg & ~0x10000000)}${u ? `,${u}:${hex(colour)}` : ''}${link ? ',' + cut(link, 60) : ''}`;
    if (attr !== last) { s += `{${attr}}`; last = attr; }
    const w = l.getWidth(x);
    if (w === 0 && !l.hasContent(x)) continue;
    s += (cut(l.getString(x), 20) || '␣') + (w === 1 ? '' : `^${w}`);
  }
  return s.replace(/␣+$/, '');
}
