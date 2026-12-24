import Foundation

/// Farbe als 0xRRGGBB
public typealias RGB = UInt32

/// Farben des Terminals. `desktop` ist die Palette der Werkbank am Rechner.
public struct Theme: Equatable, Sendable {
  public var background: RGB, foreground: RGB, cursor: RGB, cursorText: RGB, selection: RGB
  public var match: RGB, activeMatch: RGB
  public var ansi: [RGB]

  public static let desktop = Theme(
    background: 0x141B17, foreground: 0xDCE3DA, cursor: 0xFFD02B, cursorText: 0x141B17, selection: 0x3E5A4C, match: 0x6B5A12, activeMatch: 0xFFD02B,
    ansi: [0x1E2722, 0xF08070, 0x8CCB9B, 0xE9C46A, 0x7FB2E5, 0xC9A0DC, 0x7CCBC4, 0xDCE3DA, 0x7E8C83, 0xFF9F90, 0xA9E0B5, 0xFFDE8A, 0xA5CCF3, 0xDEBDEB, 0xA0E2DC, 0xFFFFFF])
  /// Bei Nacht liegt das Terminal wie die ganze App eine Stufe tiefer
  public static let night: Theme = { var t = desktop; t.background = 0x101613; t.cursorText = 0x101613; return t }()

  /// Alle 256 Farben: die 16 eigenen, der Farbwürfel und die Grautreppe von xterm
  public static func table(_ ansi: [RGB]) -> [RGB] {
    let v: [RGB] = [0, 95, 135, 175, 215, 255]
    var t = ansi
    for i in 0..<216 { t.append(v[i / 36 % 6] << 16 | v[i / 6 % 6] << 8 | v[i % 6]) }
    for i in 0..<24 { let c = RGB(8 + i * 10); t.append(c << 16 | c << 8 | c) }
    return t
  }
}

/// Helligkeit und Mindestkontrast, gerechnet wie in xterm.js (common/Color.ts), damit dieselbe Schrift dieselbe Farbe bekommt
public enum Contrast {
  private static let linear: [Double] = (0..<256).map { i in
    let s = Double(i) / 255
    return s <= 0.03928 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
  }
  public static func luminance(_ c: RGB) -> Double { linear[Int(c >> 16 & 255)] * 0.2126 + linear[Int(c >> 8 & 255)] * 0.7152 + linear[Int(c & 255)] * 0.0722 }
  private static func between(_ a: Double, _ b: Double) -> Double { a < b ? (b + 0.05) / (a + 0.05) : (a + 0.05) / (b + 0.05) }
  public static func ratio(_ a: RGB, _ b: RGB) -> Double { between(luminance(a), luminance(b)) }

  /// Schriftfarbe, die auf dem Grund mindestens `min` erreicht; reicht sie schon, bleibt sie, wie sie ist.
  public static func ensure(_ bg: RGB, _ fg: RGB, _ min: Double) -> RGB {
    let b = luminance(bg)
    if between(b, luminance(fg)) >= min { return fg }
    let darker = luminance(fg) < b
    let first = step(b, fg, min, darker: darker), r = between(b, luminance(first))
    if r >= min { return first }
    let second = step(b, fg, min, darker: !darker)
    return r > between(b, luminance(second)) ? first : second
  }
  private static func step(_ bg: Double, _ fg: RGB, _ min: Double, darker: Bool) -> RGB {
    var c = [Int(fg >> 16 & 255), Int(fg >> 8 & 255), Int(fg & 255)]
    func rgb() -> RGB { RGB(c[0]) << 16 | RGB(c[1]) << 8 | RGB(c[2]) }
    while between(bg, luminance(rgb())) < min, c.contains(where: { darker ? $0 > 0 : $0 < 255 }) {
      for i in 0..<3 { c[i] = darker ? c[i] - Int((Double(c[i]) * 0.1).rounded(.up)) : Swift.min(255, c[i] + Int((Double(255 - c[i]) * 0.1).rounded(.up))) }
    }
    return rgb()
  }
}
