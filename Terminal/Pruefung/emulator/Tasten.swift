import Foundation

/// Alle Tasten mit allen Zusatztasten und alle Mausmeldungen, in derselben Form wie tasten.mjs
enum Tasten {
  static func write(_ to: String) {
    var out = ""
    let keys: [(String, Key)] = [("UP", .up), ("DOWN", .down), ("RIGHT", .right), ("LEFT", .left), ("HOME", .home), ("END", .end), ("PAGE_UP", .pageUp), ("PAGE_DOWN", .pageDown), ("INSERT", .insert), ("DELETE", .delete), ("BACKSPACE", .backspace), ("TAB", .tab), ("ENTER", .enter), ("ESCAPE", .escape)] + (1...12).map { ("F\($0)", .function($0)) }
    for (n, k) in keys { for m in 0..<8 { for app in [false, true] { out += "\(n) \(m) \(app) \(Lauf.json(Input.bytes(k, Mods(rawValue: m), appCursor: app)))\n" } } }
    let t = Emulator(cols: 100, rows: 30, history: 10)
    for (mode, md) in [("NONE", MouseMode.none), ("X10", .x10), ("VT200", .vt200), ("DRAG", .drag), ("ANY", .any)] {
      for (enc, set) in [("DEFAULT", ""), ("SGR", "\u{1B}[?1006h"), ("SGR_PIXELS", "\u{1B}[?1016h")] {
        let on = ["NONE": "", "X10": "\u{1B}[?9h", "VT200": "\u{1B}[?1000h", "DRAG": "\u{1B}[?1002h", "ANY": "\u{1B}[?1003h"][mode]!
        Array(("\u{1B}c" + on + set).utf8).withUnsafeBufferPointer { t.feed($0) }
        precondition(t.mouse == md)
        for (b, button) in [("LEFT", MouseEvent.Button.left), ("MIDDLE", .middle), ("RIGHT", .right), ("NONE", .none), ("WHEEL", .wheel)] {
          for (a, action) in [("UP", MouseEvent.Action.up), ("DOWN", .down), ("MOVE", .move)] {
            for m in 0..<8 { for (col, row) in [(0, 0), (9, 4), (90, 10), (94, 3), (99, 29)] {
              if b == "WHEEL", a == "MOVE" { continue }
              let s = t.bytes(MouseEvent(button, action, col: col, row: row, x: col * 8, y: row * 17, mods: Mods(rawValue: m)))
              out += "maus \(mode) \(enc) \(b) \(a) \(m) \(col),\(row) \(s.map(Lauf.json) ?? "null")\n"
            } }
          }
        }
      }
    }
    try! out.write(toFile: to, atomically: true, encoding: .utf8)
  }
}
