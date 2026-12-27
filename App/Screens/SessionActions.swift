import SwiftUI
import WerkbankKern

/// Alles, was man mit einer Sitzung tun kann. Dieselben Einträge im Kontextmenü, beim Wischen und hinter den drei Punkten.
@MainActor struct SessionActions {
  let session: Session, store: Store, nav: Nav
  var rights: Rights { store.rights(session.id) }

  func park() {
    let s = session, store = store, apps = store.client.appsOf(session: s.id)
    Task {
      guard await store.act({ _ = try await $0.park(sessions: [s.id]) }) else { return }
      let names = apps.map { t("common.appPort", ["app": $0.title.nonEmpty ?? $0.process, "port": String($0.port)]) }.joined(separator: ", ")
      store.tell(names.isEmpty ? t("common.parked", ["n": 1]) : t("common.parkedWithApps", ["n": 1, "apps": names]))
    }
  }
  func wake() { let s = session, size = Console.lastSize; store.run { _ = try await $0.openSession(session: s.id, prompt: nil, cols: size.cols, rows: size.rows) }; nav.open(.session(s.id)) }
  func seen() { let id = session.id; store.run { try await $0.seen(session: id) } }
  func hide() { let id = session.id, store = store; Task { if await store.act({ try await $0.hideSession(session: id) }) { store.tell(t("menus.sessionHidden"), undo: id) } } }
  func keep(_ on: Bool) { let id = session.id; store.run { try await $0.setKeep(session: id, keep: on) } }
  /// Nach dem Limit von selbst weitermachen. Liefert, ob der PC es angenommen hat
  @discardableResult func goOn(_ on: Bool) async -> Bool { let id = session.id; return await store.act { try await $0.setGoOn(session: id, on: on) } }
  func shell() { Self.shell(session.projectId, session.cwd, store, nav) }
  static func shell(_ project: String, _ cwd: String, _ store: Store, _ nav: Nav) {
    let size = Console.lastSize
    Task { await store.act { let pty = try await $0.openShell(project: project, cwd: cwd, command: nil, cols: size.cols, rows: size.rows); await nav.open(.shell(pty: pty, project: project)) } }
  }

  /// Beendet sie im fremden Terminal und öffnet sie in Werkbank. Vorher fragen: Halb Getipptes geht dort verloren.
  func bringHere(prompt: String? = nil, then: @escaping @MainActor () -> Void = {}) {
    let s = session, store = store, nav = nav, size = Console.lastSize
    let apps = store.client.appsOf(session: s.id).map { t("common.appPort", ["app": $0.title.nonEmpty ?? $0.process, "port": String($0.port)]) }.joined(separator: ", ")
    nav.question = Question(title: t("dialogs.takeOver"), text: [t("dialogs.takeOverText", ["title": s.title]), t("dialogs.takeOverWarn"), apps.isEmpty ? nil : t("dialogs.takeOverApps", ["apps": apps])].compactMap { $0 }.joined(separator: "\n\n"), go: t("dialogs.takeOverGo"), keep: t("common.cancel"), danger: false) {
      Task { if await store.act({ _ = try await $0.bringHere(session: s.id, prompt: prompt, cols: size.cols, rows: size.rows) }) { then() } }
    }
  }

  @ViewBuilder func menu(inSession: Bool = false) -> some View {
    let r = rights, s = session
    if nav.wide, !inSession { Button { nav.open(.session(s.id), beside: true) } label: { MenuItem(t("menus.openBeside"), .split) } }
    if r.work {
      if let live = s.live {
        if live.here { Button { park() } label: { MenuItem(t("menus.park"), .park) } }
        else { Button { bringHere() } label: { MenuItem(t("menus.bringHere"), .bring) }.disabled(live.status == .busy) }
      } else { Button { wake() } label: { MenuItem(t("menus.wake"), .play) } }
      if s.attention != nil { Button { seen() } label: { MenuItem(t("menus.markSeen"), .eye) } }
      // Der Hinweis im Terminal weicht der Frage, wenn beides nicht Platz hat. Hier geht es immer.
      if inSession, let c = store.pty(s).flatMap({ store.consoles[$0] }), c.attached, !c.away, !c.model.sizedBy.isEmpty { Button { c.takeSize() } label: { MenuItem(t("ios.takeSize"), .bring) } }
      Divider()
      Button { nav.sheet = .newAgent(project: s.projectId, cwd: s.cwd) } label: { MenuItem(t("menus.agentSameFolder"), .agents) }
      Button { shell() } label: { MenuItem(t("ios.shellSameFolder"), .terminal) }
      Button { nav.sheet = .move(s.id) } label: { MenuItem(t("menus.move"), .folder) }
      if s.live?.here == true { Toggle(isOn: Binding { s.keep } set: { keep($0) }) { MenuItem(t("menus.keepAwake"), .keep) } }
      if r.plan, let l = s.limit { Toggle(isOn: Binding { l.again != nil } set: { on in Task { await goOn(on) } }) { MenuItem(t("plan.goOnMenu"), .plans) } }
    }
    if !inSession || nav.wide { Button { nav.open(.project(s.projectId, .agents)) } label: { MenuItem(t("menus.openProject"), .folder) } }
    if r.work { Divider(); Button { hide() } label: { MenuItem(t("menus.removeFromList"), .close) } }
  }
}

extension View {
  /// Eine verlassene Eingabezeile läuft am PC weiter. Beenden lässt sie sich darum auch, ohne sie zu öffnen.
  func shellActions(_ s: TermInfo, _ store: Store, _ nav: Nav) -> some View {
    let end = store.rights(s.projectId).work ? Button(role: .destructive) { store.close(shell: s.id, project: s.projectId, nav) } label: { MenuItem(t("app.shellClose"), .close) } : nil
    return contextMenu { end }.swipeActions(edge: .trailing, allowsFullSwipe: false) { end }
  }
  /// Wischen und langes Drücken auf einer Sitzung
  func sessionActions(_ s: Session, _ store: Store, _ nav: Nav) -> some View {
    let a = SessionActions(session: s, store: store, nav: nav)
    return contextMenu { a.menu() }
      .swipeActions(edge: .trailing, allowsFullSwipe: true) {
        if a.rights.work {
          if s.attention != nil { Button { a.seen() } label: { MenuItem(t("app.seen"), .eye) }.tint(.gruen) }
          if s.live?.here == true { Button { a.park() } label: { MenuItem(t("menus.park"), .park) }.tint(.lackTief) }
        }
      }
      .swipeActions(edge: .leading) { Button { nav.sheet = .newAgent(project: s.projectId, cwd: s.cwd) } label: { MenuItem(t("project.newAgent"), .agents) }.tint(.lackTief) }
  }
}
