#if canImport(UIKit)
import UIKit

/// Farben des Gehäuses aus GESTALTUNG.md, Tag und Nacht
enum Look {
  private static func pair(_ day: UInt32, _ night: UInt32) -> UIColor {
    func c(_ v: UInt32) -> UIColor { UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
    return UIColor { $0.userInterfaceStyle == .dark ? c(night) : c(day) }
  }
  static let lack = pair(0x3E5246, 0x222C26), high = pair(0x4C6255, 0x2E3A33), deep = pair(0x2F4036, 0x18201B), edge = pair(0x5C7265, 0x3D4A42)
  static let ink = pair(0xF1F4EA, 0xE4EAE1), quiet = pair(0xD5DED2, 0xA9B6AC)

  /// Das Schild „braucht dich“, bei Tag und Nacht gleich
  static let sign = pair(0xFFD02B, 0xFFD02B), signDeep = pair(0xD9A900, 0xD9A900), signInk = pair(0x1C1902, 0x1C1902)

  /// Ein Handy im Querformat ist so niedrig, dass doppelt so große Leisten vom Terminal nichts übrig ließen: Man sähe die Tasten, aber nicht mehr, worauf sie antworten
  static let mostWhenLow: CGFloat = 1.3
  static func low(_ t: UITraitCollection) -> Bool { t.verticalSizeClass == .compact }
  /// Schrift, die mit der Einstellung des Systems wächst, höchstens auf das Doppelte
  static func font(_ size: CGFloat, _ weight: UIFont.Weight = .regular, _ traits: UITraitCollection, most: CGFloat = 2) -> UIFont {
    UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: size, weight: weight), maximumPointSize: size * (low(traits) ? min(most, mostWhenLow) : most), compatibleWith: traits)
  }
  static func scale(_ v: CGFloat, _ traits: UITraitCollection) -> CGFloat { min(v * (low(traits) ? mostWhenLow : 2), max(v, UIFontMetrics(forTextStyle: .body).scaledValue(for: v, compatibleWith: traits))) }
}

extension UIView {
  /// Nur, wenn es sich ändert: UIStackView zählt mit, wie oft etwas während einer Bewegung verborgen wurde, etwa beim Drehen, und zeigt es dann nie wieder
  func hide(_ on: Bool) { if isHidden != on { isHidden = on } }
}

/// Zeichen im 16er-Raster mit 1,5 Strich und eckigen Enden, wie am Desktop
enum Icon {
  case up, down, left, right, search, close, copy, keyboard, keyboardOff, toEnd, enter

  private var path: [[(CGFloat, CGFloat)]] {
    switch self {
    case .up: [[(8, 13), (8, 3)], [(4, 7), (8, 3), (12, 7)]]
    case .down: [[(8, 3), (8, 13)], [(4, 9), (8, 13), (12, 9)]]
    case .left: [[(13, 8), (3, 8)], [(7, 4), (3, 8), (7, 12)]]
    case .right: [[(3, 8), (13, 8)], [(9, 4), (13, 8), (9, 12)]]
    case .search: [[(10.5, 10.5), (14, 14)]]
    case .close: [[(3.5, 3.5), (12.5, 12.5)], [(12.5, 3.5), (3.5, 12.5)]]
    case .copy: [[(5.5, 5.5), (13.5, 5.5), (13.5, 13.5), (5.5, 13.5), (5.5, 5.5), (5.6, 5.5)], [(10.5, 5.5), (10.5, 2.5), (2.5, 2.5), (2.5, 10.5), (5.5, 10.5)]]
    case .keyboard: [[(1.5, 3.5), (14.5, 3.5), (14.5, 12.5), (1.5, 12.5), (1.5, 3.5), (1.6, 3.5)], [(4, 6.5), (5, 6.5)], [(7.5, 6.5), (8.5, 6.5)], [(11, 6.5), (12, 6.5)], [(4.5, 9.5), (11.5, 9.5)]]
    case .keyboardOff: [[(1.5, 1.5), (14.5, 1.5), (14.5, 9.5), (1.5, 9.5), (1.5, 1.5), (1.6, 1.5)], [(4, 4), (5, 4)], [(7.5, 4), (8.5, 4)], [(11, 4), (12, 4)], [(4.5, 7), (11.5, 7)], [(5.5, 12), (8, 14.5), (10.5, 12)]]
    case .toEnd: [[(8, 2.5), (8, 10.5)], [(4, 6.5), (8, 10.5), (12, 6.5)], [(3, 13.5), (13, 13.5)]]
    case .enter: [[(13, 3), (13, 9), (3.5, 9)], [(7, 5.5), (3.5, 9), (7, 12.5)]]
    }
  }
  func image(_ size: CGFloat) -> UIImage {
    UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { r in
      let ctx = r.cgContext, k = size / 16
      ctx.scaleBy(x: k, y: k); ctx.setLineWidth(1.5); ctx.setLineCap(.butt); ctx.setLineJoin(.miter); ctx.setStrokeColor(UIColor.black.cgColor)
      for p in path { ctx.addLines(between: p.map { CGPoint(x: $0.0, y: $0.1) }) }
      if self == .search { ctx.addEllipse(in: CGRect(x: 2, y: 2, width: 10, height: 10)) }
      ctx.strokePath()
    }.withRenderingMode(.alwaysTemplate)
  }
}
#endif
