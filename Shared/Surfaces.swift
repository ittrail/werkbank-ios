import SwiftUI

/// Hammerschlaglack: das Gehäuse. Kopf, Fuß, Leiste.
struct Lacquer: View {
  var body: some View { Color.lack.overlay { Image(uiImage: Self.tile).resizable(resizingMode: .tile) }.accessibilityHidden(true) }
  private static let tile: UIImage = {
    guard let u = Bundle.main.url(forResource: "hammerschlag", withExtension: "png"), let i = UIImage(contentsOfFile: u.path)?.cgImage else { return UIImage() }
    return UIImage(cgImage: i, scale: CGFloat(i.width) / Masse.kachelLack, orientation: .up)
  }()
}

/// Lochwand, an der die Marken hängen. Die Löcher sind gezeichnet, damit sie auf jedem Bildschirm scharf sind.
struct Pegboard: View {
  var body: some View {
    Color.wand
      .overlay { Image(uiImage: Self.holes).resizable(resizingMode: .tile) }
      .overlay(alignment: .top) { LinearGradient(colors: [.black.opacity(0.3), .clear], startPoint: .top, endPoint: .bottom).frame(height: 6) }
      .overlay(alignment: .bottom) { Color.black.opacity(0.35).frame(height: 1) }
      .accessibilityHidden(true)
  }
  static let step = Masse.kachelWand
  /// Ein Loch je Kachel: dunkel, oben tiefer Schatten, unten eine Lichtkante
  private static let holes: UIImage = {
    let f = UIGraphicsImageRendererFormat.preferred(); f.opaque = false
    return UIGraphicsImageRenderer(size: CGSize(width: step, height: step), format: f).image { c in
      let r: CGFloat = 2.9, m = step / 2, g = c.cgContext
      g.setFillColor(UIColor(white: 1, alpha: 0.13).cgColor); g.fillEllipse(in: CGRect(x: m - r, y: m - r + 1, width: 2 * r, height: 2 * r))
      g.setFillColor(UIColor(rgb: 0x1B241F).withAlphaComponent(0.92).cgColor); g.fillEllipse(in: CGRect(x: m - r, y: m - r, width: 2 * r, height: 2 * r))
    }
  }()
}

extension View {
  /// Kopf aus Lack: reicht unter die Statusleiste, unten eine dunkle Kante
  func lackHead() -> some View {
    foregroundStyle(Color.lackInk).background { Lacquer().ignoresSafeArea(edges: [.top, .horizontal]) }
  }
  func lackFoot() -> some View {
    foregroundStyle(Color.lackInk).background { Lacquer().overlay(alignment: .top) { Color.black.opacity(0.35).frame(height: 1) }.ignoresSafeArea(edges: [.bottom, .horizontal]) }
  }
  /// Eingelassenes Feld im Lack
  func recessed(_ radius: CGFloat = 7) -> some View {
    background { RoundedRectangle(cornerRadius: radius).fill(Color.lackTief.shadow(.inner(color: .black.opacity(0.4), radius: 1.5, y: 1))).overlay(alignment: .bottom) { EmptyView() } }
  }
}

/// Das gelbe Schild. Gelb heißt immer und nur „braucht dich“.
struct YellowPlate: View {
  var corners = RectangleCornerRadii(topLeading: 8, bottomLeading: 8, bottomTrailing: 8, topTrailing: 8)
  var body: some View {
    let s = UnevenRoundedRectangle(cornerRadii: corners)
    s.fill(Color.schildTief).overlay { s.fill(Color.schild).padding(.bottom, corners.bottomLeading > 0 ? 2 : 0) }
      .overlay(alignment: .top) { if corners.topLeading > 0 { Color.schildHoch.frame(height: 1).padding(.horizontal, corners.topLeading * 0.7) } }
  }
}

/// Geräte sind eckige Schilder aus Blech mit zwei Nieten, Projekte sind runde Marken.
struct NamePlate<Content: View>: View {
  var dim = false
  @ViewBuilder var content: Content
  var body: some View {
    HStack(spacing: 9) { rivet; content; rivet }
      .font(.engraved(18, .headline)).foregroundStyle(Color.blechInk)
      .padding(.horizontal, 9).padding(.top, 7).padding(.bottom, 6)
      .background {
        RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.45)).offset(y: 1)
        RoundedRectangle(cornerRadius: 4).fill(Color.blech).overlay(alignment: .top) { Color.white.opacity(0.55).frame(height: 1).padding(.horizontal, 3) }
      }
      .brightness(dim ? -0.14 : 0)
  }
  private var rivet: some View { Circle().fill(Color(uiColor: UIColor(rgb: 0x5D6A62))).frame(width: 5, height: 5).accessibilityHidden(true) }
}
