import Foundation
@testable import TerminalKern

/// Ein Prüfstrom: Größe, dann Text und Größenwechsel im Wechsel
struct Strom {
  var cols = 80, rows = 24, tail: Int?
  var steps: [Any] = [], windows = true
  init(_ url: URL) throws {
    let j = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    cols = j["cols"] as! Int; rows = j["rows"] as! Int; tail = j["tail"] as? Int; steps = j["steps"] as! [Any]
    windows = j["windows"] as? Bool ?? true
  }
}

/// Schreibt den Inhalt des Terminals in derselben Form auf wie `Pruefung/abbild.mjs` den von xterm.js
func abbild(_ s: Strom) -> String {
  let t = Emulator(cols: s.cols, rows: s.rows); t.windows = s.windows
  var out = ""
  // Farbabfragen beantwortet bei xterm.js erst die Schicht im Browser, die Vergleichsfassung schweigt; geprüft in KernTests
  t.answer = { if !$0.hasPrefix("\u{1B}]") { out += $0 } }
  for step in s.steps { if let text = step as? String { t.feed(text) } else if let n = step as? [Int] { t.resize(n[0], n[1]) } }
  func bit(_ b: Bool) -> Int { b ? 1 : 0 }
  func json(_ s: String) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: [s], options: [.withoutEscapingSlashes]).dropFirst().dropLast(), as: UTF8.self) }
  let m = t.modes, mouse = ["NONE", "X10", "VT200", "DRAG", "ANY"][Int(t.mouse.rawValue)], encoding = ["DEFAULT", "SGR", "SGR_PIXELS"][Int(t.encoding.rawValue)]
  let shape = m.cursorShape.map { ["block", "underline", "bar"][Int($0.rawValue)] } ?? "-", blink = m.cursorBlink.map { "\(bit($0))" } ?? "-"
  var res = [
    "size \(t.cols)x\(t.rows) cursor \(t.buf.x),\(t.buf.y) base \(t.buf.base) lines \(t.buf.lines.count) alt \(bit(t.isAlt)) region \(t.buf.scrollTop)-\(t.buf.scrollBottom)",
    "modes hidden \(bit(t.cursorHidden)) app \(bit(m.appCursor)) keypad \(bit(m.appKeypad)) paste \(bit(m.bracketedPaste)) focus \(bit(m.focus)) sync \(bit(m.sync)) wrap \(bit(m.wrap)) origin \(bit(m.origin)) insert \(bit(m.insert)) mouse \(mouse) \(encoding) style \(shape) \(blink)",
    "title \(json(t.title))", "out \(json(out))",
  ]
  for (name, b) in [("normal", t.normal), ("alt", t.alt)] where b.lines.count > 0 && (name == "normal" || t.isAlt) {
    res.append("\(name) \(b.lines.count)")
    for y in (s.tail.map { max(0, b.lines.count - $0) } ?? 0)..<b.lines.count { res.append(row(b.lines[y]!)) }
  }
  return res.joined(separator: "\n") + "\n"
}

private func row(_ l: Line) -> String {
  var s = l.isWrapped ? ">" : "|", attr = "", last = "", n = 0
  func hex(_ v: UInt32) -> String { String(v, radix: 16) }
  func flush() { if n > 0 { s += " " + last + (n > 1 ? "*\(n)" : "") }; n = 0 }
  for x in 0..<l.length {
    let c = l[x], text = c.isCombined ? l.text(x).unicodeScalars.map { hex($0.value) }.joined(separator: "+") : c.code > 0 ? hex(c.code) : "_"
    let e = c.bg & Cell.extended != 0 ? l.ext[x] ?? Extended() : nil
    let a = "\(hex(c.fg))/\(hex(c.bg))" + (e.map { "/\(hex($0.raw))/\($0.link?.uri ?? "")" } ?? "")
    let cell = text + (c.width == 1 ? "" : ":\(c.width)")
    if a != attr { flush(); attr = a; s += " [\(a)]" }
    if cell == last, n > 0 { n += 1 } else { flush(); last = cell; n = 1 }
  }
  flush()
  return s
}
