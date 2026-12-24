// Tasten und Maus zu Bytes, wie xterm.js sie sendet (common/input/Keyboard.ts, common/services/CoreMouseService.ts).

public enum Key: Hashable, Sendable {
  case up, down, left, right, home, end, pageUp, pageDown, insert, delete, backspace, tab, enter, escape
  case function(Int)
}
public struct Mods: OptionSet, Sendable, Hashable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
  public static let shift = Mods(rawValue: 1), alt = Mods(rawValue: 2), ctrl = Mods(rawValue: 4)
}

public enum Input {
  private static let esc = "\u{1B}"

  public static func bytes(_ k: Key, _ m: Mods = [], appCursor: Bool = false) -> String {
    let n = m.rawValue + 1
    func cursor(_ c: String) -> String { n > 1 ? "\(esc)[1;\(n)\(c)" : (appCursor ? "\(esc)O" : "\(esc)[") + c }
    func tilde(_ c: Int) -> String { n > 1 ? "\(esc)[\(c);\(n)~" : "\(esc)[\(c)~" }
    switch k {
    case .up: return cursor("A")
    case .down: return cursor("B")
    case .right: return cursor("C")
    case .left: return cursor("D")
    case .home: return cursor("H")
    case .end: return cursor("F")
    case .pageUp: return tilde(5)
    case .pageDown: return tilde(6)
    case .insert: return tilde(2)
    case .delete: return tilde(3)
    case .backspace: return (m.contains(.alt) ? esc : "") + (m.contains(.ctrl) ? "\u{8}" : "\u{7F}")
    case .tab: return m.contains(.shift) ? "\(esc)[Z" : "\t"
    // Umschalt+Enter macht in Claude Code eine neue Zeile, wie am Desktop
    case .enter: return m.contains(.alt) || m == .shift ? "\(esc)\r" : "\r"
    case .escape: return m.contains(.alt) ? esc + esc : esc
    case .function(let i):
      if (1...4).contains(i) { let c = ["P", "Q", "R", "S"][i - 1]; return n > 1 ? "\(esc)[1;\(n)\(c)" : "\(esc)O\(c)" }
      let codes = [15, 17, 18, 19, 20, 21, 23, 24]
      return (5...12).contains(i) ? tilde(codes[i - 5]) : ""
    }
  }

  /// Zeichen mit Strg und Alt. Ohne Entsprechung bleibt das Zeichen, wie es ist: Verschluckte Tasten sind schlimmer als falsche.
  public static func bytes(_ s: String, _ m: Mods) -> String {
    guard m.contains(.ctrl) || m.contains(.alt) else { return s }
    var r = s
    if m.contains(.ctrl), s.unicodeScalars.count == 1, let c = control(s.lowercased().unicodeScalars.first!.value) { r = String(Character(Unicode.Scalar(c))) }
    return m.contains(.alt) ? esc + r : r
  }
  private static func control(_ c: UInt32) -> UInt8? {
    switch c {
    case 0x61...0x7A: UInt8(c - 0x60)
    case 0x20, 0x40, 0x32: 0 // Leertaste, @, 2
    case 0x5B, 0x33: 27 // [ 3
    case 0x5C, 0x34: 28
    case 0x5D, 0x35: 29
    case 0x5E, 0x36: 30
    case 0x5F, 0x37, 0x2F, 0x2D: 31 // _ 7 / -
    case 0x38, 0x3F: 127
    default: nil
    }
  }

  /// Text so, wie ein Terminal Eingefügtes bekommt. Steuerzeichen fallen weg: Sie könnten das Einfügen beenden und den Rest abschicken.
  public static func pasted(_ s: String) -> String {
    var r = String.UnicodeScalarView(), lastCR = false
    for u in s.unicodeScalars {
      switch u.value {
      case 0x0D: r.append("\r"); lastCR = true; continue
      case 0x0A: if !lastCR { r.append("\r") }
      case 0x09: r.append(u)
      case 0x00..<0x20, 0x7F..<0xA0: break
      default: r.append(u)
      }
      lastCR = false
    }
    return String(r)
  }
}

public struct MouseEvent: Sendable, Equatable {
  public enum Button: Int, Sendable { case left = 0, middle = 1, right = 2, none = 3, wheel = 4 }
  public enum Action: Int, Sendable { case up = 0, down = 1, left = 2, right = 3, move = 32 }
  public var button: Button, action: Action, col: Int, row: Int, x: Int, y: Int, mods: Mods
  /// Spalte und Zeile ab 0, `x` und `y` in Bildpunkten für den Modus 1016
  public init(_ button: Button, _ action: Action, col: Int, row: Int, x: Int = 0, y: Int = 0, mods: Mods = []) {
    self.button = button; self.action = action; self.col = col; self.row = row; self.x = x; self.y = y; self.mods = mods
  }
}

extension Emulator {
  /// Meldung an das Programm, oder nichts, wenn es sie in diesem Modus nicht haben will
  public func bytes(_ e: MouseEvent) -> String? {
    var e = e
    if mouse == .none || e.col < 0 || e.col >= cols || e.row < 0 || e.row >= rows { return nil }
    switch mouse {
    case .none: return nil
    case .x10:
      if e.button == .wheel || e.action != .down { return nil }
      e.mods = []
    case .vt200: if e.action == .move { return nil }
    case .drag: if e.action == .move, e.button == .none { return nil }
    case .any: break
    }
    var code = (e.mods.contains(.ctrl) ? 16 : 0) | (e.mods.contains(.shift) ? 4 : 0) | (e.mods.contains(.alt) ? 8 : 0)
    if e.button == .wheel { code |= 64 | e.action.rawValue } else {
      code |= e.button.rawValue
      if e.action == .move { code |= 32 } else if e.action == .up, encoding == .plain { code |= 3 }
    }
    if encoding == .plain {
      let v = [code + 32, e.col + 33, e.row + 33]
      // Die Leitung trägt Text in UTF-8; größere Werte kämen dort als zwei Bytes an und hießen etwas anderes
      return v.allSatisfy { $0 < 128 } ? "\u{1B}[M" + v.map { String(Character(Unicode.Scalar(UInt8($0)))) }.joined() : nil
    }
    let final = e.action == .up && e.button != .wheel ? "m" : "M", p = encoding == .sgrPixels ? (e.x, e.y) : (e.col + 1, e.row + 1)
    return "\u{1B}[<\(code);\(p.0);\(p.1)\(final)"
  }
}
