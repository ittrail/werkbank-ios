// Steuerfolgen, die das Terminal versteht. Reihenfolge und Grenzfälle wie in xterm.js (common/InputHandler.ts).
extension Emulator {
  static let knownOSC: Set<Int> = [0, 2, 4, 8, 10, 11, 12, 104]
  private func send(_ s: String) { answer("\u{1B}" + s) }
  private func row(_ y: Int) -> Line? { line(buf.base + y) }
  private var inRegion: Bool { buf.y >= buf.scrollTop && buf.y <= buf.scrollBottom }

  // MARK: Einzelne Zeichen

  func execute(_ c: UInt32) {
    switch c {
    case 0x08: backspace()
    case 0x09: if buf.x < cols { buf.x = buf.nextTab(buf.x) }
    case 0x0A, 0x0B, 0x0C: lineFeed()
    case 0x0D: buf.x = 0
    case 0x0E: use(1)
    case 0x0F: use(0)
    case 0x84: index()
    case 0x85: buf.x = 0; index()
    case 0x88: buf.setTab(buf.x, true)
    default: break
    }
  }
  private func lineFeed() {
    if newlineMode { buf.x = 0 }
    buf.y += 1
    if buf.y == buf.scrollBottom + 1 { buf.y -= 1; scroll() } else if buf.y >= rows { buf.y = rows - 1 } else { row(buf.y)!.isWrapped = false }
    if buf.x >= cols { buf.x -= 1 }
  }
  private func backspace() {
    if !modes.reverseWrap { restrict(); if buf.x > 0 { buf.x -= 1 }; return }
    restrict(cols)
    if buf.x > 0 { buf.x -= 1 } else if buf.y > buf.scrollTop, buf.y <= buf.scrollBottom, let l = row(buf.y), l.isWrapped {
      l.isWrapped = false
      buf.y -= 1; buf.x = cols - 1
      if let l = row(buf.y), l.width(buf.x) > 0, !l.hasContent(buf.x) { buf.x -= 1 }
    }
    restrict()
  }
  private func index() {
    restrict()
    buf.y += 1
    if buf.y == buf.scrollBottom + 1 { buf.y -= 1; scroll() } else if buf.y >= rows { buf.y = rows - 1 }
    restrict()
  }
  private func reverseIndex() {
    restrict()
    if buf.y == buf.scrollTop {
      let top = buf.base + buf.y
      buf.lines.shift(top, buf.scrollBottom - buf.scrollTop, up: false)
      buf.lines[top] = buf.blank(cols, erased)
    } else { buf.y -= 1; restrict() }
  }

  // MARK: ESC

  func esc(_ id: UInt32) {
    switch id {
    case 0x37: saveCursor()
    case 0x38: restoreCursor()
    case 0x44: index()
    case 0x45: buf.x = 0; index()
    case 0x48: buf.setTab(buf.x, true)
    case 0x4D: reverseIndex()
    case 0x3D: modes.appKeypad = true
    case 0x3E: modes.appKeypad = false
    case 0x63: reset()
    case 0x6E, 0x7D: use(2)
    case 0x6F, 0x7C: use(3)
    case 0x7E: use(1)
    case 0x2540, 0x2547: use(0); set(0, nil)
    case 0x2338: alignmentPattern()
    default:
      guard let g = [0x28: 0, 0x29: 1, 0x2A: 2, 0x2B: 3, 0x2D: 1, 0x2E: 2][id >> 8] else { return }
      let c = Charset.named(id & 0xFF)
      if c.known { set(g, c.set) }
    }
  }
  private func use(_ g: Int) { level = g; charset = charsets[g] }
  private func set(_ g: Int, _ c: Charset?) { charsets[g] = c; if level == g { charset = c } }
  private func alignmentPattern() {
    setCursor(0, 0)
    let c = Cell(content: Cell.empty | 0x45, fg: cur.fg, bg: cur.bg)
    for y in 0..<rows { if let l = row(y) { l.fill(c); l.isWrapped = false } }
    setCursor(0, 0)
  }

  // MARK: Schreibmarke

  private func restrict(_ most: Int? = nil) {
    buf.x = min(most ?? cols - 1, max(0, buf.x))
    buf.y = modes.origin ? min(buf.scrollBottom, max(buf.scrollTop, buf.y)) : min(rows - 1, max(0, buf.y))
  }
  private func setCursor(_ x: Int, _ y: Int) {
    buf.x = x; buf.y = modes.origin ? buf.scrollTop + y : y
    restrict()
  }
  private func move(_ dx: Int, _ dy: Int) { restrict(); setCursor(buf.x + dx, buf.y + dy) }
  private func up() {
    let room = buf.y - buf.scrollTop
    move(0, -(room >= 0 ? min(room, params.times()) : params.times()))
  }
  private func down() {
    let room = buf.scrollBottom - buf.y
    move(0, room >= 0 ? min(room, params.times()) : params.times())
  }
  func saveCursor() {
    buf.savedX = buf.x; buf.savedY = buf.base + buf.y
    buf.savedFg = cur.fg; buf.savedBg = cur.bg; buf.savedCharset = charset
  }
  func restoreCursor() {
    buf.x = buf.savedX; buf.y = max(buf.savedY - buf.base, 0)
    cur.fg = buf.savedFg; cur.bg = buf.savedBg; charset = buf.savedCharset
    restrict()
  }

  // MARK: CSI

  func csi(_ id: UInt32) {
    switch id {
    case 0x40: restrict(); row(buf.y)?.insert(buf.x, params.times(), erased) // @
    case 0x41: up() // A
    case 0x42: down() // B
    case 0x43, 0x61: move(params.times(), 0) // C a
    case 0x44: move(-params.times(), 0) // D
    case 0x45: down(); buf.x = 0 // E
    case 0x46: up(); buf.x = 0 // F
    case 0x47, 0x60: setCursor(params.times() - 1, buf.y) // G `
    case 0x48, 0x66: setCursor(params.count >= 2 ? params.times(1) - 1 : 0, params.times() - 1) // H f
    case 0x49: if buf.x < cols { for _ in 0..<params.times(0, cols) { buf.x = buf.nextTab(buf.x) } } // I
    case 0x4A: eraseDisplay(false) // J
    case 0x3F4A: eraseDisplay(true)
    case 0x4B: eraseLine(false) // K
    case 0x3F4B: eraseLine(true)
    case 0x4C: insertLines() // L
    case 0x4D: deleteLines() // M
    case 0x50: restrict(); row(buf.y)?.delete(buf.x, params.times(), erased) // P
    case 0x53: // S
      for _ in 0..<params.times(0, rows) {
        buf.lines.remove(buf.base + buf.scrollTop)
        buf.lines.insert(buf.base + buf.scrollBottom, buf.blank(cols, erased))
      }
    case 0x54: // T
      for _ in 0..<params.times(0, rows) {
        buf.lines.remove(buf.base + buf.scrollBottom)
        buf.lines.insert(buf.base + buf.scrollTop, buf.blank(cols))
      }
    case 0x58: restrict(); row(buf.y)?.replace(buf.x, buf.x + params.times(), erased) // X
    case 0x5A: if buf.x < cols { for _ in 0..<params.times(0, cols) { buf.x = buf.previousTab(buf.x) } } // Z
    case 0x62: repeatCharacter() // b
    case 0x63: if params[0] <= 0 { send("[?1;2c") } // c
    case 0x3E63: if params[0] <= 0 { send("[>0;276;0c") }
    case 0x64: setCursor(buf.x, params.times() - 1) // d
    case 0x65: move(0, params.times()) // e
    case 0x67: if params[0] == 0 { buf.setTab(buf.x, false) } else if params[0] == 3 { buf.clearTabs() } // g
    case 0x68: ansiMode(true) // h
    case 0x6C: ansiMode(false) // l
    case 0x3F68: for i in 0..<params.count { privateMode(params[i], true) }
    case 0x3F6C: for i in 0..<params.count { privateMode(params[i], false) }
    case 0x6D: attributes() // m
    case 0x6E: if params[0] == 5 { send("[0n") } else if params[0] == 6 { send("[\(buf.y + 1);\(buf.x + 1)R") } // n
    case 0x3F6E: if params[0] == 6 { send("[?\(buf.y + 1);\(buf.x + 1)R") }
    case 0x2170: softReset() // ! p
    case 0x2071: cursorStyle(params[0]) // SP q
    case 0x72: region() // r
    case 0x73: saveCursor() // s
    case 0x75: restoreCursor() // u
    case 0x2040: columns { $0.delete(0, $1, $2) } // SP @
    case 0x2041: columns { $0.insert(0, $1, $2) } // SP A
    case 0x277D: let x = buf.x; columns { $0.insert(x, $1, $2) } // ' }
    case 0x277E: let x = buf.x; columns { $0.delete(x, $1, $2) } // ' ~
    case 0x2271: // " q
      if params[0] == 1 { cur.bg |= Cell.protected } else if params[0] == 0 || params[0] == 2 { cur.bg &= ~Cell.protected }
    case 0x2470: requestMode(params[0], ansi: true) // $ p
    case 0x3F2470: requestMode(params[0], ansi: false)
    default: break
    }
  }

  private func eraseRow(_ y: Int, _ from: Int, _ to: Int, clearWrap: Bool, _ keep: Bool) {
    guard let l = row(y) else { return }
    l.replace(from, to, erased, keepProtected: keep)
    if clearWrap { l.isWrapped = false }
  }
  private func resetRow(_ y: Int, _ keep: Bool) { if let l = row(y) { l.fill(erased, keepProtected: keep); l.isWrapped = false } }
  private func eraseDisplay(_ keep: Bool) {
    restrict(cols)
    switch params[0] {
    case 0:
      eraseRow(buf.y, buf.x, cols, clearWrap: buf.x == 0, keep)
      for y in buf.y + 1..<max(rows, buf.y + 1) { resetRow(y, keep) }
    case 1:
      eraseRow(buf.y, 0, buf.x + 1, clearWrap: true, keep)
      // xterm.js trifft hier die falsche Zeile, sobald es einen Verlauf gibt
      if buf.x + 1 >= cols { row(buf.y + 1)?.isWrapped = false }
      for y in 0..<buf.y { resetRow(y, keep) }
    case 2: for y in 0..<rows { resetRow(y, keep) }
    case 3:
      let n = buf.lines.count - rows
      if n > 0 { buf.lines.trimStart(n); buf.base = max(buf.base - n, 0) }
    default: break
    }
  }
  private func eraseLine(_ keep: Bool) {
    restrict(cols)
    switch params[0] {
    case 0: eraseRow(buf.y, buf.x, cols, clearWrap: buf.x == 0, keep)
    case 1: eraseRow(buf.y, 0, buf.x + 1, clearWrap: false, keep)
    case 2: eraseRow(buf.y, 0, cols, clearWrap: true, keep)
    default: break
    }
  }
  private func insertLines() {
    restrict()
    if !inRegion { return }
    for _ in 0..<params.times(0, rows) {
      buf.lines.remove(buf.base + buf.scrollBottom)
      buf.lines.insert(buf.base + buf.y, buf.blank(cols, erased))
    }
    buf.x = 0
  }
  private func deleteLines() {
    restrict()
    if !inRegion { return }
    for _ in 0..<params.times(0, rows) {
      buf.lines.remove(buf.base + buf.y)
      buf.lines.insert(buf.base + buf.scrollBottom, buf.blank(cols, erased))
    }
    buf.x = 0
  }
  private func columns(_ f: (Line, Int, Cell) -> Void) {
    if !inRegion { return }
    for y in buf.scrollTop...buf.scrollBottom { if let l = row(y) { f(l, params.times(), erased); l.isWrapped = false } }
  }
  private func repeatCharacter() {
    let x = buf.x - join
    if join == 0 || x < 0 { return }
    // Ein Schirm voll genügt, mehr schöbe nur Gleiches in den Verlauf und hielte die Anzeige sekundenlang an. Der Rest zählt noch dafür, wo der Cursor danach steht.
    let one = row(buf.y)!.text(x).unicodeScalars.map(\.value), all = params.times(0, 65536), full = cols * rows, n = all > full ? full + (all - full) % cols : all
    var out: [UInt32] = []
    out.reserveCapacity(one.count * n)
    for _ in 0..<n { out += one }
    out.withUnsafeBufferPointer { p in if let b = p.baseAddress { print(b, 0, p.count) } }
  }
  private func region() {
    let top = params.times()
    let bottom = params.count < 2 || params[1] > rows || params[1] == 0 ? rows : params[1]
    if bottom > top { buf.scrollTop = top - 1; buf.scrollBottom = bottom - 1; setCursor(0, 0) }
  }
  private func softReset() {
    cursorHidden = false
    buf.scrollTop = 0; buf.scrollBottom = rows - 1
    cur = Attributes(); modes = Modes()
    charsets = [nil, nil, nil, nil]; level = 0; charset = nil
    buf.savedX = 0; buf.savedY = buf.base; buf.savedFg = 0; buf.savedBg = 0; buf.savedCharset = nil
  }
  private func cursorStyle(_ n: Int) {
    if n == 0 { modes.cursorShape = nil; modes.cursorBlink = nil; return }
    if n <= 6 { modes.cursorShape = n <= 2 ? .block : n <= 4 ? .underline : .bar }
    modes.cursorBlink = n % 2 == 1
  }

  // MARK: Schalter

  private func ansiMode(_ on: Bool) {
    for i in 0..<params.count {
      if params[i] == 4 { modes.insert = on } else if params[i] == 20 { newlineMode = on }
    }
  }
  private func privateMode(_ n: Int, _ on: Bool) {
    switch n {
    case 1: modes.appCursor = on
    case 2: if on { for g in 0..<4 { set(g, nil) } }
    case 6: modes.origin = on; setCursor(0, 0)
    case 7: modes.wrap = on
    case 12: blinkOption = on
    case 25: cursorHidden = !on
    case 45: modes.reverseWrap = on
    case 66: modes.appKeypad = on
    case 9: mouse = on ? .x10 : .none
    case 1000: mouse = on ? .vt200 : .none
    case 1002: mouse = on ? .drag : .none
    case 1003: mouse = on ? .any : .none
    case 1004: modes.focus = on
    case 1006: encoding = on ? .sgr : .plain
    case 1016: encoding = on ? .sgrPixels : .plain
    case 1048: if on { saveCursor() } else { restoreCursor() }
    case 47, 1047, 1049:
      if on {
        if n == 1049 { saveCursor() }
        if buf !== alt { alt.fillRows(erased); alt.x = normal.x; alt.y = normal.y; buf = alt }
      } else {
        if buf !== normal { normal.x = alt.x; normal.y = alt.y; alt.clear(); buf = normal }
        if n == 1049 { restoreCursor() }
      }
    case 2004: modes.bracketedPaste = on
    case 2026: modes.sync = on
    default: break
    }
  }
  private func requestMode(_ n: Int, ansi: Bool) {
    func reply(_ v: Int) { send("[\(ansi ? "" : "?")\(n);\(v)$y") }
    func reply(_ on: Bool) { reply(on ? 1 : 2) }
    if ansi {
      switch n {
      case 2: reply(4)
      case 4: reply(modes.insert)
      case 12: reply(3)
      case 20: reply(newlineMode)
      default: reply(0)
      }
      return
    }
    switch n {
    case 1: reply(modes.appCursor)
    case 6: reply(modes.origin)
    case 7: reply(modes.wrap)
    case 8: reply(3)
    case 9: reply(mouse == .x10)
    case 12: reply(blinkOption)
    case 25: reply(!cursorHidden)
    case 45: reply(modes.reverseWrap)
    case 66: reply(modes.appKeypad)
    case 67, 1005, 1015: reply(4)
    case 1000: reply(mouse == .vt200)
    case 1002: reply(mouse == .drag)
    case 1003: reply(mouse == .any)
    case 1004: reply(modes.focus)
    case 1006: reply(encoding == .sgr)
    case 1016: reply(encoding == .sgrPixels)
    case 1048: reply(1)
    case 47, 1047, 1049: reply(isAlt)
    case 2004: reply(modes.bracketedPaste)
    case 2026: reply(modes.sync)
    default: reply(0)
    }
  }
  func statusString(_ s: String) {
    switch s {
    case "\"q": send("P1$r\(cur.bg & Cell.protected != 0 ? 1 : 0)\"q\u{1B}\\")
    case "\"p": send("P1$r61;1\"p\u{1B}\\")
    case "r": send("P1$r\(buf.scrollTop + 1);\(buf.scrollBottom + 1)r\u{1B}\\")
    case "m": send("P1$r0m\u{1B}\\")
    case " q": send("P1$r\(blinkOption ? 1 : 2) q\u{1B}\\")
    default: send("P0$r\u{1B}\\")
    }
  }

  // MARK: Schrift und Farben (SGR)

  private func attributes() {
    if params.count == 1, params[0] == 0 { plain(); return }
    let color = Cell.modeMask | Cell.rgbMask, paletteMask = Cell.modeMask | 0xFF
    var i = 0
    while i < params.count {
      let p = params[i]
      switch p {
      case 0: plain()
      case 1: cur.fg |= Cell.bold
      case 2: cur.bg |= Cell.dim
      case 3: cur.bg |= Cell.italic
      case 4: underline(params.hasSubs(i) ? Int(params.subs(i).first!) : 1)
      case 5: cur.fg |= Cell.blink
      case 7: cur.fg |= Cell.inverse
      case 8: cur.fg |= Cell.invisible
      case 9: cur.fg |= Cell.strike
      case 21: underline(2)
      case 22: cur.fg &= ~Cell.bold; cur.bg &= ~Cell.dim
      case 23: cur.bg &= ~Cell.italic
      case 24: underline(0)
      case 25: cur.fg &= ~Cell.blink
      case 27: cur.fg &= ~Cell.inverse
      case 28: cur.fg &= ~Cell.invisible
      case 29: cur.fg &= ~Cell.strike
      case 30...37: cur.fg = cur.fg & ~paletteMask | Cell.p16 | UInt32(p - 30)
      case 39: cur.fg &= ~color
      case 40...47: cur.bg = cur.bg & ~paletteMask | Cell.p16 | UInt32(p - 40)
      case 49: cur.bg &= ~color
      case 38, 48, 58: i += extractColor(i)
      case 53: cur.bg |= Cell.overline
      case 55: cur.bg &= ~Cell.overline
      case 59: cur.ext.color = 0x3FF_FFFF; cur.updateExtended()
      case 90...97: cur.fg = cur.fg & ~paletteMask | Cell.p16 | UInt32(p - 90) | 8
      case 100...107: cur.bg = cur.bg & ~paletteMask | Cell.p16 | UInt32(p - 100) | 8
      default: break
      }
      i += 1
    }
  }
  private func plain() {
    cur.fg = 0; cur.bg = 0
    cur.ext.style = .none; cur.ext.color = 0
    cur.updateExtended()
  }
  private func underline(_ n: Int) {
    let style = UnderlineStyle(rawValue: n < 0 ? 1 : UInt32(n)) ?? .single
    cur.ext.style = style
    if style == .none { cur.fg &= ~Cell.underline } else { cur.fg |= Cell.underline }
    cur.updateExtended()
  }
  private func updated(_ c: UInt32, _ mode: Int32, _ a: Int32, _ g: Int32, _ b: Int32) -> UInt32 {
    if mode == 2 { return (c | Cell.rgb) & ~Cell.rgbMask | UInt32(a & 255) << 16 | UInt32(g & 255) << 8 | UInt32(b & 255) }
    if mode == 5 { return c & ~(Cell.modeMask | 0xFF) | Cell.p256 | UInt32(a & 255) }
    return c
  }
  /// Farbe in allen gebräuchlichen Schreibweisen: 38;2;r;g;b, 38;5;n, 38:2::r:g:b und Mischungen. Liefert, wie viele Werte dazugehörten.
  private func extractColor(_ pos: Int) -> Int {
    var v: [Int32] = [0, 0, -1, 0, 0, 0], space = 0, n = 0
    repeat {
      v[n + space] = Int32(truncatingIfNeeded: params[pos + n])
      if params.hasSubs(pos + n) {
        let subs = params.subs(pos + n)
        var i = 0
        repeat {
          if v[1] == 5 { space = 1 }
          if n + i + 1 + space < v.count { v[n + i + 1 + space] = subs[subs.startIndex + i] }
          i += 1
        } while i < subs.count && i + n + 1 + space < v.count
        break
      }
      if (v[1] == 5 && n + space >= 2) || (v[1] == 2 && n + space >= 5) { break }
      if v[1] != 0 { space = 1 }
      n += 1
    } while n + pos < params.count && n + space < v.count
    for i in 2..<6 where v[i] == -1 { v[i] = 0 }
    switch v[0] {
    case 38: cur.fg = updated(cur.fg, v[1], v[3], v[4], v[5])
    case 48: cur.bg = updated(cur.bg, v[1], v[3], v[4], v[5])
    case 58: cur.ext.color = updated(cur.ext.color, v[1], v[3], v[4], v[5])
    default: break
    }
    return n
  }

  // MARK: OSC

  func osc(_ id: Int, _ data: String) {
    switch id {
    case 0, 2: title = data
    case 4:
      let p = parts(data)
      for k in stride(from: 0, to: p.count - 1, by: 2) {
        guard let n = colorIndex(p[k]) else { continue }
        if p[k + 1] == "?" { report("4;\(n)", colors[n] ?? Theme.table(theme.ansi)[n]) } else if let c = parseColor(p[k + 1]) { colors[n] = c }
      }
    case 8: link(data)
    case 10, 11, 12:
      for (k, p) in parts(data).enumerated() where id + k <= 12 {
        let n = 246 + id + k
        if p == "?" { report("\(id + k)", colors[n] ?? [theme.foreground, theme.background, theme.cursor][n - 256]) } else if let c = parseColor(p) { colors[n] = c }
      }
    case 104:
      if data.isEmpty { colors = colors.filter { $0.key >= 256 } } else { for p in parts(data) { if let n = colorIndex(p) { colors[n] = nil } } }
    case 110, 111, 112: colors[146 + id] = nil
    default: break
    }
  }
  /// Getrennt wird nach Codezeichen: Für Swift ist ein `;` vor einem Beizeichen mit ihm zusammen ein einziges Zeichen und kein Trenner mehr
  private func parts(_ s: String) -> [Substring] { s.unicodeScalars.split(separator: ";", omittingEmptySubsequences: false).map { Substring($0) } }
  private func colorIndex(_ s: Substring) -> Int? { s.utf8.allSatisfy { $0 >= 48 && $0 <= 57 } ? Int(s).flatMap { $0 < 256 ? $0 : nil } : nil }
  private func report(_ id: String, _ c: RGB) {
    func two(_ v: RGB) -> String { let s = String(v & 255, radix: 16); let t = s.count < 2 ? "0" + s : s; return t + t }
    send("]\(id);rgb:\(two(c >> 16))/\(two(c >> 8))/\(two(c))\u{1B}\\")
  }
  /// Farbangaben wie `rgb:ff/80/00` und `#ff8000` in den Längen, die XParseColor kennt
  func parseColor(_ s: Substring) -> RGB? {
    let low = s.lowercased()
    var parts: [Substring] = []
    let named = low.hasPrefix("rgb:")
    if named {
      parts = low.dropFirst(4).split(separator: "/", omittingEmptySubsequences: false)
    } else if low.hasPrefix("#") {
      let hex = low.dropFirst(), n = hex.count / 3
      if hex.count % 3 != 0 || n == 0 { return nil }
      parts = (0..<3).map { hex.dropFirst($0 * n).prefix(n) }
    }
    guard parts.count == 3, let n = parts.first?.count, (1...4).contains(n), parts.allSatisfy({ $0.count == n }) else { return nil }
    var c: RGB = 0
    for p in parts {
      // Für Swift sind auch vollbreite Ziffern sechzehnteilig, `Int` liest sie aber nicht
      guard p.allSatisfy({ $0.isASCII && $0.isHexDigit }), let v = Int(p, radix: 16) else { return nil }
      let b = named ? Int((Double(v) / Double((1 << (4 * n)) - 1) * 255).rounded()) : n == 1 ? v << 4 : v >> (4 * (n - 2))
      c = c << 8 | RGB(b)
    }
    return c
  }
  private func link(_ data: String) {
    let all = data.unicodeScalars
    guard let cut = all.firstIndex(of: ";") else { return }
    let head = all[..<cut], uri = String(all[all.index(after: cut)...])
    if uri.isEmpty {
      if head.allSatisfy(\.properties.isWhitespace) { cur.ext.link = nil; cur.updateExtended() }
      return
    }
    let id = head.split(separator: ":").first { $0.starts(with: "id=".unicodeScalars) }.map { String($0.dropFirst(3)) } ?? ""
    // Dieselbe Kennung mit demselben Ziel ist derselbe Link, auch über mehrere Zeilen
    if let l = lastLink, !id.isEmpty, l.id == id, l.uri == uri { cur.ext.link = l } else { cur.ext.link = Link(uri: uri, id: id) }
    lastLink = cur.ext.link
    cur.updateExtended()
  }
}
