/** Schickt einen Strom durch xterm.js (Version und Einstellungen des Desktops) und schreibt auf, was in jeder Zelle steht. */
import headless from '@xterm/headless';
import unicode from '@xterm/addon-unicode11';

export async function abbild({ cols, rows, steps, tail, windows = true }, scrollback = 12000) {
  const t = new headless.Terminal({ allowProposedApi: true, cols, rows, scrollback, cursorBlink: true, logLevel: 'off', windowsPty: windows ? { backend: 'conpty', buildNumber: 26200 } : {} });
  t.loadAddon(new unicode.Unicode11Addon()); t.unicode.activeVersion = '11';
  let out = '', title = '';
  t.onData((d) => { out += d; }); t.onTitleChange((x) => { title = x; });
  const { _oscLinkService: known, _bufferService: { buffers: both } } = t._core, uris = new Map(), register = known.registerLink.bind(known);
  // Drei Fehler von xterm.js, die der Kern nicht nachmacht: Es vergisst das Ziel eines Links, dessen erste Zeile gelöscht wurde; nach
  // einem Größenwechsel bekommt der alternative Schirm einen Verlauf; und beim Umordnen gerät ein zusammengesetztes Zeichen an die falsche Stelle.
  known.registerLink = (d) => { const id = register(d); uris.set(id, d.uri); return id; };
  const resize = (c, r) => { t.resize(c, r); if (!both.alt.lines.length) both.alt.lines.maxLength = r; };
  const proto = Object.getPrototypeOf(both.normal.lines.get(0));
  proto.copyCellsFrom = function (src, from, to, n, back) {
    const cells = src._data.slice(from * 3, (from + n) * 3), more = Array.from({ length: n }, (_, i) => [src._combined[from + i], src._extendedAttrs[from + i]]);
    this._data.set(cells, to * 3);
    more.forEach(([c, e], i) => { if (cells[i * 3] & 0x200000) this._combined[to + i] = c; if (cells[i * 3 + 2] & 0x10000000) this._extendedAttrs[to + i] = e; });
  };
  for (const s of steps) if (Array.isArray(s)) resize(...s); else await new Promise((r) => t.write(typeof s === 'string' ? Buffer.from(s, 'utf8') : s, r));
  const c = t._core, set = c._bufferService.buffers, m = c.coreService.decPrivateModes, b = set.active, bit = (v) => (v ? 1 : 0);
  const res = [
    `size ${t.cols}x${t.rows} cursor ${b.x},${b.y} base ${b.ybase} lines ${b.lines.length} alt ${bit(b === set.alt)} region ${b.scrollTop}-${b.scrollBottom}`,
    `modes hidden ${bit(c.coreService.isCursorHidden)} app ${bit(m.applicationCursorKeys)} keypad ${bit(m.applicationKeypad)} paste ${bit(m.bracketedPasteMode)} focus ${bit(m.sendFocus)} sync ${bit(m.synchronizedOutput)} wrap ${bit(m.wraparound)} origin ${bit(m.origin)} insert ${bit(c.coreService.modes.insertMode)} mouse ${c.coreMouseService.activeProtocol} ${c.coreMouseService.activeEncoding} style ${m.cursorStyle ?? '-'} ${m.cursorBlink === undefined ? '-' : bit(m.cursorBlink)}`,
    `title ${JSON.stringify(title)}`, `out ${JSON.stringify(out)}`,
  ];
  for (const [name, buf] of [['normal', set.normal], ['alt', set.alt]]) {
    if (!buf.lines.length || (name === 'alt' && b !== set.alt)) continue;
    const from = tail ? Math.max(0, buf.lines.length - tail) : 0;
    res.push(`${name} ${buf.lines.length}`);
    for (let y = from; y < buf.lines.length; y++) res.push(line(buf.lines.get(y), uris));
  }
  t.dispose();
  return res.join('\n') + '\n';
}

const hex = (n) => (n >>> 0).toString(16);
function line(l, links) {
  let s = l.isWrapped ? '>' : '|', attr = '', last = '', n = 0;
  const flush = () => { if (n) s += ' ' + last + (n > 1 ? `*${n}` : ''); n = 0; };
  for (let x = 0; x < l.length; x++) {
    const content = l._data[x * 3], bg = l._data[x * 3 + 2], ext = bg & 0x10000000 ? l._extendedAttrs[x] : undefined;
    const text = content & 0x200000 ? [...l._combined[x]].map((c) => hex(c.codePointAt(0))).join('+') : content & 0x1fffff ? hex(content & 0x1fffff) : '_';
    // Was nur hinter einer Zelle ohne Anhang steht, bleibt weg: Es hat keine Wirkung
    const a = `${hex(l._data[x * 3 + 1])}/${hex(bg)}${ext ? `/${hex(ext._ext)}/${links.get(ext._urlId) ?? ''}` : ''}`;
    const cell = text + (content >>> 22 === 1 ? '' : `:${content >>> 22}`);
    if (a !== attr) { flush(); attr = a; s += ` [${a}]`; }
    if (cell === last && n) n++; else { flush(); last = cell; n = 1; }
  }
  flush();
  return s;
}
