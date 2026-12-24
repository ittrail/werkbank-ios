#if canImport(UIKit)
import CoreText
import UIKit

/// Schriften und Zellmaß für eine Größe. Die Zelle ist wie am Desktop so breit wie ein Zeichen und 1,15-mal so hoch wie die Zeile,
/// gerundet auf ganze Bildpunkte: Sonst wären Spalten verschieden breit und Striche unscharf.
@MainActor final class Faces {
  struct Placed { let font: CTFont, glyph: CGGlyph }
  let size: CGFloat, scale: CGFloat, cell: CGSize
  /// Grundlinie, gemessen von der Oberkante der Zelle
  let baseline: CGFloat
  let ascent: CGFloat, underline: CGFloat
  /// Normal, fett, kursiv, beides
  let mono: [CTFont]
  private let symbols: [CTFont]
  private var known: [[UInt32: CGGlyph]] = [[:], [:], [:], [:]], other: [UInt32: Placed?] = [:]

  private static func load(_ name: String, _ ext: String) -> CTFontDescriptor {
    guard let url = Bundle.module.url(forResource: "Schrift/\(name)", withExtension: ext), let d = try? Data(contentsOf: url), let f = CTFontManagerCreateFontDescriptorFromData(d as CFData) else {
      preconditionFailure("Schrift \(name) fehlt im Paket")
    }
    return f
  }
  private static let monoFiles = ["Regular", "Bold", "Italic", "BoldItalic"].map { load("CascadiaMono-\($0)", "otf") }
  private static let symbolFiles = ["NotoSansSymbols2-Werkbank", "NotoSansSymbols-Werkbank"].map { load($0, "ttf") }
  private static var recent: [Faces] = []

  static func of(_ size: CGFloat, _ scale: CGFloat) -> Faces {
    if let f = recent.first(where: { $0.size == size && $0.scale == scale }) { return f }
    let f = Faces(size, scale)
    recent = [f] + recent.prefix(3)
    return f
  }
  static func font(_ size: CGFloat, bold: Bool = false) -> UIFont { UIFont(descriptor: monoFiles[bold ? 1 : 0] as UIFontDescriptor, size: size) }

  private init(_ size: CGFloat, _ scale: CGFloat) {
    self.size = size; self.scale = scale
    mono = Faces.monoFiles.map { CTFontCreateWithFontDescriptor($0, size, nil) }
    symbols = Faces.symbolFiles.map { CTFontCreateWithFontDescriptor($0, size, nil) }
    var g = CGGlyph(), c: UniChar = 0x57, adv = CGSize.zero
    CTFontGetGlyphsForCharacters(mono[0], &c, &g, 1)
    CTFontGetAdvancesForGlyphs(mono[0], .horizontal, &g, &adv, 1)
    let up = CTFontGetAscent(mono[0]), down = CTFontGetDescent(mono[0])
    let w = max(1, (adv.width * scale).rounded()) / scale, h = ((up + down) * 1.15 * scale).rounded(.up) / scale
    cell = CGSize(width: w, height: h)
    ascent = up
    baseline = (((h - up - down) / 2 + up) * scale).rounded() / scale
    underline = max(1, (size * scale / 15).rounded(.down)) / scale
  }

  func glyph(_ code: UInt32, _ face: Int) -> CGGlyph? {
    if let g = known[face][code] { return g == 0 ? nil : g }
    let g = Faces.lookup(mono[face], code)
    known[face][code] = g
    return g == 0 ? nil : g
  }
  /// Zeichen, die Cascadia Mono fehlen, als Schriftzeichen statt als buntes Emoji: ⏺ ✳ ⚠ ✔ …
  func symbol(_ code: UInt32) -> Placed? {
    if let p = other[code] { return p }
    var r: Placed?
    for f in symbols { let g = Faces.lookup(f, code); if g != 0 { r = Placed(font: f, glyph: g); break } }
    other[code] = .some(r)
    return r
  }
  private static func lookup(_ f: CTFont, _ code: UInt32) -> CGGlyph {
    guard let u = Unicode.Scalar(code) else { return 0 }
    var c = Array(String(u).utf16), g = [CGGlyph](repeating: 0, count: 2)
    return CTFontGetGlyphsForCharacters(f, &c, &g, c.count) ? g[0] : 0
  }
}
#endif
