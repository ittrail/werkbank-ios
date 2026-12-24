import SwiftUI

/// Die Pfade selbst kommen aus `gestaltung/` des Client-Kerns; hier werden sie einmal gelesen und dann behalten
extension Glyph {
  @MainActor var path: Path { if let p = Self.cache[self] { return p }; let p = PathReader.path(d); Self.cache[self] = p; return p }
  @MainActor private static var cache: [Glyph: Path] = [:]
}

/// Ein Zeichen in der Schriftfarbe. Wächst mit der Schrift bis zum Doppelten.
struct Icon: View {
  let glyph: Glyph
  var size: CGFloat = 18
  var filled = false
  @ScaledMetric(relativeTo: .body) private var unit: CGFloat = 1
  init(_ glyph: Glyph, _ size: CGFloat = 18, filled: Bool = false) { self.glyph = glyph; self.size = size; self.filled = filled }
  var body: some View {
    let s = size * min(2, max(1, unit)), k = s / 16
    let path = glyph.path.applying(CGAffineTransform(scaleX: k, y: k))
    ZStack {
      if filled { path.fill() }
      path.stroke(style: StrokeStyle(lineWidth: (glyph == .dots ? Masse.strichPunkte : Masse.strich) * k, lineCap: glyph.round ? .round : .square, lineJoin: .miter))
    }
    .frame(width: s, height: s).accessibilityHidden(true)
  }
}

/// Zwei Schilder, dazwischen die Leitung: ganz, unterbrochen oder erst als Punkt. Der Zustand steckt in der Form, nicht in der Farbe.
struct LinkMark: View {
  enum State { case on, off, dial }
  let state: State
  var size: CGFloat = 20
  @Environment(\.accessibilityReduceMotion) private var still
  @ScaledMetric(relativeTo: .body) private var unit: CGFloat = 1
  var body: some View {
    let s = size * min(2, max(1, unit)), k = s / 16, scale = CGAffineTransform(scaleX: k, y: k), line = StrokeStyle(lineWidth: 1.5 * k, lineCap: .square, lineJoin: .miter)
    ZStack {
      Glyph.plates.path.applying(scale).stroke(style: line)
      switch state {
      case .on: Glyph.wire.path.applying(scale).stroke(style: line)
      case .off: EmptyView()
      case .dial:
        TimelineView(.periodic(from: .init(timeIntervalSinceReferenceDate: 0), by: 0.7)) { c in
          Path { $0.move(to: CGPoint(x: 7.7 * k, y: 8 * k)); $0.addLine(to: CGPoint(x: 8.3 * k, y: 8 * k)) }.stroke(style: line)
            .opacity(still || Int(c.date.timeIntervalSinceReferenceDate / 0.7) % 2 == 0 ? 1 : 0.3)
        }
      }
    }
    .frame(width: s, height: s).accessibilityHidden(true)
  }
}

extension Glyph {
  /// Als Bild für Menüs des Systems, die nur Bilder nehmen
  @MainActor var image: Image {
    if let i = Self.images[self] { return i }
    let s: CGFloat = 20, k = s / 16
    let ui = UIGraphicsImageRenderer(size: CGSize(width: s, height: s)).image { c in
      let g = c.cgContext
      g.addPath(path.applying(CGAffineTransform(scaleX: k, y: k)).cgPath)
      g.setLineWidth((self == .dots ? 2.4 : 1.4) * k); g.setLineCap(round ? .round : .square); g.setLineJoin(.miter); g.strokePath()
    }
    let i = Image(uiImage: ui.withRenderingMode(.alwaysTemplate)); Self.images[self] = i; return i
  }
  @MainActor private static var images: [Glyph: Image] = [:]
}
/// Eintrag in einem Menü
struct MenuItem: View {
  let text: String, glyph: Glyph
  init(_ text: String, _ glyph: Glyph) { self.text = text; self.glyph = glyph }
  var body: some View { Label { Text(text) } icon: { glyph.image } }
}
