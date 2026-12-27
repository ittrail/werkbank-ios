import SwiftUI
import WerkbankKern

/// Entscheidet nach der Breite des Fensters, nicht nach dem Gerät: ab 700 Punkten die Aufteilung des Desktops, darunter ein Brett zum Mitnehmen
struct RootView: View {
  @Environment(AppModel.self) private var app
  @Environment(Nav.self) private var nav
  @Environment(Settings.self) private var settings
  var body: some View {
    GeometryReader { g in
      // Wechselt beim Drehen die Aufteilung, ginge zu, was gerade zur Auswahl offen ist, etwa die Fotos
      let wide = nav.choosing ? nav.wide : g.size.width >= Nav.wideFrom
      Group {
        if let store = app.store {
          // Blätter und Rückfragen hängen über der Verzweigung. In einer der Aufteilungen gingen sie beim Drehen zu und neu auf, und alles Eingetippte wäre weg.
          ZStack {
            if app.firstStart { WelcomeScreen() }
            else if wide { PadRoot() }
            else { PhoneRoot() }
          }
          .onChange(of: nav.current) { _, r in if let r { store.opened(r) } } // Für „Zuletzt geöffnet“ in der leeren Suche
          .modifier(Sheets()).environment(\.low, g.size.height < Nav.lowBelow).environment(store).id(ObjectIdentifier(store))
        } else if let trouble = app.trouble { Blank(title: "Werkbank", text: trouble) { Button(t("session.retry")) { app.openReal() }.buttonStyle(.plate(.main)) }.frame(maxHeight: .infinity).foregroundStyle(Color.ink).background { Color.tisch.ignoresSafeArea() } } else { Pegboard().ignoresSafeArea() }
      }
      .onChange(of: wide, initial: true) { _, wide in nav.layout(wide: wide); app.arrive() }
    }
    .background(ControlsRoom()).tint(.gruen).id(settings.language ?? "")
  }
}
/// In einem verkleinerten Fenster liegen am iPad oben links die Knöpfe des Systems. Sie bekommen einen Streifen für sich, sonst säßen sie auf „Zurück“ und auf der Marke.
private struct ControlsRoom: UIViewRepresentable {
  final class Probe: UIView {
    override func didMoveToWindow() { super.didMoveToWindow(); fit() }
    override func layoutSubviews() { super.layoutSubviews(); fit() }
    override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); fit() }
    private func fit() {
      guard #available(iOS 26, *), traitCollection.userInterfaceIdiom == .pad, let w = window, let root = w.rootViewController else { return }
      let room = max(0, w.edgeInsets(for: .safeArea(cornerAdaptation: .vertical)).top - w.safeAreaInsets.top)
      if abs(root.additionalSafeAreaInsets.top - room) > 0.5 { root.additionalSafeAreaInsets.top = room }
    }
  }
  func makeUIView(context _: Context) -> Probe { let v = Probe(); v.isUserInteractionEnabled = false; return v }
  func updateUIView(_: Probe, context _: Context) {}
}

/// Zeigt, was ein Weg meint
struct RouteView: View {
  let route: Route
  var body: some View {
    switch route {
    case .board: BoardScreen()
    case .session(let id): SessionScreen(id: id).id(id)
    case .project(let id, let area): ProjectScreen(id: id, area: area)
    case .asset(let id): AssetScreen(id: id).id(id)
    case .shell(let pty, let project): ShellScreen(pty: pty, project: project).id(pty)
    case .web(let project, let url, let title): WebScreen(project: project, url: url, title: title).id(url)
    case .meeting(let id, let project): MeetingScreen(id: id, project: project).id(id)
    case .connections: ConnectionsScreen()
    case .settings: SettingsScreen()
    case .usage: UsageScreen()
    case .licences: LicencesScreen()
    }
  }
}

/// Handy: drei Reiter, jeder mit eigenem Weg. Alle drei bleiben stehen, damit man dort weitermacht, wo man war. Die Leiste unten ist eine eigene aus Lack,
/// das Halten der Reiter macht das System: Nur dann sieht auch VoiceOver die verdeckten nicht.
struct PhoneRoot: View {
  @Environment(Nav.self) private var nav
  /// Solange getippt wird, gehört der Platz über der Tastatur dem Inhalt
  @State private var typing = false
  var body: some View {
    @Bindable var nav = nav
    TabView(selection: $nav.tab) {
      ForEach(Tab.allCases, id: \.self) { tab in
        NavigationStack(path: Binding { nav.paths[tab] ?? [] } set: { nav.paths[tab] = $0 }) {
          VStack(spacing: 0) {
            Group { switch tab { case .board: BoardScreen(); case .projects: ProjectsTab(); case .search: SearchTab(active: nav.tab == .search) } }.frame(maxHeight: .infinity)
            if !typing { Footer() }
          }
          .toolbarVisibility(.hidden, for: .navigationBar)
          .navigationDestination(for: Route.self) { RouteView(route: $0).toolbarVisibility(.hidden, for: .navigationBar).background(SwipeBack()) }
        }
        .toolbarVisibility(.hidden, for: .tabBar).tag(tab)
      }
    }
    .overlay(alignment: .bottom) { NoticeBar().padding(.bottom, typing ? 0 : 64) }
    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
  }
}

private struct Footer: View {
  @Environment(Nav.self) private var nav
  @Environment(Store.self) private var store
  var body: some View {
    HStack(spacing: 0) {
      ForEach(Tab.allCases, id: \.self) { tab in
        let on = nav.tab == tab, n = tab == .board ? store.needs.count : 0
        Button { if on { nav.paths[tab] = [] } else { nav.tab = tab } } label: {
          VStack(spacing: 3) {
            Icon(tab.glyph, 21).overlay(alignment: .topTrailing) { if n > 0 { Badge(n: n, yellow: true).scaleEffect(0.85).offset(x: 19, y: -7) } }
            Text(name(tab)).font(.caption.weight(on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
          }
          .foregroundStyle(on ? Color.lackInk : .lackInk2).frame(maxWidth: .infinity).padding(.top, 8).padding(.bottom, 5)
          // Vertieft im Lack und mit Luft ringsum: Ein Strich an der Kante sähe vor der hellen Liste aus wie eine Kerbe
          .background { if on { Color.clear.recessed(8) } }.padding(.horizontal, 4).padding(.top, 5).padding(.bottom, 2).contentShape(.rect)
        }
        .buttonStyle(PressStyle()).accessibilityLabel(name(tab)).accessibilityValue(n > 0 ? t("sidebar.needsTip", ["n": n]) : "").accessibilityAddTraits(on ? [.isSelected, .isTabBar] : []).enlarged(tab.glyph, name(tab))
      }
    }
    .bar().lackFoot()
  }
  private func name(_ x: Tab) -> String { t(x == .board ? "common.board" : x == .projects ? "common.projects" : "palette.search") }
}

/// Mit eigenem Kopf statt der Leiste des Systems geht sonst das Wischen vom Rand verloren
private struct SwipeBack: UIViewControllerRepresentable {
  func makeUIViewController(context: Context) -> Holder { Holder() }
  func updateUIViewController(_ c: Holder, context: Context) {}
  final class Holder: UIViewController, UIGestureRecognizerDelegate {
    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      navigationController?.interactivePopGestureRecognizer?.delegate = self
      navigationController?.interactivePopGestureRecognizer?.isEnabled = true
    }
    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { (navigationController?.viewControllers.count ?? 0) > 1 }
  }
}
