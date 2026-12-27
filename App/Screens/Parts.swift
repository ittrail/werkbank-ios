import SwiftUI
import WerkbankKern

extension EnvironmentValues {
  /// Steht auf Lack statt auf der Arbeitsfläche
  @Entry var onLacquer = false
  /// In einem Bereich am Tablet: kein Zurück, der Kopf liegt auf dem Tisch
  @Entry var inPane = false
  /// Quer am Handy lässt die Tastatur kaum Platz. Dann weichen Tabs, Kopf und Hinweise einer einzigen Zeile, sonst wäre das Feld verdeckt, in das man gerade schreibt.
  @Entry var low = false
}
/// Ob die Bildschirmtastatur da ist, wie UIKit es meldet
@MainActor @Observable final class ScreenKeyboard {
  static let shared = ScreenKeyboard()
  private(set) var up = false
  private init() {
    for name in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardWillHideNotification] {
      NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] n in
        let on = name == UIResponder.keyboardWillShowNotification, d = n.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0
        MainActor.assumeIsolated { if let self, self.up != on { withAnimation(on ? nil : .smooth(duration: d)) { self.up = on } } }
      }
    }
  }
}
/// Um jedes Blatt. Misst am Platz, der über der Tastatur bleibt, nicht am Gerät. Wurde die App am iPad gedreht und war danach die Tastatur einmal offen, hält SwiftUI ihren Platz
/// in jedem neuen Blatt frei, auch wenn sie längst zu ist (gemessen mit 27.2, UIKit meldet dort keinen Rand): Seine Knöpfe fehlten oder standen mittendrin. Darum zählt er nur,
/// solange sie da ist. Der GeometryReader nimmt jede Höhe an; ohne ihn ragte ein niedriges Blatt oben hinaus.
struct LowRoom: ViewModifier {
  func body(content: Content) -> some View {
    let up = ScreenKeyboard.shared.up
    GeometryReader { g in content.frame(maxWidth: .infinity, maxHeight: .infinity).environment(\.low, up && g.size.height < Nav.lowBelow) }.ignoresSafeArea(up ? [] : .keyboard, edges: .bottom)
  }
}
extension View {
  /// SwiftUI rollt nur den Text eines Feldes über die Tastatur, sein Rand bliebe dahinter. Quer fehlt der Platz darunter sonst ganz.
  func aboveKeys() -> some View { modifier(AboveKeys()) }
}
private struct AboveKeys: ViewModifier {
  @Environment(\.low) private var low
  func body(content: Content) -> some View { content.safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: low ? 14 : 0) } }
}
/// Die eine Zeile, die dann bleibt: wohin man schreibt und wie man wieder alles sieht
struct LowBar: View {
  let name: String
  /// Neben einer zweiten Hälfte steht der Knopf nur dort, wo die Tastatur ist
  var pc: String?, project: String?, typing = true
  @Environment(Store.self) private var store
  init(_ name: String) { self.name = name }
  init(_ route: Route, _ store: Store, typing: Bool = true) {
    let x = title(of: route, store); name = x.text; project = x.project; self.typing = typing
    if case .shell(_, let p) = route { pc = store.rights(p).pc.nonEmpty } else if case .session(let id) = route { pc = store.rights(id).pc.nonEmpty } else if let project { pc = store.rights(project).pc.nonEmpty }
  }
  var body: some View {
    HStack(spacing: 8) {
      HStack(spacing: 8) {
        if let p = project { ProjectMark(project: store.project(p), size: 19) }
        Text(name).font(.subheadline.weight(.semibold))
        if let pc { Text(pc).font(.subheadline).layoutPriority(1) }
      }
      .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
      if typing { Button(action: away) { Text(t("ios.keyboardDone")).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 44).contentShape(.rect) }.buttonStyle(PressStyle()).hoverEffect(.highlight) }
    }
    .frame(minHeight: 44).bar().padding(.leading, 16)
  }
  /// VoiceOver bleibt danach am Feld. Der Knopf ist dann ja weg, und es finge sonst oben auf der Seite an.
  private func away() {
    let field = UIResponder.first as? UIView
    field?.resignFirstResponder(); Task { try? await Task.sleep(for: .milliseconds(400)); UIAccessibility.post(notification: .layoutChanged, argument: field) }
  }
}

/// Eine Seite mit eigenem Kopf. Am Handy ist er aus Lack und trägt den Weg zurück, am Tablet liegt er auf dem Tisch unter den Tabs.
struct Page<Lead: View, Trail: View, Content: View>: View {
  @ViewBuilder var lead: Lead
  @ViewBuilder var trail: Trail
  @ViewBuilder var content: Content
  @Environment(\.inPane) private var pane
  @Environment(\.low) private var low
  @Environment(Nav.self) private var nav
  @Environment(Store.self) private var store
  var body: some View {
    VStack(spacing: 0) {
      // Am Tablet und am breiten Handy steht die Zeile dort, wo sonst die Tabs sind
      if low { if !pane { LowBar(nav.paths[nav.tab]?.last ?? .board, store).lackHead() } }
      else if pane { head.bar().padding(.leading, 14).padding(.trailing, 6).foregroundStyle(Color.ink).background(Color.tisch).overlay(alignment: .bottom) { Color.linie.frame(height: 1) } }
      else {
        VStack(spacing: 0) {
          if store.demo { DemoStrip() }
          head.padding(.leading, canGoBack ? 0 : 16).padding(.trailing, 6)
        }
        .bar().lackHead().environment(\.onLacquer, true)
      }
      // Ist der Inhalt höher als der Platz, etwa mit zwei Hinweisen in größter Schrift, fehlt unten etwas. Sonst schöbe er den Kopf unter die Uhr.
      content.frame(maxWidth: .infinity, maxHeight: .infinity).frame(minHeight: 0, maxHeight: .infinity, alignment: low ? .bottom : .top)
    }
    .background(Color.tisch)
  }
  private var canGoBack: Bool { !pane && !(nav.paths[nav.tab]?.isEmpty ?? true) }
  private var head: some View {
    HStack(spacing: 4) {
      if canGoBack { IconButton(.back, t("browser.back")) { nav.back() }.keyboardShortcut("[", modifiers: .command) }
      lead.frame(maxWidth: .infinity, alignment: .leading)
      trail
    }
    .padding(.vertical, 4).frame(minHeight: 52)
  }
}
extension Page where Lead == HeadTitle {
  init(_ title: String, @ViewBuilder trail: () -> Trail, @ViewBuilder content: () -> Content) { self.init(lead: { HeadTitle(title) }, trail: trail, content: content) }
}
struct HeadTitle: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View { Text(text).font(.engraved(22, .title2)).lineLimit(2).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader) }
}

/// Die Demo sagt immer, dass sie eine ist
struct DemoStrip: View {
  @Environment(AppModel.self) private var app
  var body: some View {
    HStack(spacing: 10) {
      Text(t("app.demoStrip")).font(.footnote.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
      Button { app.leaveDemo() } label: { Text(t("app.demoLeave")).underline().frame(minHeight: 44).contentShape(.rect) }.font(.footnote.weight(.semibold)).buttonStyle(PressStyle()).padding(.vertical, -6)
    }
    .bar().padding(.horizontal, 16).foregroundStyle(Color.lackInk).background(Color.lackTief)
  }
}

/// Überschrift eines Abschnitts auf dem Tisch
struct SectionTitle: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View { Heading(text, 19, .title3).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading) }
}

/// Was da stünde, wenn etwas da wäre, und was man tun kann
struct Blank<Action: View>: View {
  let title: String, text: String
  @ViewBuilder var action: Action
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Heading(title, 20, .title3)
      Text(text).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
      action.padding(.top, 8)
    }
    .frame(maxWidth: 460, alignment: .leading).padding(20).frame(maxWidth: .infinity, alignment: .leading)
  }
}
/// Die Seite steht noch offen, aber der PC zeigt sie nicht mehr. Ob es sie dort noch gibt oder sie nur nicht mehr freigegeben ist, erfährt die App nicht.
struct NotShown: View {
  let id: String, title: String
  @Environment(Store.self) private var store
  var body: some View {
    let pc = store.rights(id).pc
    Blank(pc.isEmpty ? t("app.gone") : t(title, ["name": pc]), t("remote.errRefused")).frame(maxHeight: .infinity, alignment: .top)
  }
}
extension Blank where Action == EmptyView { init(_ title: String, _ text: String) { self.init(title: title, text: text) { EmptyView() } } }

/// Ein Hinweis, der erklärt, warum etwas gerade nicht geht. Kein Gelb: Das heißt „braucht dich“.
struct Note: View {
  let text: String
  var glyph: Glyph?
  init(_ text: String, _ glyph: Glyph? = nil) { self.text = text; self.glyph = glyph }
  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      if let glyph { Icon(glyph, 17).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 } }
      Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
    }
    .foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 11)
    .background(Color.tisch3, in: .rect(cornerRadius: 7)).accessibilityElement(children: .combine)
  }
}

/// Kästchen mit einer Zahl. Gelb nur für „braucht dich“.
struct Badge: View {
  let n: Int
  var yellow = false
  var body: some View {
    Text(n.formatted(.number.locale(Texts.current.locale))).font(.engraved(14, .footnote)).monospacedDigit()
      .foregroundStyle(yellow ? Color.schildInk : .lackGruen).padding(.horizontal, 6).padding(.vertical, 3).frame(minWidth: 24)
      .background(yellow ? Color.schild : .lackTief, in: .rect(cornerRadius: 5)).fixedSize()
  }
}

/// Marke eines Projekts samt Punkt und Verblassen, wenn sein PC weg ist
struct ProjectMark: View {
  let project: Project?
  var size: CGFloat = 32
  var hung = false
  @Environment(Store.self) private var store
  @ScaledMetric(relativeTo: .body) private var unit: CGFloat = 1
  var body: some View {
    if let p = project {
      Mark(hue: Int(p.hue), mark: p.mark, size: (size * min(1.5, max(1, unit))).rounded(), dot: store.dot(p), hung: hung).opacity(p.offline ? 0.76 : 1)
    } else { Color.clear.frame(width: size, height: size) }
  }
}

/// Eine Sitzung in einer Liste: Marke, Zeichen, Titel, was los ist oder der letzte Prompt, Alter
struct SessionRow: View {
  let session: Session
  var yellow = false, mark = true, roomy = false
  @Environment(Store.self) private var store
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    let p = store.project(session.projectId)
    HStack(alignment: type.isAccessibilitySize ? .top : .center, spacing: 11) {
      if mark { ProjectMark(project: p, size: 34) }
      if !yellow && !type.isAccessibilitySize { AgentSign(look: session.look, size: 17) }
      VStack(alignment: .leading, spacing: 2) {
        Text(session.title).font(.body.weight(.medium)).foregroundStyle(yellow ? Color.schildInk : .ink).lines(roomy ? 1 : 2)
        Text(detail).font(.subheadline).foregroundStyle(yellow ? Color.schildInk2 : session.asks ? .ink : .ink2).lineLimit(type.isAccessibilitySize ? 3 : yellow ? 2 : 1)
        if type.isAccessibilitySize { age }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if roomy, !yellow {
        Text(Wording.state(session)).font(.subheadline).foregroundStyle(Color.ink).frame(width: 170, alignment: .leading).lineLimit(2)
        Text(p?.name ?? "").font(.subheadline).foregroundStyle(Color.ink2).frame(width: 130, alignment: .leading).lineLimit(1)
      }
      if !type.isAccessibilitySize { age.frame(minWidth: roomy ? 64 : 0, alignment: .trailing) }
    }
    .contentShape(.rect)
    .accessibilityElement(children: .ignore).accessibilityLabel(Wording.spoken(session, project: p?.name)).accessibilityAddTraits(.isButton)
  }
  private var age: some View { Text(Wording.ago(session.lastActivity)).font(.subheadline).monospacedDigit().foregroundStyle(yellow ? Color.schildInk2 : .ink2).fixedSize() }
  private var detail: String {
    if yellow { return session.state == .done ? t("sidebar.done") : Wording.state(session) }
    // Wo Platz ist, hat der Zustand seine eigene Spalte
    return roomy ? session.lastPrompt.nonEmpty ?? Wording.state(session) : Wording.line(session)
  }
}

/// Meldungszeile: kommt von unten, geht von selbst; mit Rückgängig, wo es geht
struct NoticeBar: View {
  @Environment(Store.self) private var store
  @Environment(\.accessibilityReduceMotion) private var still
  var body: some View {
    Group {
      if let n = store.notice {
        HStack(spacing: 12) {
          Text(n.text).font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
          if let id = n.undo { Button(t("common.undo")) { store.notice = nil; store.run { try await $0.undo(id: id) } }.font(.subheadline.weight(.semibold)).underline().frame(minHeight: 44) }
          IconButton(.close, t("common.closeMessage"), size: 16) { store.notice = nil }
        }
        .padding(.leading, 16).padding(.trailing, 4).padding(.vertical, 4).foregroundStyle(Color.lackInk)
        .background { RoundedRectangle(cornerRadius: 9).fill(Color.lackTief).overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Color.lackLinie) } }
        .frame(maxWidth: 520).padding(.horizontal, 12).padding(.bottom, 8)
        .transition(still ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        .task(id: n.id) { try? await Task.sleep(for: .seconds(n.error || n.undo != nil ? 9 : 4)); if !Task.isCancelled, store.notice?.id == n.id { store.notice = nil } }
      }
    }
    .animation(.snappy(duration: 0.22), value: store.notice)
  }
}

/// Derselbe Schalter, bei dem auch die Beschriftung daneben schaltet: Wo eine ganze Zeile dazugehört, trifft man sie leichter
struct WideToggle: ToggleStyle {
  @Environment(\.isEnabled) private var on
  func makeBody(configuration c: Configuration) -> some View {
    HStack(spacing: 12) {
      c.label.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).fixedSize(horizontal: false, vertical: true).contentShape(.rect).onTapGesture { if on { c.isOn.toggle() } }
      Toggle(isOn: c.$isOn) { c.label }.toggleStyle(.switch).tint(.gruen).labelsHidden()
    }
    .accessibilityElement(children: .ignore).accessibilityRepresentation { Toggle(isOn: c.$isOn) { c.label } }
  }
}
/// Schalter in der Farbe der Werkbank
struct PlateToggle: ToggleStyle {
  func makeBody(configuration c: Configuration) -> some View { Toggle(isOn: c.$isOn) { c.label }.toggleStyle(.switch).tint(.gruen) }
}
