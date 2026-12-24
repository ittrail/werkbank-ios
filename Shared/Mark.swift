import SwiftUI

/// Die Projektmarke: gelochte Emaille-Disc mit zwei eingeschlagenen Buchstaben.
struct Mark: View {
  let hue: Int, mark: String
  var size: CGFloat = 32
  /// Farbe des PC-Punkts; nil = kein Punkt, "" = Punkt ohne eigene Farbe
  var dot: String?
  /// Hängt an einem Haken der Pegboard
  var hung = false
  var body: some View {
    let small = size < 18, color = Color.enamel[((hue % 12) + 12) % 12]
    ZStack {
      Disc(small: small).fill(.black.opacity(hung ? 0.4 : 0.45), style: .init(eoFill: true)).offset(y: hung ? 2.5 : 1).blur(radius: hung ? 1.2 : 0)
      Disc(small: small).fill(color, style: .init(eoFill: true))
      Disc(small: small).stroke(.white.opacity(0.62), lineWidth: size / 24 * 0.9)
      // Gezeichnet, nicht gesetzt: Die Buchstaben sind ein Bild und wachsen mit der Marke, nicht mit der Schriftgröße
      if !small { Canvas { c, s in c.draw(Text(mark).font(.stamped(size * 0.46)).foregroundStyle(.white), at: CGPoint(x: s.width / 2, y: s.height / 2 + size * 0.13)) } }
      if hung { Circle().fill(Color(uiColor: UIColor(rgb: 0xD9DED6))).frame(width: size * 0.15, height: size * 0.15).shadow(color: .black.opacity(0.7), radius: 1, y: 1).offset(y: -size * 0.37) }
    }
    .frame(width: size, height: size)
    .overlay(alignment: .bottomTrailing) { if let dot { PeerDot(color: dot, size: max(6, (size * 0.28).rounded())) } }
    .accessibilityHidden(true)
  }
}

/// Die eigene Marke der Werkbank, wie im App-Symbol: gelb, mit eingeschlagenem Rand und W
struct OwnMark: View {
  var size: CGFloat = 80
  var body: some View {
    ZStack {
      Disc(small: false).fill(.black.opacity(0.35), style: .init(eoFill: true)).offset(y: size * 0.035).blur(radius: size * 0.03)
      Disc(small: false).fill(Color.schildTief, style: .init(eoFill: true)).offset(y: size * 0.018)
      Disc(small: false).fill(Color.schild, style: .init(eoFill: true))
      Circle().strokeBorder(Color.schildInk, lineWidth: size * 0.022).padding(size * 0.045)
      Canvas { c, s in c.draw(Text("W").font(.custom("D-DIN-Bold", fixedSize: size * 0.62)).foregroundStyle(Color.schildInk), at: CGPoint(x: s.width / 2, y: s.height / 2 + size * 0.1)) }
    }
    .frame(width: size, height: size).accessibilityHidden(true)
  }
}

private struct Disc: Shape {
  let small: Bool
  func path(in r: CGRect) -> Path {
    let k = r.width / 24, hole: CGRect = small ? CGRect(x: 8.6, y: 4.2, width: 6.8, height: 6.8) : CGRect(x: 10.25, y: 2.1, width: 3.5, height: 3.5)
    var p = Path(ellipseIn: r)
    p.addEllipse(in: CGRect(x: r.minX + hole.minX * k, y: r.minY + hole.minY * k, width: hole.width * k, height: hole.height * k))
    return p
  }
}

/// Winziger Punkt: auf welchem PC das Projekt liegt. Heller Kern, dunkler Ring; auf Emaille trägt der Kern, auf hellem Grund der Ring.
struct PeerDot: View {
  let color: String
  var size: CGFloat = 8
  var body: some View {
    Circle().fill(Color(hex: color) ?? Color(uiColor: UIColor(rgb: 0xE9EDE6))).frame(width: size, height: size)
      .background { Circle().fill(Color(uiColor: UIColor(rgb: 0x131A16))).padding(-1.5) }.accessibilityHidden(true)
  }
}

/// Das Zeichen, das Claude Code in den Tab schreibt: ✳ bereit, bei der Arbeit im Wechsel ◐ und ◑. Selbst gezeichnet, damit es überall gleich aussieht.
struct AgentSign: View {
  enum Look: Equatable, Sendable { case parked, ready, busy, needs }
  let look: Look
  var size: CGFloat = 16
  /// Auf Lack statt auf der Arbeitsfläche
  var onLack = false
  @Environment(\.accessibilityReduceMotion) private var still
  @ScaledMetric(relativeTo: .body) private var unit: CGFloat = 1
  var body: some View {
    let s = size * min(1.8, max(1, unit))
    Group {
      if look == .busy {
        TimelineView(.periodic(from: .init(timeIntervalSinceReferenceDate: 0), by: 0.95)) { c in
          Half(right: !still && Int(c.date.timeIntervalSinceReferenceDate / 0.95) % 2 == 1)
        }
        .foregroundStyle(onLack ? Color.lackGruen : .gruen)
      } else {
        Star().stroke(style: StrokeStyle(lineWidth: s * 0.07, lineCap: .round))
          .foregroundStyle(look == .needs ? Color.schildInk : look == .parked ? (onLack ? .lackInk2 : .ink2) : (onLack ? .lackInk : .ink))
          .opacity(look == .parked ? 0.8 : 1)
          .background { if look == .needs { RoundedRectangle(cornerRadius: 4).fill(Color.schild).padding(-s * 0.06) } }
      }
    }
    .frame(width: s, height: s).accessibilityHidden(true)
  }
}
private struct Star: Shape {
  func path(in r: CGRect) -> Path {
    var p = Path(); let m = CGPoint(x: r.midX, y: r.midY), l = r.width * 0.38
    for i in 0..<4 { let a = CGFloat(i) * .pi / 4; p.move(to: CGPoint(x: m.x - cos(a) * l, y: m.y - sin(a) * l)); p.addLine(to: CGPoint(x: m.x + cos(a) * l, y: m.y + sin(a) * l)) }
    return p
  }
}
private struct Half: View {
  let right: Bool
  var body: some View {
    GeometryReader { g in
      let s = g.size.width, r = s * 0.36, m = CGPoint(x: s / 2, y: s / 2)
      Path { $0.addEllipse(in: CGRect(x: m.x - r, y: m.y - r, width: 2 * r, height: 2 * r)) }.stroke(lineWidth: s * 0.075)
      Path { $0.addArc(center: m, radius: r, startAngle: .degrees(right ? -90 : 90), endAngle: .degrees(right ? 90 : 270), clockwise: false); $0.closeSubpath() }.fill()
    }
  }
}
