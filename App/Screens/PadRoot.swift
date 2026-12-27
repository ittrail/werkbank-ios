import SwiftUI
import WerkbankKern

/// Die Aufteilung des Desktops: links die Leiste aus Lack, rechts ein oder zwei Bereiche mit Tabs, die Trennlinie verschiebbar
struct PadRoot: View {
  @Environment(AppModel.self) private var app
  @Environment(Nav.self) private var nav
  @Environment(Store.self) private var store
  @Environment(\.accessibilityReduceMotion) private var still
  @Environment(\.dynamicTypeSize) private var type
  @Environment(\.low) private var low
  @FocusState private var jump: Bool
  @State private var query = ""
  @State private var keys = SearchKeys()
  var body: some View {
    VStack(spacing: 0) { if store.demo, !low { DemoStrip() }; desk }
      .background { Lacquer().ignoresSafeArea() }.foregroundStyle(Color.lackInk)
      .overlay(alignment: .bottom) { NoticeBar() }
      .background(FirstKeys(keys: [("\t", .control, { app.lock.key { nav.step(1) } }), ("\t", [.control, .shift], { app.lock.key { nav.step(-1) } })]))
  }
  private var desk: some View {
    GeometryReader { g in
      // Im Hochformat eines kleinen Tablets und am quer gehaltenen Handy geht der Platz an die Arbeit
      let side: CGFloat = min(type.isAccessibilitySize ? 420 : 310, g.size.width * 0.42), shown = nav.sidebar
      HStack(spacing: 0) {
        if shown { sidebar.frame(width: side).transition(.move(edge: .leading)) }
        panes(g.size.width - (shown ? side : 8)).padding(.leading, shown ? 0 : 8).padding(.trailing, 8).padding(.bottom, low ? 0 : 8)
      }
      // Unter dem Sprungfeld ist die Seite nur noch Hintergrund, auch für VoiceOver
      .accessibilityHidden(nav.jumping)
      .overlay(alignment: .top) { if nav.jumping { jumpSheet(g.size) } }
      .onChange(of: g.size.height < 480, initial: true) { _, flat in if flat { nav.sidebar = false } }
      // Zwei schmale Streifen neben der Leiste liest niemand gern
      .onChange(of: nav.panes.count, initial: true) { _, n in if n > 1, g.size.width - side < 720 { nav.sidebar = false } }
    }
  }

  private var sidebar: some View {
    VStack(spacing: 0) {
      HStack(spacing: 2) {
        IconButton(.sidebar, t("app.sidebarHide")) { withAnimation(still ? nil : .snappy(duration: 0.2)) { nav.sidebar = false } }
        Text("Werkbank").font(.engraved(20, .title3)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
        LinksButton()
      }
      .bar().padding(.horizontal, 6).padding(.top, 4)
      Button { nav.jumping = true } label: {
        HStack(spacing: 10) { Icon(.search, 17); Text(t("sidebar.jumpTo")).lineLimit(1); Spacer(); Text("⌘K").font(.footnote.weight(.medium)).padding(.horizontal, 6).padding(.vertical, 2).overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(Color.lackInk2.opacity(0.7)) } }
          .foregroundStyle(Color.lackInk2).padding(.horizontal, 12).frame(minHeight: 42).recessed().contentShape(.rect)
      }
      .buttonStyle(RowStyle()).hoverEffect(.highlight).bar().padding(.horizontal, 10).padding(.vertical, 8).accessibilityLabel(t("palette.search"))
      ScrollView {
        VStack(spacing: 12) {
          if !store.needs.isEmpty { needs }
          ProjectList(tree: true)
        }
        .padding(.bottom, 24)
      }
      HStack(spacing: 0) { ConnectButton(); Spacer(minLength: 0); IconButton(.gear, t("common.settings")) { nav.open(.settings) } }
        .bar().padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 2).overlay(alignment: .top) { Color.lackTief.frame(height: 1) }
    }
    .environment(\.onLacquer, true)
  }
  private var needs: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) { Text(t("common.needsYou")); Text(store.needs.count.formatted()).monospacedDigit(); Spacer() }.font(.engraved(17, .headline)).padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 2).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
      ForEach(store.needs.prefix(5), id: \.id) { s in
        Button { nav.open(.session(s.id)) } label: { SessionRow(session: s, yellow: true).padding(.horizontal, 12).padding(.vertical, 8) }.buttonStyle(RowStyle()).hoverEffect(.highlight).pulls(.session(s))
          .contextMenu { SessionActions(session: s, store: store, nav: nav).menu() }
      }
      if store.needs.count > 5 { Button(t("sidebar.moreOnBoard", ["n": store.needs.count - 5])) { nav.open(.board) }.font(.subheadline.weight(.semibold)).padding(.horizontal, 12).frame(minHeight: 40).buttonStyle(RowStyle()) }
    }
    .foregroundStyle(Color.schildInk).padding(.bottom, 6).background { YellowPlate() }.padding(.horizontal, 10)
  }

  private func panes(_ width: CGFloat) -> some View {
    let two = nav.panes.count > 1, w = width - 8, left = two ? max(280, min(w - 280, w * nav.split)) : w
    return HStack(spacing: 0) {
      ForEach(Array(nav.panes.enumerated()), id: \.element.id) { i, p in
        PaneView(index: i, pane: p, lead: i == 0 && !nav.sidebar).frame(width: two ? (i == 0 ? left - 5 : w - left - 5) : nil)
        if i == 0, two { Divider2(width: w) }
      }
    }
  }

  /// Sprungfeld: ⌘K, tippen, Eingabetaste
  private func jumpSheet(_ s: CGSize) -> some View {
    ZStack(alignment: .top) {
      // Esc oder ⌘. schließt. Als Kürzel, denn einen bloßen Tastendruck behält das Textfeld für sich
      Button { nav.jumping = false } label: { Color.black.opacity(0.35).ignoresSafeArea().contentShape(.rect) }.buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel(t("common.close"))
      VStack(spacing: 0) {
        JumpField(text: $query, focused: $jump, keys: keys).padding(10).background { Lacquer() }
        SearchModelView(query: $query, keys: keys) { nav.jumping = false }
      }
      .background(Color.tisch).clipShape(.rect(cornerRadius: 10)).frame(maxWidth: 620, maxHeight: min(560, s.height - (low ? 8 : 40))).padding(.top, low ? 4 : 20).padding(.horizontal, 20)
    }
    .onAppear { query = nav.seek ?? ""; nav.seek = nil; jump = true }
  }
}

private struct Divider2: View {
  let width: CGFloat
  @Environment(Nav.self) private var nav
  @State private var from: CGFloat?
  var body: some View {
    Capsule().fill(Color.lackLinie).frame(width: 4, height: 44).frame(width: 10).frame(maxHeight: .infinity).contentShape(.rect.inset(by: -8)).hoverEffect(.highlight)
      .gesture(DragGesture(coordinateSpace: .global).onChanged { g in if from == nil { from = nav.split }; nav.split = min(0.75, max(0.25, from! + g.translation.width / width)) }.onEnded { _ in from = nil })
      .accessibilityElement().accessibilityLabel(t("app.divider")).accessibilityValue("\(Int(nav.split * 100)) %").accessibilityAdjustableAction { nav.split = min(0.75, max(0.25, nav.split + ($0 == .increment ? 0.05 : -0.05))) }
  }
}

private struct PaneView: View {
  let index: Int, pane: Nav.Pane, lead: Bool
  @Environment(Nav.self) private var nav
  @Environment(Store.self) private var store
  @Environment(\.low) private var low
  @State private var aim: Aim?
  @State private var room: CGFloat = 0
  private struct Shown: Equatable { let route: Route?, tabs: Int, room: CGFloat }
  var body: some View {
    VStack(spacing: 0) {
      if low, let r = pane.route { LowBar(r, store, typing: nav.typing == index) }
      else { HStack(alignment: .bottom, spacing: 0) {
        if lead { IconButton(.sidebar, t("app.sidebarShow")) { withAnimation(.snappy(duration: 0.2)) { nav.sidebar = true } } }
        ScrollViewReader { proxy in
          ScrollView(.horizontal) { HStack(alignment: .bottom, spacing: 2) { ForEach(Array(pane.tabs.enumerated()), id: \.element) { k, r in TabHead(route: r, room: room, on: k == pane.active, focused: nav.focus == index, pick: { nav.focus = index; nav.panes[index].active = k }, close: { nav.close(index, k) }, others: pane.tabs.count > 1 ? { nav.closeOthers(index, k) } : nil).id(r) } } }
            .scrollIndicators(.hidden).sideways().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
            // Der offene Tab steht immer ganz da, samt seinem Kreuz: auch wenn die Hälfte erst danach schmaler wird oder sein Name länger
            .task(id: Shown(route: pane.route, tabs: pane.tabs.count, room: room)) { try? await Task.sleep(for: .milliseconds(60)); if let r = pane.route, !Task.isCancelled { withAnimation(.snappy(duration: 0.2)) { proxy.scrollTo(r) } } }
        }
        Spacer(minLength: 0)
        IconButton(.split, t("common.splitRight"), size: 18) { nav.focus = index; nav.openBeside() }
      }
      .frame(height: Landing.bar).dynamicTypeSize(...DynamicTypeSize.xxxLarge) }
      ZStack {
        // Nur der gewählte Tab ist da; was man dort getippt hat, liegt im Stand und nicht in der Ansicht
        if let r = pane.route { RouteView(route: r).id(r) }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.tisch).foregroundStyle(Color.ink)
      .clipShape(UnevenRoundedRectangle(topLeadingRadius: pane.active == 0 && !lead ? 0 : 6, bottomLeadingRadius: 6, bottomTrailingRadius: 6, topTrailingRadius: 6))
      .overlay { if let aim { AimSign(aim: aim) } }
    }
    .environment(\.inPane, true).environment(\.onLacquer, false)
    .overlay { Landing(index: index, nav: nav, store: store, aim: $aim) }
    .background(Touched(index: index, keys: nav.typing == index, nav: nav))
  }
}

/// Merkt, in welcher Hälfte gerade ein Finger oder der Zeiger ist, und lässt die Berührung in Ruhe. Eine `TapGesture` an dieser Stelle nimmt sie den Tasten von UIKit weg:
/// Im Terminal kamen dann weder die Antwort noch „Hier übernehmen“ an. Zugehört wird an der Wurzel; Blätter und Menüs liegen daneben und zählen nicht.
/// Gibt die Hälfte die Tastatur ab, legt auch ihr Feld sie weg: Was man danach tippt, darf nicht in einem Terminal landen, von dem man sich abgewandt hat.
private struct Touched: UIViewRepresentable {
  let index: Int, keys: Bool, nav: Nav
  final class Watch: UIGestureRecognizer {
    weak var spot: UIView?
    var down: () -> Void = {}, up: () -> Void = {}
    private var mine = false
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
      Landing.own = true; if mine { return }
      guard let spot, let t = touches.first, spot.bounds.contains(t.location(in: spot)) else { state = .failed; return }
      mine = true; down()
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
    // Erst danach, denn mit demselben Tippen nimmt oft ein Feld in dieser Hälfte die Tastatur
    override func reset() { if mine { mine = false; DispatchQueue.main.async { [up] in up() } } }
    override func canPrevent(_: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by _: UIGestureRecognizer) -> Bool { false }
  }
  final class Spot: UIView {
    let watch = Watch()
    var keys = false { didSet { if oldValue, !keys, let v = UIResponder.first as? UIView, v.window === window, bounds.contains(v.convert(CGPoint(x: v.bounds.midX, y: v.bounds.midY), to: self)) { v.resignFirstResponder() } } }
    override func didMoveToWindow() {
      super.didMoveToWindow()
      watch.spot = self; watch.cancelsTouchesInView = false; watch.delaysTouchesEnded = false
      watch.view?.removeGestureRecognizer(watch); window?.rootViewController?.view.addGestureRecognizer(watch)
    }
  }
  func makeUIView(context _: Context) -> Spot { let v = Spot(); v.isUserInteractionEnabled = false; return v }
  func updateUIView(_ v: Spot, context _: Context) { v.watch.down = { if !nav.jumping { nav.touch(index) } }; v.watch.up = { nav.release() }; v.keys = keys }
}
/// Kürzel mit Strg behält jedes Feld, in das man schreibt, für sich, auch das Terminal. SwiftUI kann ihnen keinen Vorrang geben, darum stehen sie hier an der Wurzel noch einmal.
private struct FirstKeys: UIViewRepresentable {
  let keys: [(input: String, flags: UIKeyModifierFlags, go: () -> Void)]
  final class Spot: UIView {
    var go: [() -> Void] = []
    private let all: [UIKeyCommand]
    private weak var root: UIViewController?
    init(_ k: FirstKeys) {
      all = k.keys.enumerated().map { i, k in let c = UIKeyCommand(title: "", action: #selector(UIViewController.firstKey), input: k.input, modifierFlags: k.flags, propertyList: i); c.wantsPriorityOverSystemBehavior = true; return c }
      super.init(frame: .zero); isUserInteractionEnabled = false
    }
    required init?(coder _: NSCoder) { nil }
    override func didMoveToWindow() {
      super.didMoveToWindow(); all.forEach { root?.removeKeyCommand($0) }
      root = window?.rootViewController; all.forEach { root?.addKeyCommand($0) }; if window != nil { UIViewController.keySpot = self }
    }
  }
  func makeUIView(context _: Context) -> Spot { Spot(self) }
  func updateUIView(_ v: Spot, context _: Context) { v.go = keys.map(\.go) }
}
extension UIViewController {
  fileprivate static weak var keySpot: FirstKeys.Spot?
  @objc fileprivate func firstKey(_ c: UIKeyCommand) { if let i = c.propertyList as? Int { UIViewController.keySpot?.go[i]() } }
}
extension UIResponder {
  private static weak var found: UIResponder?
  /// Wer gerade die Tastatur hat. UIKit fragt für eine Aktion ohne Ziel zuerst ihn.
  static var first: UIResponder? { found = nil; UIApplication.shared.sendAction(#selector(tellFirst), to: nil, from: nil, for: nil); return found }
  @objc private func tellFirst() { UIResponder.found = self }
}

private struct TabHead: View {
  let route: Route, room: CGFloat, on: Bool, focused: Bool
  let pick: () -> Void, close: () -> Void, others: (() -> Void)?
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  var body: some View {
    let x = title(of: route, store)
    HStack(spacing: 0) {
      Button(action: pick) {
        HStack(spacing: 8) {
          if let p = x.project { ProjectMark(project: store.project(p), size: 19) }
          if let g = x.glyph { Icon(g, 16) }
          if let l = x.look { AgentSign(look: l, size: 14, onLack: !on) }
          Text(x.text).font(.subheadline.weight(on ? .semibold : .regular)).lineLimit(1)
        }
        .frame(maxWidth: min(210, max(60, room - 60))).padding(.leading, 13).padding(.trailing, on ? 0 : 13).frame(height: 40).padding(.top, 4).contentShape(.rect)
      }
      .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
      if on { Button(action: close) { Icon(.close, 13).frame(width: 44, height: 40).padding(.top, 4).contentShape(.rect) }.buttonStyle(.plain).hoverEffect(.highlight).accessibilityLabel(t("common.closeTab")) }
    }
    // Steht zweierlei nebeneinander, ist die Seite blasser, in der gerade nichts aufgeht und ⌘W nichts schließt
    .foregroundStyle(on ? focused ? Color.ink : .ink2 : .lackInk2).background { if on { UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8).fill(Color.tisch).padding(.top, 4) } }
    .contextMenu {
      Button { nav.openBeside(route) } label: { MenuItem(t("menus.openBeside"), .split) }
      Button(action: close) { MenuItem(t("common.closeTab"), .close) }
      if let others { Button(action: others) { MenuItem(t("common.closeOtherTabs"), .close) } }
    }
  }
}
/// Wie eine Seite an ihrem Tab heißt
@MainActor func title(of route: Route, _ store: Store) -> (text: String, project: String?, glyph: Glyph?, look: AgentSign.Look?) {
  switch route {
  case .board: (t("common.board"), nil, .board, nil)
  case .session(let id): store.session(id).map { ($0.title, $0.projectId, nil, $0.look) } ?? (t("common.session"), nil, .agents, nil)
  case .project(let id, _): (store.project(id)?.name ?? t("common.project"), id, nil, nil)
  case .asset(let id): (store.client.asset(id: id)?.name ?? t("common.assets"), nil, store.client.asset(id: id).map { Wording.kind($0.kind) } ?? .assets, nil)
  case .shell(_, let p): (t("app.shell"), p, .terminal, nil)
  case .web(let p, _, let title): (title, p, .apps, nil)
  case .meeting(let id, let p): (store.client.meetings(project: p).first { $0.id == id }?.name ?? t("common.meeting"), nil, .meetings, nil)
  case .connections: (t("remote.title"), nil, .links, nil)
  case .settings: (t("common.settings"), nil, .gear, nil)
  case .usage: (t("usage.title"), nil, .chart, nil)
  case .licences: (t("app.licences"), nil, .doc, nil)
  }
}

/// Tasten wie am Desktop, mit ⌘ statt Strg. Sie stehen auch in der Menüleiste von iPadOS.
struct WerkbankCommands: Commands {
  let app: AppModel
  /// Solange die App gesperrt ist, wirkt keine davon
  private func key(_ name: String, _ go: @escaping () -> Void) -> some View { Button(name) { app.lock.key(go) }.disabled(app.lock.locked) }
  var body: some Commands {
    let nav = app.nav
    CommandGroup(replacing: .newItem) {
      key(t("project.newAgent")) { nav.sheet = .newAgent(project: Self.project(app), cwd: nil) }.keyboardShortcut("n", modifiers: [.command, .shift])
    }
    CommandMenu(t("app.menuGo")) {
      key(t("palette.search")) { if nav.wide { nav.jumping = true } else { nav.tab = .search } }.keyboardShortcut("k", modifiers: .command)
      // Am PC ist es Strg+Umschalt+Leertaste. Die gehört hier in jedem Textfeld dem System, das damit die Tastatursprache wechselt.
      key(t("app.nextWaiting")) { if let s = app.store { nav.next(s) } }.keyboardShortcut("j", modifiers: [.command, .shift])
      key(t("common.toBoard")) { nav.open(.board) }.keyboardShortcut("h", modifiers: [.command, .shift])
      key(t("remote.title")) { nav.open(.connections) }
      Divider()
      key(t("app.nextTab")) { nav.step(1) }.keyboardShortcut(.tab, modifiers: .control)
      key(t("app.previousTab")) { nav.step(-1) }.keyboardShortcut(.tab, modifiers: [.control, .shift])
      ForEach(1..<10) { n in key(t("app.tabNumber", ["n": n])) { nav.pick(n) }.keyboardShortcut(KeyEquivalent(Character("\(n)")), modifiers: .command) }
    }
    CommandMenu(t("app.menuView")) {
      key(t(nav.sidebar ? "app.sidebarHide" : "app.sidebarShow")) { nav.sidebar.toggle() }.keyboardShortcut("b", modifiers: [.command, .shift])
      key(t("common.splitRight")) { nav.openBeside() }.keyboardShortcut("e", modifiers: [.command, .shift])
      key(t("common.closeTab")) { nav.closeActive() }.keyboardShortcut("w", modifiers: [.command, .shift])
      key(t("app.reopenTab")) { if !nav.reopen() { app.store?.tell(t("common.nothingToReopen")) } }.keyboardShortcut("t", modifiers: [.command, .shift])
    }
    CommandGroup(replacing: .help) { key(t("dialogs.keys")) { nav.sheet = .keys }.keyboardShortcut("/", modifiers: .command) }
    CommandGroup(replacing: .appSettings) { key(t("common.settings")) { nav.open(.settings) }.keyboardShortcut(",", modifiers: .command) }
  }
  @MainActor static func project(_ app: AppModel) -> String? {
    switch app.nav.current { case .project(let p, _), .shell(_, let p), .web(let p, _, _), .meeting(_, let p): p; case .session(let s): app.store?.session(s)?.projectId; default: nil }
  }
}
