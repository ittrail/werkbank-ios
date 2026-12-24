import SwiftUI

/// Liest die Pfadangaben der Zeichen (`d` aus SVG). Kann, was dort vorkommt: M L H V C A Z, groß wie klein, auch mehrere Wertegruppen hintereinander.
enum PathReader {
  static func path(_ d: String) -> Path {
    var p = Path(), at = CGPoint.zero, start = CGPoint.zero, cmd: Character = "M"
    var s = Scanner(d)
    while let c = s.command(or: cmd) {
      cmd = c
      let rel = c.isLowercase, o = rel ? at : .zero
      switch c.uppercased() {
      case "M":
        guard let x = s.number(), let y = s.number() else { return p }
        at = CGPoint(x: o.x + x, y: o.y + y); start = at; p.move(to: at)
        cmd = rel ? "l" : "L" // Weitere Paare nach M sind Linien
      case "L":
        guard let x = s.number(), let y = s.number() else { return p }
        at = CGPoint(x: o.x + x, y: o.y + y); p.addLine(to: at)
      case "H":
        guard let x = s.number() else { return p }
        at.x = o.x + x; p.addLine(to: at)
      case "V":
        guard let y = s.number() else { return p }
        at.y = o.y + y; p.addLine(to: at)
      case "C":
        guard let a = s.number(), let b = s.number(), let c = s.number(), let d = s.number(), let x = s.number(), let y = s.number() else { return p }
        at = CGPoint(x: o.x + x, y: o.y + y)
        p.addCurve(to: at, control1: CGPoint(x: o.x + a, y: o.y + b), control2: CGPoint(x: o.x + c, y: o.y + d))
      case "A":
        guard let rx = s.number(), let ry = s.number(), let turn = s.number(), let large = s.flag(), let sweep = s.flag(), let x = s.number(), let y = s.number() else { return p }
        let to = CGPoint(x: o.x + x, y: o.y + y)
        arc(&p, from: at, to: to, rx: rx, ry: ry, turn: turn * .pi / 180, large: large, sweep: sweep); at = to
      case "Z":
        p.closeSubpath(); at = start
      default: return p
      }
    }
    return p
  }

  /// Bogen nach dem Anhang der SVG-Vorschrift: vom Endpunkt zum Mittelpunkt, dann in Stücken bis 90 Grad als Kurven.
  private static func arc(_ p: inout Path, from a: CGPoint, to b: CGPoint, rx: CGFloat, ry: CGFloat, turn: CGFloat, large: Bool, sweep: Bool) {
    guard rx != 0, ry != 0, a != b else { p.addLine(to: b); return }
    var rx = abs(rx), ry = abs(ry)
    let c = cos(turn), s = sin(turn), dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2
    let x = c * dx + s * dy, y = -s * dx + c * dy, over = x * x / (rx * rx) + y * y / (ry * ry)
    if over > 1 { rx *= sqrt(over); ry *= sqrt(over) }
    let den = rx * rx * y * y + ry * ry * x * x
    let k = (large == sweep ? -1 : 1) * sqrt(max(0, (rx * rx * ry * ry - den) / den))
    let cx = k * rx * y / ry, cy = -k * ry * x / rx
    let mid = CGPoint(x: c * cx - s * cy + (a.x + b.x) / 2, y: s * cx + c * cy + (a.y + b.y) / 2)
    let from = atan2((y - cy) / ry, (x - cx) / rx)
    var span = atan2((-y - cy) / ry, (-x - cx) / rx) - from
    if sweep, span < 0 { span += 2 * .pi } else if !sweep, span > 0 { span -= 2 * .pi }
    let n = max(1, Int(ceil(abs(span) / (.pi / 2) - 0.001))), step = span / CGFloat(n), h = 4 / 3 * tan(step / 4)
    func at(_ u: CGFloat, _ v: CGFloat) -> CGPoint { CGPoint(x: mid.x + c * rx * u - s * ry * v, y: mid.y + s * rx * u + c * ry * v) }
    for i in 0..<n {
      let t = from + step * CGFloat(i), u = t + step
      p.addCurve(to: i == n - 1 ? b : at(cos(u), sin(u)), control1: at(cos(t) - h * sin(t), sin(t) + h * cos(t)), control2: at(cos(u) + h * sin(u), sin(u) - h * cos(u)))
    }
  }

  private struct Scanner {
    let s: [Character]; var i = 0
    init(_ d: String) { s = Array(d) }
    mutating func skip() { while i < s.count, s[i] == " " || s[i] == "," || s[i] == "\n" { i += 1 } }
    /// Der nächste Befehl; steht dort eine Zahl, gilt der vorige weiter
    mutating func command(or last: Character) -> Character? {
      skip()
      guard i < s.count else { return nil }
      if s[i].isLetter { i += 1; return s[i - 1] }
      return last
    }
    mutating func flag() -> Bool? {
      skip()
      guard i < s.count, s[i] == "0" || s[i] == "1" else { return nil }
      i += 1; return s[i - 1] == "1"
    }
    mutating func number() -> CGFloat? {
      skip()
      let from = i; var dot = false
      if i < s.count, s[i] == "-" || s[i] == "+" { i += 1 }
      while i < s.count, s[i].isNumber || (s[i] == "." && !dot) { if s[i] == "." { dot = true }; i += 1 }
      return Double(String(s[from..<i])).map { CGFloat($0) }
    }
  }
}
