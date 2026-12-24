/// Zerlegt den Bytestrom in Zeichen und Steuerfolgen: Automat nach Paul Williams (vt100.net), Übergänge wie in xterm.js
/// (common/parser/EscapeSequenceParser.ts). Er ruft das Terminal direkt; Umwege über Verzeichnisse kosteten bei jeder Farbe Zeit.
struct Params {
  static let most = 32
  private(set) var count = 0
  private var values: [Int32] = Array(repeating: 0, count: Params.most)
  private var subs: [Int32] = Array(repeating: 0, count: Params.most), subCount = 0
  private var from: [Int] = Array(repeating: 0, count: Params.most), upTo: [Int] = Array(repeating: 0, count: Params.most)
  private var full = false, subsFull = false, digitIsSub = false

  mutating func reset() { count = 0; subCount = 0; full = false; subsFull = false; digitIsSub = false; add() }
  mutating func add() {
    digitIsSub = false
    if count >= Params.most { full = true; return }
    from[count] = subCount; upTo[count] = subCount; values[count] = 0; count += 1
  }
  mutating func addSub() {
    digitIsSub = true
    if count == 0 { return }
    if full || subCount >= Params.most { subsFull = true; return }
    subs[subCount] = -1; subCount += 1; upTo[count - 1] += 1
  }
  mutating func digit(_ d: Int32) {
    if full || (digitIsSub ? subCount : count) == 0 || (digitIsSub && subsFull) { return }
    func next(_ v: Int32) -> Int32 { v == -1 ? d : Int32(min(Int64(v) * 10 + Int64(d), Int64(Int32.max))) }
    if digitIsSub { subs[subCount - 1] = next(subs[subCount - 1]) } else { values[count - 1] = next(values[count - 1]) }
  }
  /// Fehlt ein Wert, gilt 0 wie bei einem leeren
  @inline(__always) subscript(_ i: Int) -> Int { i < count ? Int(values[i]) : 0 }
  /// Der Wert als Anzahl: 0 heißt 1, und mehr als `most` bewirkt nicht mehr
  @inline(__always) func times(_ i: Int = 0, _ most: Int = .max) -> Int { min(max(1, self[i]), most) }
  func hasSubs(_ i: Int) -> Bool { upTo[i] > from[i] }
  func subs(_ i: Int) -> ArraySlice<Int32> { subs[from[i]..<upTo[i]] }
}

enum State: UInt8 { case ground, escape, escapeIntermediate, csiEntry, csiParam, csiIntermediate, csiIgnore, string, osc, dcsEntry, dcsParam, dcsIgnore, dcsIntermediate, dcsPass }
enum Action: UInt8 { case ignore, error, print, execute, oscStart, oscPut, oscEnd, csi, param, collect, esc, clear, dcsHook, dcsPut, dcsUnhook }

/// Alle Zeichen ab U+00A0 verhalten sich gleich
let wideChar: UInt32 = 0xA0

/// Je Zustand 256 Einträge: Aktion in den oberen, Folgezustand in den unteren vier Bit
let transitions: [UInt8] = {
  var t = [UInt8](repeating: Action.error.rawValue << 4 | State.ground.rawValue, count: 16 * 256)
  func on(_ codes: some Sequence<Int>, _ s: State, _ a: Action, _ next: State) { for c in codes { t[Int(s.rawValue) << 8 | c] = a.rawValue << 4 | next.rawValue } }
  let printable = 0x20..<0x7F, execute = Array(0..<0x18) + [0x19] + Array(0x1C..<0x20), prefix = 0x3C..<0x40, middle = 0x20..<0x30, digits = 0x30..<0x3C, final = 0x40..<0x7F
  on(printable, .ground, .print, .ground)
  for raw in 0...State.dcsPass.rawValue {
    let s = State(rawValue: raw)!
    on([0x18, 0x1A, 0x99, 0x9A], s, .execute, .ground)
    on(0x80..<0x98, s, .execute, .ground)
    on([0x9C], s, .ignore, .ground); on([0x1B], s, .clear, .escape); on([0x9D], s, .oscStart, .osc)
    on([0x98, 0x9E, 0x9F], s, .ignore, .string); on([0x9B], s, .clear, .csiEntry); on([0x90], s, .clear, .dcsEntry)
  }
  on(execute, .ground, .execute, .ground)
  on(execute, .escape, .execute, .escape); on([0x7F], .escape, .ignore, .escape)
  on(execute, .osc, .ignore, .osc)
  for s in [State.csiEntry, .csiParam, .csiIgnore, .csiIntermediate, .escapeIntermediate] { on(execute, s, .execute, s); on([0x7F], s, .ignore, s) }
  on([0x5D], .escape, .oscStart, .osc); on(0x20..<0x80, .osc, .oscPut, .osc); on([0x9C, 0x1B, 0x18, 0x1A, 0x07], .osc, .oscEnd, .ground)
  on([0x58, 0x5E, 0x5F], .escape, .ignore, .string); on(printable, .string, .ignore, .string); on(execute + [0x7F], .string, .ignore, .string)
  on([0x5B], .escape, .clear, .csiEntry)
  on(final, .csiEntry, .csi, .ground); on(digits, .csiEntry, .param, .csiParam); on(prefix, .csiEntry, .collect, .csiParam)
  on(digits, .csiParam, .param, .csiParam); on(final, .csiParam, .csi, .ground); on(prefix, .csiParam, .ignore, .csiIgnore)
  on(0x20..<0x40, .csiIgnore, .ignore, .csiIgnore); on(final, .csiIgnore, .ignore, .ground)
  on(middle, .csiEntry, .collect, .csiIntermediate); on(middle, .csiIntermediate, .collect, .csiIntermediate); on(middle, .csiParam, .collect, .csiIntermediate)
  on(0x30..<0x40, .csiIntermediate, .ignore, .csiIgnore); on(final, .csiIntermediate, .csi, .ground)
  on(middle, .escape, .collect, .escapeIntermediate); on(middle, .escapeIntermediate, .collect, .escapeIntermediate)
  on(0x30..<0x7F, .escapeIntermediate, .esc, .ground)
  on(0x30..<0x50, .escape, .esc, .ground); on(0x51..<0x58, .escape, .esc, .ground); on([0x59, 0x5A, 0x5C], .escape, .esc, .ground); on(0x60..<0x7F, .escape, .esc, .ground)
  on([0x50], .escape, .clear, .dcsEntry)
  for s in [State.dcsEntry, .dcsParam, .dcsIntermediate, .dcsIgnore] { on(execute + [0x7F], s, .ignore, s) }
  on(middle, .dcsEntry, .collect, .dcsIntermediate); on(digits, .dcsEntry, .param, .dcsParam); on(prefix, .dcsEntry, .collect, .dcsParam)
  on(printable, .dcsIgnore, .ignore, .dcsIgnore)
  on(digits, .dcsParam, .param, .dcsParam); on(prefix, .dcsParam, .ignore, .dcsIgnore); on(middle, .dcsParam, .collect, .dcsIntermediate)
  on(middle, .dcsIntermediate, .collect, .dcsIntermediate); on(0x30..<0x40, .dcsIntermediate, .ignore, .dcsIgnore)
  for s in [State.dcsEntry, .dcsParam, .dcsIntermediate] { on(final, s, .dcsHook, .dcsPass) }
  on(execute, .dcsPass, .dcsPut, .dcsPass); on(printable, .dcsPass, .dcsPut, .dcsPass); on([0x7F], .dcsPass, .ignore, .dcsPass)
  on([0x1B, 0x9C, 0x18, 0x1A], .dcsPass, .dcsUnhook, .ground)
  let w = Int(wideChar)
  on([w], .ground, .print, .ground); on([w], .osc, .oscPut, .osc); on([w], .csiIgnore, .ignore, .csiIgnore); on([w], .dcsIgnore, .ignore, .dcsIgnore); on([w], .dcsPass, .dcsPut, .dcsPass)
  return t
}()

/// UTF-8 zu Zeichen, auch wenn ein Zeichen über zwei Blöcke verteilt ankommt. Ungültiges fällt wie in xterm.js weg.
struct Decoder {
  private var pending: UInt32 = 0, missing = 0, length = 0

  mutating func decode(_ src: UnsafeBufferPointer<UInt8>, into dst: UnsafeMutablePointer<UInt32>) -> Int {
    var n = 0, i = 0
    let end = src.count
    while i < end {
      let b = src[i]
      if missing > 0 {
        if b & 0xC0 != 0x80 { missing = 0; continue } // abgebrochen: Dieses Byte beginnt etwas Neues
        i += 1; pending = pending << 6 | UInt32(b & 0x3F); missing -= 1
        if missing == 0, valid { dst[n] = pending; n += 1 }
        continue
      }
      if b < 0x80 {
        while i < end, src[i] < 0x80 { dst[n] = UInt32(src[i]); n += 1; i += 1 }
        continue
      }
      i += 1
      if b & 0xE0 == 0xC0 { pending = UInt32(b & 0x1F); missing = 1 } else if b & 0xF0 == 0xE0 { pending = UInt32(b & 0x0F); missing = 2 } else if b & 0xF8 == 0xF0 { pending = UInt32(b & 0x07); missing = 3 }
      length = missing
    }
    return n
  }
  private var valid: Bool {
    switch length {
    case 1: pending >= 0x80
    case 2: pending >= 0x800 && !(0xD800...0xDFFF).contains(pending) && pending != 0xFEFF
    default: pending >= 0x10000 && pending <= 0x10FFFF
    }
  }
  mutating func reset() { missing = 0 }
}
