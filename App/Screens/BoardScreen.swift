import SwiftUI
import WerkbankKern

/// Die Tafel: oben die Marken an der Lochwand, darunter wer einen braucht, was arbeitet und alles andere nach Tagen
struct BoardScreen: View {
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.inPane) private var pane
  @Environment(\.dynamicTypeSize) private var type
  @State private var width: CGFloat = 0
  var body: some View {
    Group {
      // Neben einer zweiten Hälfte zählt die Höhe: Wer einen braucht, steht sonst erst unter der Mitte
      if pane { GeometryReader { g in VStack(spacing: 0) { if g.size.width < 450 { Pegs(wraps: false).bar() } else { Capped(most: g.size.height * 0.3) { ScrollView { Pegs(wraps: true) }.scrollBounceBehavior(.basedOnSize) }.bar() }; list } } }
      else {
        VStack(spacing: 0) {
          VStack(spacing: 0) {
            if store.demo { DemoStrip() }
            ViewThatFits(in: .horizontal) {
              HStack(spacing: 4) { HeadTitle(t("common.board")).fixedSize(); Spacer(minLength: 8); if !store.peers.isEmpty { ConnectButton().fixedSize() }; LinksButton() }
              VStack(alignment: .leading, spacing: 0) { HStack { HeadTitle(t("common.board")); Spacer(); LinksButton() }; if !store.peers.isEmpty { ConnectButton() } }
            }
            .padding(.leading, 16).padding(.trailing, 6).frame(minHeight: 52)
          }
          .bar().lackHead()
          Pegs(wraps: false).bar()
          list
        }
      }
    }
    .background(Color.tisch)
    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
  }

  private var list: some View {
    // Neben der Seitenleiste hängt das gelbe Schild schon. Dann stehen dieselben Sitzungen hier wie am Desktop unter ihrem Tag.
    let hung = pane && nav.sidebar && store.filter == nil
    let b = store.board, roomy = width > 720, needs = hung ? [] : b.needs, rest = hung ? (b.needs + b.rest).sorted { $0.lastActivity > $1.lastActivity } : b.rest
    return List {
      if let id = store.filter, let p = store.project(id) {
        HStack { Text(t("home.only", ["project": p.name])).foregroundStyle(Color.ink2); Spacer(); Button(t("home.showAll")) { store.filter = nil }.font(.body.weight(.semibold)).foregroundStyle(Color.gruen).frame(minHeight: 44).buttonStyle(.plain) }.plain()
      }
      if store.filter == nil, !store.accounts().isEmpty { LimitLine().plain() }
      // In großer Schrift füllt ein Hinweis den Schirm. Dann kommt zuerst, wer dich braucht.
      if !type.isAccessibilitySize { away }
      if !needs.isEmpty {
        YellowHead(count: needs.count).yellow(first: true, last: false)
        ForEach(needs, id: \.id) { s in row(s, yellow: true).yellow(first: false, last: s.id == needs.last?.id) }
      }
      if type.isAccessibilitySize { away }
      if !b.working.isEmpty {
        SectionTitle(t("home.working")).plain(top: 22, bottom: 4)
        ForEach(b.working, id: \.id) { row($0, roomy: roomy).plain() }
      }
      if !rest.isEmpty {
        SectionTitle(t(b.needs.isEmpty && b.working.isEmpty ? "home.all" : "home.rest")).plain(top: 22, bottom: 0)
        ForEach(groups(rest), id: \.0) { g, rows in
          Text(g.title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink2).accessibilityAddTraits(.isHeader).plain(top: 12, bottom: 2)
          ForEach(rows, id: \.id) { row($0, roomy: roomy).plain() }
        }
        if b.more > 0 { ProgressView().frame(maxWidth: .infinity).plain(top: 12, bottom: 12).onAppear { store.more() }.id(b.more) }
      }
      if b.needs.isEmpty, b.working.isEmpty, b.rest.isEmpty { empty.plain() }
    }
    .listStyle(.plain).scrollContentBackground(.hidden).environment(\.defaultMinListRowHeight, 1).contentMargins(.bottom, 24, for: .scrollContent)
  }
  /// Zwei Hinweise liest man, vier schieben nur die Tafel weg
  @ViewBuilder private var away: some View {
    let notes = AwayNote.texts(store.away)
    if notes.count > 2 { AwayNote(text: t("app.awayMany", ["n": store.away.count])).plain(top: 10) } else { ForEach(notes, id: \.self) { AwayNote(text: $0).plain(top: 10) } }
  }
  private func row(_ s: Session, yellow: Bool = false, roomy: Bool = false) -> some View {
    Button { nav.open(.session(s.id)) } label: { SessionRow(session: s, yellow: yellow, roomy: roomy).padding(.vertical, 9) }.buttonStyle(RowStyle()).pulls(.session(s)).sessionActions(s, store, nav)
  }
  private func groups(_ l: [Session]) -> [(Wording.Bucket, [Session])] {
    let now = Date.now
    return Dictionary(grouping: l) { Wording.bucket($0.lastActivity, now: now) }.sorted { $0.key.rawValue < $1.key.rawValue }.map { ($0.key, $0.value) }
  }
  @ViewBuilder private var empty: some View {
    if store.peers.allSatisfy({ $0.status == .removed }) { Blank(title: t("app.noPeers"), text: t("app.noPeersText")) { Button { nav.sheet = .pair } label: { IconLabel(t("app.connect"), .scan) }.buttonStyle(.plate(.main)) } }
    else if store.peers.contains(where: { $0.status == .connected }) { Blank(t("app.nothingHere"), t("app.nothingHereText")) }
  }
}

/// Seit wann ein PC weg ist: Der Stand darunter ist der von damals
struct AwayNote: View {
  let text: String
  @Environment(Nav.self) private var nav
  var body: some View {
    Button { nav.open(.connections) } label: {
      HStack(spacing: 10) {
        LinkMark(state: .off, size: 19)
        Text(text).font(.subheadline).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        Icon(.chevron, 14).foregroundStyle(Color.ink2)
      }
      .foregroundStyle(Color.ink).padding(.horizontal, 12).padding(.vertical, 10).background(Color.tisch3, in: .rect(cornerRadius: 7)).contentShape(.rect)
    }
    .buttonStyle(RowStyle())
  }
  /// Hängen zwei PCs am selben Proxy, steht sein Fehler nur einmal da
  static func texts(_ peers: [Peer]) -> [String] { peers.reduce(into: []) { l, p in let s = text(p); if !l.contains(s) { l.append(s) } } }
  static func text(_ peer: Peer) -> String {
    reason(peer) ?? (peer.lastSeen > 0 ? t("app.awaySince", ["name": peer.name, "when": Wording.clock(peer.lastSeen)]) : t("remote.farAwayTitle", ["name": peer.name]))
  }
  /// Warum er nicht von selbst wiederkommt; `nil`, wenn er bloß gerade weg ist
  static func reason(_ peer: Peer) -> String? {
    if peer.status == .removed { return t("remote.statusRemoved", ["name": peer.name]) }
    if peer.saidRemoved { return "\(peer.name): \(t("remote.saidRemoved"))" }
    // Der mitgelieferte Zugangscode gilt nicht mehr: Da hilft auch eine neue Fassung der App, und das sagt nur der Satz des Kerns
    if peer.proxyLocked { return peer.proxyError.flatMap { $0.key == "remote.relayCodeExpired" ? sentence($0) : nil } ?? t("app.awayCode", ["name": peer.name]) }
    if peer.status == .versions { return t("app.awayVersions", ["name": peer.name]) }
    // Ein falsches Zertifikat oder eine abgelehnte Anmeldung vergeht nicht mit besserem Empfang
    if let e = peer.proxyError, !["remote.relayUnreachable", "remote.relayBusy"].contains(e.key) { return sentence(e) }
    return nil
  }
}

private struct YellowHead: View {
  let count: Int
  var body: some View { HStack(spacing: 8) { Text(t("common.needsYou")); Text(count.formatted()).monospacedDigit(); Spacer() }.font(.engraved(19, .title3)).foregroundStyle(Color.schildInk).padding(.top, 12).padding(.bottom, 2).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader) }
}

/// Zeile, die beim Drücken einen Hauch dunkler wird
struct RowStyle: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label.opacity(c.isPressed ? 0.6 : 1) } }

extension View {
  func plain(top: CGFloat = 0, bottom: CGFloat = 0) -> some View {
    listRowInsets(EdgeInsets(top: top, leading: 16, bottom: bottom, trailing: 16)).listRowSeparator(.hidden).listRowBackground(Color.tisch)
  }
  /// Zeile auf dem gelben Schild; erste und letzte bekommen die runden Ecken
  fileprivate func yellow(first: Bool, last: Bool) -> some View {
    padding(.bottom, last ? 8 : 0).listRowInsets(EdgeInsets(top: first ? 12 : 0, leading: 26, bottom: 0, trailing: 26)).listRowSeparator(.hidden)
      .listRowBackground(YellowPlate(corners: .init(topLeading: first ? 9 : 0, bottomLeading: last ? 9 : 0, bottomTrailing: last ? 9 : 0, topTrailing: first ? 9 : 0)).padding(.horizontal, 12).padding(.top, first ? 12 : 0).background(Color.tisch))
  }
}

/// „PC verbinden“ steht immer ausgeschrieben da: Neben dem Code am PC steht genau dieses Wort, und wer nur diesen Satz kennt, soll nicht suchen müssen
struct ConnectButton: View {
  @Environment(Nav.self) private var nav
  var body: some View {
    Button { nav.sheet = .pair } label: { HStack(spacing: 7) { Icon(.scan, 17); Text(t("app.connect")) }.font(.subheadline.weight(.semibold)).padding(.trailing, 6).frame(minHeight: 44).contentShape(.rect) }
      .buttonStyle(PressStyle()).hoverEffect(.highlight)
  }
}

/// Verbindungszeichen: ganz, unterbrochen oder beim Wählen
struct LinksButton: View {
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  var body: some View {
    let all = store.peers, on = all.count { $0.status == .connected }, state = Self.state(all.map(\.status))
    Button { nav.open(.connections) } label: { LinkMark(state: state, size: 24).frame(width: 48, height: 44).contentShape(.rect) }
      .buttonStyle(PressStyle()).hoverEffect(.highlight).accessibilityLabel(t("remote.title"))
      .accessibilityValue(all.isEmpty ? t("app.noPeers") : t("remote.headCount", ["n": "\(all.count)", "on": "\(on)"]))
  }
  /// Wie am Desktop: Die Leitung ist ganz, sobald ein PC verbunden ist. Wer fehlt, steht als Hinweis auf der Tafel.
  static func state(_ all: [PeerStatus]) -> LinkMark.State { all.contains(.connected) ? .on : all.contains(.connecting) ? .dial : .off }
}

/// So hoch wie der Inhalt, aber nie höher als erlaubt. Den Rest rollt, was darin liegt.
private struct Capped: Layout {
  let most: CGFloat
  func sizeThatFits(proposal p: ProposedViewSize, subviews s: Subviews, cache: inout ()) -> CGSize {
    let own = s.first?.sizeThatFits(.init(width: p.width, height: nil)) ?? .zero
    return CGSize(width: p.width ?? own.width, height: min(own.height, most))
  }
  func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews s: Subviews, cache: inout ()) { s.first?.place(at: b.origin, proposal: .init(b.size)) }
}

/// Die Marken an der Lochwand. Tippen filtert die Tafel, noch einmal tippen löst; länger drücken zeigt, was sich mit dem Projekt tun lässt.
struct Pegs: View {
  let wraps: Bool
  @Environment(Store.self) private var store
  @Environment(\.dynamicTypeSize) private var type
  /// Woran man die Lochwand sieht: Beim Verbinden hängen sich die Marken nacheinander an ihre Haken
  private var projects: [Project] {
    let run = store.running
    return Array(store.visible.enumerated().sorted { a, b in
      let x = rank(run[a.element.id]), y = rank(run[b.element.id])
      return x != y ? x < y : a.offset < b.offset
    }.map(\.element).prefix(wraps ? 16 : 24))
  }
  private func rank(_ t: Store.Tally?) -> Int { guard let t else { return 2 }; return t.needs > 0 ? 0 : t.live > 0 ? 1 : 2 }
  var body: some View {
    let list = projects
    Group {
      if wraps {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: type.isAccessibilitySize ? 150 : 112), spacing: 0)], spacing: 14) { ForEach(list, id: \.id) { Peg(project: $0, tally: store.running[$0.id]) } }.padding(.horizontal, 12).padding(.vertical, 18)
      } else {
        ScrollView(.horizontal) { LazyHStack(alignment: .top, spacing: 6) { ForEach(list, id: \.id) { Peg(project: $0, tally: store.running[$0.id]).transition(.offset(y: -30).combined(with: .opacity)) } }.padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 12).fixedSize(horizontal: false, vertical: true) }
          .scrollIndicators(.hidden).sideways()
      }
    }
    .frame(minHeight: 40).background { Pegboard() }.clipped()
    .accessibilityElement(children: .contain).accessibilityLabel(t("common.projects"))
  }
}
private struct Peg: View {
  let project: Project, tally: Store.Tally?
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    let on = store.filter == project.id, needs = (tally?.needs ?? 0) > 0, dim = store.filter != nil && !on
    Button { store.filter = on ? nil : project.id } label: {
      VStack(spacing: 6) {
        // Zurück tritt die Marke, nicht der Name: Der bleibt lesbar
        ProjectMark(project: project, size: 46, hung: true).opacity(dim ? 0.5 : tally == nil && !project.offline ? 0.82 : 1)
        Text(project.name).font(.engravedNarrow(14)).foregroundStyle(needs ? Color.schildInk : on ? .ink : dim || project.offline ? .lackInk2 : .lackInk).lines(1)
          .padding(.horizontal, 6).padding(.vertical, 2).background(needs ? Color.schild : on ? .tisch : .lackTief, in: .rect(cornerRadius: 4))
      }
      .frame(maxWidth: type.isAccessibilitySize ? 190 : 128).frame(minWidth: 74).contentShape(.rect)
    }
    .buttonStyle(RowStyle()).pulls(.project(project))
    .contextMenu { ProjectMenu(project: project) }
    .accessibilityLabel(tally.map { t("home.pegRunning", ["project": project.name, "n": $0.live]) } ?? t("home.pegIdle", ["project": project.name]))
    .accessibilityHint(t("app.pegHint")).accessibilityAddTraits(on ? .isSelected : [])
  }
}

/// Was sich mit einem Projekt tun lässt
struct ProjectMenu: View {
  let project: Project
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  var body: some View {
    let p = project, r = store.rights(p.id), work = r.work
    Button { nav.open(.project(p.id, .agents)) } label: { MenuItem(t("menus.openProject"), .folder) }
    if work { Button { nav.sheet = .newAgent(project: p.id, cwd: nil) } label: { MenuItem(t("menus.newAgent"), .agents) }; Button { SessionActions.shell(p.id, p.root, store, nav) } label: { MenuItem(t("ios.openShell"), .terminal) } }
    if r.plan { Button { nav.sheet = .plan(project: p.id, nil) } label: { MenuItem(t("plan.addMenu"), .plans) } }
    Divider()
    Toggle(isOn: Binding { p.pinned } set: { on in store.run { try await $0.updateProject(project: p.id, change: ProjectChange(pinned: on)) } }) { MenuItem(t("menus.pin"), .star) }
    Button { nav.sheet = .editProject(p.id) } label: { MenuItem(t(work ? "menus.editProject" : "menus.editNameColour"), .pen) }
    Button { store.run { try await $0.updateProject(project: p.id, change: ProjectChange(hidden: true)) }; store.tell(t("menus.projectHidden", ["name": p.name])) } label: { MenuItem(t("menus.hideProject"), .eye) }
  }
}
