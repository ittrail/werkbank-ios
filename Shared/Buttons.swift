import SwiftUI

/// PlateButton mit einer festen Unterkante, die beim Drücken nachgibt.
struct PlateButton: ButtonStyle {
  enum Kind { case plain, main, danger, quiet, onSchild }
  var kind: Kind = .plain
  var wide = false
  @Environment(\.isEnabled) private var on
  func makeBody(configuration c: Configuration) -> some View {
    let edge: CGFloat = kind == .quiet || !on ? 0 : c.isPressed ? 1 : 2
    c.label.font(.body.weight(.semibold)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
      .foregroundStyle(ink).padding(.horizontal, kind == .quiet ? 10 : 16).padding(.vertical, 10)
      .frame(maxWidth: wide ? .infinity : nil, minHeight: 44)
      .background {
        if kind != .quiet {
          RoundedRectangle(cornerRadius: 7).fill(line)
          RoundedRectangle(cornerRadius: 6).fill(fill).padding([.top, .horizontal], 1).padding(.bottom, max(1, edge))
        } else if c.isPressed { RoundedRectangle(cornerRadius: 7).fill(Color.tisch3) }
      }
      .contentShape(.rect(cornerRadius: 7)).offset(y: c.isPressed && edge > 0 ? 1 : 0)
      .hoverEffect(.highlight)
  }
  private var ink: Color {
    if !on { return .ink2 }
    switch kind { case .main: return .aufGruen; case .danger: return .aufRot; case .onSchild: return .schildInk; default: return .ink }
  }
  private var fill: Color {
    if !on { return .tisch2 }
    switch kind { case .main: return .gruen; case .danger: return .rot; case .onSchild: return Color(uiColor: UIColor(rgb: 0xFFF1BF)); default: return .tisch }
  }
  private var line: Color {
    if !on { return .linie }
    switch kind { case .main: return .gruen.mix(with: .black, by: 0.3); case .danger: return .rot.mix(with: .black, by: 0.3); case .onSchild: return .schildInk2; default: return .linie2 }
  }
}
extension ButtonStyle where Self == PlateButton {
  static var plate: PlateButton { PlateButton() }
  static func plate(_ kind: PlateButton.Kind = .plain, wide: Bool = false) -> PlateButton { PlateButton(kind: kind, wide: wide) }
}

/// Zeichen und Text in einem PlateButton
struct IconLabel: View {
  let text: String, glyph: Glyph?
  init(_ text: String, _ glyph: Glyph? = nil) { self.text = text; self.glyph = glyph }
  var body: some View { HStack(spacing: 8) { if let glyph { Icon(glyph) }; Text(text) } }
}

/// PlateButton, der nur aus einem Zeichen besteht: 44 Punkte Ziel, mit Namen für VoiceOver.
struct IconButton: View {
  let glyph: Glyph, label: String
  var size: CGFloat = 20
  let run: () -> Void
  init(_ glyph: Glyph, _ label: String, size: CGFloat = 20, run: @escaping () -> Void) { self.glyph = glyph; self.label = label; self.size = size; self.run = run }
  var body: some View {
    Button(action: run) { Icon(glyph, size).frame(minWidth: 44, minHeight: 44).contentShape(.rect) }
      .buttonStyle(PressStyle()).hoverEffect(.highlight).accessibilityLabel(label).enlarged(glyph, label)
  }
}
/// Gibt beim Drücken einen Hauch nach, ohne zu verblassen
struct PressStyle: ButtonStyle {
  func makeBody(configuration c: Configuration) -> some View { c.label.background { if c.isPressed { RoundedRectangle(cornerRadius: 7).fill(.black.opacity(0.14)) } } }
}

/// Eingabefeld mit eingelassenem Rand
extension View {
  func field(focused: Bool = false) -> some View {
    padding(.horizontal, 12).padding(.vertical, 10).frame(minHeight: 44)
      .background { RoundedRectangle(cornerRadius: 7).fill(Color.tisch.shadow(.inner(color: .black.opacity(0.12), radius: 1, y: 1))) }
      .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(focused ? Color.gruen : .linie2, lineWidth: focused ? 2 : 1) }
  }
}

private struct Lines: ViewModifier {
  let n: Int
  @Environment(\.dynamicTypeSize) private var type
  func body(content: Content) -> some View { content.lineLimit(type.isAccessibilitySize ? nil : n).fixedSize(horizontal: false, vertical: type.isAccessibilitySize) }
}
extension View {
  /// Rollt mit Absicht zur Seite. Alles andere, was breiter ist als sein Fenster, ist ein Fehler, und die Prüfungen finden ihn daran.
  func sideways() -> some View { accessibilityIdentifier("quer") }
  /// Höchstens so viele Zeilen. Bei den großen Schriften fällt die Grenze weg: Dort wird umbrochen, nicht gekürzt.
  func lines(_ n: Int) -> some View { modifier(Lines(n: n)) }
  /// Leisten wachsen nur bis zur ersten der großen Stufen mit, wie die von iOS: Sonst bliebe bei den größten Schriften kein Platz mehr für den Inhalt.
  func bar() -> some View { dynamicTypeSize(...DynamicTypeSize.accessibility1) }
  /// Dafür zeigt langes Drücken darauf Zeichen und Wort groß in der Mitte
  func enlarged(_ glyph: Glyph, _ label: String) -> some View { accessibilityShowsLargeContentViewer { Icon(glyph, 40); Text(label) } }
}

/// Auswahl aus wenigen Dingen nebeneinander, wie Tasten in einer Blende
struct Segments<V: Hashable>: View {
  let label: String, options: [(V, String)]
  @Binding var value: V
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
    layout {
      ForEach(options, id: \.0) { o in
        let on = o.0 == value
        Button { value = o.0 } label: {
          Text(o.1).font(.subheadline.weight(on ? .semibold : .regular)).foregroundStyle(on ? Color.aufGruen : .ink).multilineTextAlignment(.center)
            .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 40).background(on ? Color.gruen : .clear, in: .rect(cornerRadius: 5)).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
      }
    }
    .padding(2).background(Color.tisch2, in: .rect(cornerRadius: 7)).overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.linie2) }
    .accessibilityElement(children: .contain).accessibilityLabel(label)
  }
}
