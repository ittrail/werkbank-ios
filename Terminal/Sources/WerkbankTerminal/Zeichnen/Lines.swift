#if canImport(UIKit)
import CoreGraphics

/// Strich- und Blockzeichen von Hand: Aus der Schrift kämen sie mit Lücken, weil die Zeile höher ist als das Zeichen.
/// Gezeichnet wird auf ganzen Bildpunkten, von Rand zu Rand der Zelle.
enum Lines {
  static func has(_ c: UInt32) -> Bool { (0x2500...0x259F).contains(c) || (0xE0B0...0xE0B7).contains(c) || c == 0x23BF }

  /// Links, rechts, oben, unten; 0 nichts, 1 dünn, 2 dick, 3 doppelt. Aus den Namen der Zeichen im Unicode-Verzeichnis erzeugt.
  private static let arms: [[Int]] = """
    1100 2200 0011 0022 .... .... .... .... .... .... .... .... 0101 0201 0102 0202 1001 2001 1002 2002 0110 0210 0120 0220 1010 2010 1020 2020 0111 0211 0121 0112
    0122 0221 0212 0222 1011 2011 1021 1012 1022 2021 2012 2022 1101 2101 1201 2201 1102 2102 1202 2202 1110 2110 1210 2210 1120 2120 1220 2220 1111 2111 1211 2211
    1121 1112 1122 2121 1221 2112 1212 2221 2212 2122 1222 2222 .... .... .... .... 3300 0033 0301 0103 0303 3001 1003 3003 0310 0130 0330 3010 1030 3030 0311 0133
    0333 3011 1033 3033 3301 1103 3303 3310 1130 3330 3311 1133 3333 .... .... .... .... .... .... .... 1000 0010 0100 0001 2000 0020 0200 0002 1200 0012 2100 0021
    """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map { $0.compactMap(\.wholeNumberValue) }

  /// `r` ist die Zelle in Punkten, y nach unten. Füllfarbe ist gesetzt.
  static func draw(_ c: UInt32, _ r: CGRect, _ ctx: CGContext, scale: CGFloat, width: CGFloat) {
    let w = (r.width * scale).rounded(), h = (r.height * scale).rounded()
    let thin = max(1, (width * scale).rounded()), thick = thin * 2 + 1
    ctx.saveGState()
    defer { ctx.restoreGState() }
    ctx.translateBy(x: r.minX, y: r.minY); ctx.scaleBy(x: 1 / scale, y: 1 / scale)
    ctx.setLineWidth(thin); ctx.setLineCap(.butt)
    func fill(_ x: CGFloat, _ y: CGFloat, _ x2: CGFloat, _ y2: CGFloat) { ctx.fill(CGRect(x: x, y: y, width: x2 - x, height: y2 - y)) }
    /// Anfang eines Strichs der Dicke `t`, der mittig liegt
    func mid(_ len: CGFloat, _ t: CGFloat) -> CGFloat { ((len - t) / 2).rounded(.down) }
    let cx = mid(w, thin) + thin / 2, cy = mid(h, thin) + thin / 2

    switch c {
    case 0x23BF: // ⎿ Claude Code hängt damit Ergebnisse an: ein Winkel, der oben an die Zeile darüber anschließt
      fill(mid(w, thin), 0, mid(w, thin) + thin, mid(h, thin) + thin); fill(mid(w, thin), mid(h, thin), w, mid(h, thin) + thin)
    case 0x2504...0x250B, 0x254C...0x254F:
      let n: CGFloat = c >= 0x254C ? 2 : c >= 0x2508 ? 4 : 3, heavy = c & 1 == 1, up = c >= 0x254C ? c >= 0x254E : c & 2 == 2, t = heavy ? thick : thin
      let len = up ? h : w, gap = max(1, (len / n / 3).rounded()), at = mid(up ? w : h, t)
      for i in 0..<Int(n) {
        let a = (len * CGFloat(i) / n).rounded() + (gap / 2).rounded(.down), b = (len * CGFloat(i + 1) / n).rounded() - (gap / 2).rounded(.up)
        if up { fill(at, a, at + t, b) } else { fill(a, at, b, at + t) }
      }
    case 0x256D...0x2570: // ╭ ╮ ╯ ╰
      let right = c == 0x256D || c == 0x2570, down = c == 0x256D || c == 0x256E, k = min(w, h) / 2
      let ex = right ? w : 0, ey = down ? h : 0, sx: CGFloat = right ? 1 : -1, sy: CGFloat = down ? 1 : -1
      ctx.move(to: CGPoint(x: cx, y: ey)); ctx.addLine(to: CGPoint(x: cx, y: cy + sy * k))
      ctx.addQuadCurve(to: CGPoint(x: cx + sx * k, y: cy), control: CGPoint(x: cx, y: cy)); ctx.addLine(to: CGPoint(x: ex, y: cy))
      ctx.replacePathWithStrokedPath(); ctx.fillPath()
    case 0x2571...0x2573:
      if c != 0x2572 { ctx.move(to: CGPoint(x: 0, y: h)); ctx.addLine(to: CGPoint(x: w, y: 0)) }
      if c != 0x2571 { ctx.move(to: .zero); ctx.addLine(to: CGPoint(x: w, y: h)) }
      ctx.replacePathWithStrokedPath(); ctx.fillPath()
    case 0x2500...0x257F:
      let a = arms[Int(c) - 0x2500]
      box(a, w, h, thin, thick, fill, mid)
    case 0x2580: fill(0, 0, w, (h / 2).rounded())
    case 0x2581...0x2588: fill(0, h - (h * CGFloat(c - 0x2580) / 8).rounded(), w, h)
    case 0x2589...0x258F: fill(0, 0, max(1, (w * CGFloat(0x2590 - c) / 8).rounded()), h)
    case 0x2590: fill((w / 2).rounded(), 0, w, h)
    case 0x2591...0x2593: ctx.setAlpha([0.25, 0.5, 0.75][Int(c) - 0x2591]); fill(0, 0, w, h)
    case 0x2594: fill(0, 0, w, max(1, (h / 8).rounded()))
    case 0x2595: fill(w - max(1, (w / 8).rounded()), 0, w, h)
    case 0x2596...0x259F:
      // Viertel: links oben, rechts oben, links unten, rechts unten
      let q = [0b0010, 0b0001, 0b1000, 0b1011, 0b1001, 0b1110, 0b1101, 0b0100, 0b0110, 0b0111][Int(c) - 0x2596], x = (w / 2).rounded(), y = (h / 2).rounded()
      if q & 8 != 0 { fill(0, 0, x, y) }
      if q & 4 != 0 { fill(x, 0, w, y) }
      if q & 2 != 0 { fill(0, y, x, h) }
      if q & 1 != 0 { fill(x, y, w, h) }
    case 0xE0B0, 0xE0B1, 0xE0B2, 0xE0B3: // Pfeilspitzen der Statuszeilen
      let left = c >= 0xE0B2, a = left ? w : 0, b = left ? 0 : w
      ctx.move(to: CGPoint(x: a, y: 0)); ctx.addLine(to: CGPoint(x: b, y: h / 2)); ctx.addLine(to: CGPoint(x: a, y: h))
      if c & 1 == 1 { ctx.replacePathWithStrokedPath() } else { ctx.closePath() }
      ctx.fillPath()
    case 0xE0B4...0xE0B7:
      let a = c >= 0xE0B6 ? w : 0
      ctx.addEllipse(in: CGRect(x: a - w, y: 0, width: 2 * w, height: h))
      if c & 1 == 1 { ctx.replacePathWithStrokedPath() }
      ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: h)); ctx.fillPath()
    default: break
    }
  }

  private static func box(_ a: [Int], _ w: CGFloat, _ h: CGFloat, _ thin: CGFloat, _ thick: CGFloat, _ fill: (CGFloat, CGFloat, CGFloat, CGFloat) -> Void, _ mid: (CGFloat, CGFloat) -> CGFloat) {
    func size(_ n: Int) -> CGFloat { n == 0 ? 0 : n == 1 ? thin : n == 2 ? thick : thin * 3 }
    let (l, r, u, d) = (a[0], a[1], a[2], a[3])
    // So weit reicht ein Arm über die Mitte, damit die Ecke geschlossen ist: bis zur Außenkante des dicksten Strichs quer dazu
    let across = max(size(u), size(d)), along = max(size(l), size(r))
    let vx = mid(w, across), hy = mid(h, along)
    /// Bei doppelten Strichen endet jeder der beiden dort, wo der querende ihn aufnimmt
    func horizontal(_ n: Int, from: CGFloat, to: CGFloat, left: Bool) {
      if n == 0 { return }
      let t = size(n), y = mid(h, t)
      if n != 3 {
        let crossing = u == 3 || d == 3
        // Ein einfacher Strich endet an der nahen Linie eines doppelten, außer er läuft durch
        let stop = crossing && !(l > 0 && r > 0) ? (u == 3 && d == 3 ? (left ? vx + thin : vx + across - thin) : (left ? vx + across : vx)) : (left ? vx + across : vx)
        if left { fill(from, y, max(stop, from), y + t) } else { fill(min(stop, to), y, to, y + t) }
        return
      }
      for (row, other) in [(CGFloat(0), u), (2 * thin, d)] {
        let inner = other == 3
        let stop: CGFloat = left ? (inner ? vx + thin : vx + across) : (inner ? vx + across - thin : vx)
        if left { fill(from, y + row, l > 0 && r > 0 && !inner ? w / 2 : stop, y + row + thin) } else { fill(l > 0 && r > 0 && !inner ? (w / 2).rounded(.down) : stop, y + row, to, y + row + thin) }
      }
    }
    func vertical(_ n: Int, from: CGFloat, to: CGFloat, up: Bool) {
      if n == 0 { return }
      let t = size(n), x = mid(w, t)
      if n != 3 {
        let crossing = l == 3 || r == 3
        let stop = crossing && !(u > 0 && d > 0) ? (l == 3 && r == 3 ? (up ? hy + thin : hy + along - thin) : (up ? hy + along : hy)) : (up ? hy + along : hy)
        if up { fill(x, from, x + t, max(stop, from)) } else { fill(x, min(stop, to), x + t, to) }
        return
      }
      for (col, other) in [(CGFloat(0), l), (2 * thin, r)] {
        let inner = other == 3
        let stop: CGFloat = up ? (inner ? hy + thin : hy + along) : (inner ? hy + along - thin : hy)
        if up { fill(x + col, from, x + col + thin, u > 0 && d > 0 && !inner ? h / 2 : stop) } else { fill(x + col, u > 0 && d > 0 && !inner ? (h / 2).rounded(.down) : stop, x + col + thin, to) }
      }
    }
    horizontal(l, from: 0, to: w, left: true); horizontal(r, from: 0, to: w, left: false)
    vertical(u, from: 0, to: h, up: true); vertical(d, from: 0, to: h, up: false)
  }
}
#endif
