import Foundation

public enum MouseMode: UInt8, Sendable { case none, x10, vt200, drag, any }
public enum MouseEncoding: UInt8, Sendable { case plain, sgr, sgrPixels }
public enum CursorShape: UInt8, Sendable { case block, underline, bar }

/// Schalter, die das Programm im Terminal stellt
public struct Modes: Sendable, Equatable {
  public var appCursor = false, appKeypad = false, bracketedPaste = false, focus = false, sync = false
  public var cursorShape: CursorShape?, cursorBlink: Bool?
  public init() {}
  var origin = false, wrap = true, reverseWrap = false, insert = false
}

/// Ein Terminal ohne Bild: nimmt die Ausgabe des Programms entgegen und hält Bildschirm, Verlauf und Schalter. Übertragen aus
/// xterm.js 6.0 (common/InputHandler.ts), das am Desktop dieselben Bytes darstellt; `Pruefung/` vergleicht beide Zelle für Zelle.
/// Nicht für mehrere Fäden zugleich: Wer ihn benutzt, sperrt.
public final class Emulator {
  public internal(set) var cols: Int, rows: Int
  public internal(set) var modes = Modes(), mouse = MouseMode.none, encoding = MouseEncoding.plain
  public internal(set) var cursorHidden = false, title = ""
  /// Vom Programm mit OSC 4, 10, 11 und 12 geänderte Farben; Schlüssel 256 Schrift, 257 Grund, 258 Schreibmarke
  public internal(set) var colors: [Int: RGB] = [:]
  /// Palette, aus der Farbabfragen beantwortet werden
  public var theme = Theme.desktop
  /// Antworten des Terminals an das Programm
  public var answer: (String) -> Void = { _ in }

  let clock = Clock(), history: Int
  var normal: Buffer, alt: Buffer, buf: Buffer
  var cur = Attributes()
  var blinkOption = true, newlineMode = false
  weak var lastLink: Link?
  // Zeichensätze G0 bis G3
  var charsets: [Charset?] = [nil, nil, nil, nil], level = 0, charset: Charset?
  // Zustand des Automaten
  var state = State.ground, params = Params(), collected: UInt32 = 0, join: Int = 0
  var oscID = -1, oscPhase = OscPhase.idle, payload: [UInt32] = [], keepPayload = false
  private var decoder = Decoder()
  static let chunk = 16384
  private let codes = UnsafeMutablePointer<UInt32>.allocate(capacity: Emulator.chunk + 1)
  enum OscPhase { case idle, id, payload, abort }

  public init(cols: Int, rows: Int, history: Int = 12000) {
    (self.cols, self.rows) = Emulator.sane(cols, rows); self.history = history
    normal = Buffer(cols: self.cols, rows: self.rows, history: history, clock: clock)
    alt = Buffer(cols: self.cols, rows: self.rows, history: nil, clock: clock)
    normal.fillRows(); buf = normal; params.reset()
  }
  deinit { codes.deallocate() }

  // MARK: Von außen

  public func feed(_ bytes: UnsafeBufferPointer<UInt8>) {
    var i = 0
    while i < bytes.count {
      let n = min(Emulator.chunk, bytes.count - i)
      let count = decoder.decode(UnsafeBufferPointer(rebasing: bytes[i..<(i + n)]), into: codes)
      parse(codes, count)
      i += n
    }
  }
  public func feed(_ s: String) { var s = s; s.withUTF8 { feed($0) } }
  /// Die Größe kommt vom Rechner. Eine unsinnige darf nicht den Speicher füllen, darum gelten dieselben Grenzen wie unter Android.
  private static func sane(_ cols: Int, _ rows: Int) -> (Int, Int) { (min(1000, max(2, cols)), min(500, max(1, rows))) }
  public func resize(_ cols: Int, _ rows: Int) {
    let (c, r) = Emulator.sane(cols, rows)
    if c == self.cols, r == self.rows { return }
    self.cols = c; self.rows = r
    for b in [normal, alt] { b.resize(c, r, windows: windows); b.extendTabs(from: c) }
  }
  public func reset() {
    cur = Attributes(); modes = Modes(); mouse = .none; encoding = .plain; cursorHidden = false; colors = [:]
    blinkOption = true; newlineMode = false
    charsets = [nil, nil, nil, nil]; level = 0; charset = nil
    normal = Buffer(cols: cols, rows: rows, history: history, clock: clock)
    alt = Buffer(cols: cols, rows: rows, history: nil, clock: clock)
    normal.fillRows(); buf = normal
    resetParser()
  }

  /// Das Programm läuft unter Windows, also hinter ConPTY
  public var windows = true
  /// Zählt, wie oft der Rechner den Bildschirm ganz neu geschickt hat
  public internal(set) var epoch = 0
  public var isAlt: Bool { buf === alt }
  public var lineCount: Int { buf.lines.count }
  /// Oberste Zeile des Bildschirms; darüber liegt der Verlauf
  public var base: Int { buf.base }
  /// Zeilen, die oben aus dem Verlauf gefallen sind. `trimmed + i` ist die bleibende Nummer der Zeile `i`.
  public var trimmed: Int { buf.lines.trimmed }
  public var cursor: (x: Int, y: Int) { (buf.x, buf.y) }
  public func line(_ i: Int) -> Line? { i >= 0 && i < buf.lines.count ? buf.lines[i] : nil }
  /// Blinken die Schreibmarke und ihre Form: Das Programm geht vor, sonst gilt ein blinkender Block wie am Desktop
  public var cursorShape: CursorShape { modes.cursorShape ?? .block }
  public var cursorBlinks: Bool { modes.cursorBlink ?? blinkOption }
  /// Speicher der Zeilen in Byte
  public var bytes: Int {
    var n = 0
    for b in [normal, alt] { for i in 0..<b.lines.count { n += b.lines[i]!.bytes } }
    return n
  }

  // MARK: Automat

  func resetParser() {
    state = .ground; params.reset(); collected = 0; join = 0
    oscID = -1; oscPhase = .idle; payload = []; keepPayload = false
  }
  private func clear() { params.reset(); collected = 0 }

  private func parse(_ data: UnsafePointer<UInt32>, _ n: Int) {
    transitions.withUnsafeBufferPointer { table in
      var i = 0
      while i < n {
        var code = data[i]
        let t = table[Int(state.rawValue) << 8 | Int(code < wideChar ? code : wideChar)]
        var next = State(rawValue: t & 15).unsafelyUnwrapped
        switch Action(rawValue: t >> 4).unsafelyUnwrapped {
        case .print:
          var j = i + 1
          while j < n, case let c = data[j], c >= 0x20, c <= 0x7E || c >= wideChar { j += 1 }
          print(data, i, j)
          i = j - 1
        case .execute: execute(code); join = 0
        case .ignore, .error: break
        case .csi: csi(collected &<< 8 | code); join = 0
        case .param:
          while true {
            switch code {
            case 0x3B: params.add()
            case 0x3A: params.addSub()
            default: params.digit(Int32(code) - 48)
            }
            if i + 1 < n, case let c = data[i + 1], c > 0x2F, c < 0x3C { i += 1; code = c } else { break }
          }
        case .collect: collected = collected &<< 8 | code
        case .esc: esc(collected &<< 8 | code); join = 0
        case .clear: clear()
        case .dcsHook: payload = []; keepPayload = collected &<< 8 | code == 0x2471 // DECRQSS
        case .dcsPut:
          var j = i + 1
          while j < n, case let c = data[j], c != 0x18, c != 0x1A, c != 0x1B, c <= 0x7F || c >= wideChar { j += 1 }
          keep(data, i, j)
          i = j - 1
        case .dcsUnhook:
          if keepPayload, code != 0x18, code != 0x1A { statusString(text(payload)) }
          payload = []; keepPayload = false
          if code == 0x1B { next = .escape }
          clear(); join = 0
        case .oscStart: oscID = -1; oscPhase = .id; payload = []; keepPayload = false
        case .oscPut:
          var j = i + 1
          while j < n, case let c = data[j], c >= 0x20, c <= 0x7F || c >= wideChar { j += 1 }
          oscPut(data, i, j)
          i = j - 1
        case .oscEnd:
          if oscPhase == .id || oscPhase == .payload, code != 0x18, code != 0x1A { osc(oscID, text(payload)) }
          oscID = -1; oscPhase = .idle; payload = []; keepPayload = false
          if code == 0x1B { next = .escape }
          clear(); join = 0
        }
        state = next
        i += 1
      }
    }
  }
  private func oscPut(_ data: UnsafePointer<UInt32>, _ from: Int, _ to: Int) {
    var i = from
    if oscPhase == .id {
      while i < to {
        let c = data[i]
        i += 1
        if c == 0x3B { oscPhase = .payload; keepPayload = Emulator.knownOSC.contains(oscID); break }
        if c < 0x30 || c > 0x39 || oscID > 9999 { oscPhase = .abort; return }
        oscID = max(0, oscID) * 10 + Int(c) - 48
      }
    }
    if oscPhase == .payload, i < to { keep(data, i, to) }
  }
  /// Sammelt nur, was jemand auswertet, und nie ohne Grenze: Ein Programm, das den Abschluss schuldig bleibt, füllt sonst den Speicher.
  private func keep(_ data: UnsafePointer<UInt32>, _ from: Int, _ to: Int) {
    if !keepPayload { return }
    if payload.count + to - from > 1_000_000 { payload = []; keepPayload = false; if oscPhase == .payload { oscPhase = .abort }; return }
    payload.append(contentsOf: UnsafeBufferPointer(start: data + from, count: to - from))
  }
  private func text(_ c: [UInt32]) -> String {
    var s = String.UnicodeScalarView()
    for v in c { if let u = Unicode.Scalar(v) { s.append(u) } }
    return String(s)
  }

  // MARK: Zeichen schreiben

  /// Leere Zelle, wie Löschen und Rollen sie hinterlassen: nur die Grundfarbe bleibt
  var erased: Cell { Cell(bg: cur.bg & 0x3FF_FFFF) }

  func print(_ data: UnsafePointer<UInt32>, _ start: Int, _ end: Int) {
    let cols = cols, wrap = modes.wrap, insert = modes.insert, buf = buf, set = charset
    let blank = Cell(fg: cur.fg, bg: cur.bg)
    var row = buf.lines[buf.base + buf.y]!, x = buf.x, join = join
    row.open()
    if x > 0, end > start, row.width(x - 1) == 2 { row.put(x - 1, 0, 1, cur) }
    var pos = start
    while pos < end {
      var code = data[pos]
      pos += 1
      if code < 127, let set { code = set[code] }
      var width = Widths.of(code), old = 0
      if width == 0, join > 0 { old = join; width = join; join = width } else { join = width }
      let joined = old > 0
      if x + width - old > cols {
        if wrap {
          let above = row
          var c = x - old
          x = old; buf.y += 1
          if buf.y == buf.scrollBottom + 1 {
            buf.y -= 1; scroll(wrapped: true)
          } else {
            if buf.y >= rows { buf.y = rows - 1 }
            buf.lines[buf.base + buf.y]!.isWrapped = true
          }
          row = buf.lines[buf.base + buf.y]!; row.open()
          if old > 0 { row.copy(above, c, 0, old, reverse: false) }
          if c < cols { above.open() } // Rollen hat die Zeile womöglich schon verkleinert
          while c < cols { above.put(c, 0, 1, cur); c += 1 }
        } else {
          x = cols - 1
          if width == 2 { continue }
        }
      }
      if joined, x > 0 {
        row.add(x - (row.width(x - 1) > 0 ? 1 : 2), code, width)
        continue
      }
      if insert {
        row.insert(x, width, blank, cur.ext)
        if row.width(cols - 1) == 2 { row.put(cols - 1, 0, 1, cur) }
      }
      if x < row.length { row.put(x, code, width, cur) } // Ein Zeichen ohne Breite am rechten Rand hat keinen Platz
      x += 1
      if width == 2 { row.put(x, 0, 0, cur); x += 1 }
    }
    self.join = join; buf.x = x
    if x < cols, end > start, row.width(x) == 0, !row.hasContent(x) { row.put(x, 0, 1, cur) }
  }

  /// Rollt den Bereich um eine Zeile nach oben. Nur vom obersten Rand aus wandert Text in den Verlauf.
  func scroll(wrapped: Bool = false) {
    let top = buf.base + buf.scrollTop, bottom = buf.base + buf.scrollBottom, fill = erased
    if buf.scrollTop == 0 {
      let full = buf.lines.isFull
      if bottom == buf.lines.count - 1 {
        if full { buf.lines.recycle().recycle(cols, fill, isWrapped: wrapped) } else { buf.lines.push(buf.blank(cols, fill, wrapped: wrapped)) }
      } else { buf.lines.insert(bottom + 1, buf.blank(cols, fill, wrapped: wrapped)) }
      if !full { buf.base += 1 }
      if buf.base > 0 { buf.lines[buf.base - 1]!.pack() }
    } else {
      buf.lines.shift(top + 1, bottom - top, up: true)
      buf.lines[bottom] = buf.blank(cols, fill, wrapped: wrapped)
    }
  }
}
