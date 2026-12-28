import SwiftUI
import WerkbankKern

/// Der Verlauf. Zieht bei Neuem nach, solange man am Ende ist, und bleibt stehen, wenn man weiter oben liest.
/// Mit `spot` ist es der Abschnitt, der mit einer Fundstelle endet: Er geht bei ihr auf und zieht nie nach.
struct HistoryView: View {
  let session: Session
  let visible: Bool
  let h: HistoryModel
  let spot: Spot?
  @Environment(Store.self) private var store
  /// Ob man unten mitliest. Das ändert nur, wer selbst rollt: Kommt der Verlauf erst nach dem ersten Zeichnen oder wächst er, will deshalb niemand weiter oben lesen.
  @State private var follow: Bool
  /// Ob das Ende wirklich zu sehen ist
  @State private var there = true
  /// Jemand rollt: mit dem Finger, mit einem Tipp auf die Uhr oder mit VoiceOver. Was wir selbst sanft rollen, zählt nicht.
  @State private var hand = false
  @State private var ours = false
  /// Oben ist nichts mehr zu lesen: Früheres wird gebraucht
  @State private var top = false
  @State private var trip = 0
  /// Gibt es weiter oben noch eine Nachricht von dir?
  @State private var back = false
  /// Mit offener Tastatur im Querformat bleibt kaum Platz: Dort lägen die Knöpfe auf dem Text
  @State private var low = false
  @State private var eyes = Eyes()
  /// Ob die Fundstelle schon im Bild war. Vorher holt nichts Früheres nach
  @State private var placed = false
  /// VoiceOver beginnt an der Fundstelle
  @AccessibilityFocusState private var read: String?
  /// Welche Zeilen gerade zu sehen sind, wohin der letzte Sprung führte und bis wann der Verlauf selbst ans Ende rollt. Kein Zustand, denn das ändert sich beim Rollen ständig und zeichnet nichts.
  private final class Eyes {
    var seen: Set<String> = [], mark: String?, hops = 0, loading = false, rolls = ContinuousClock.now
    /// Welche Zeilen gezeichnet sind. Das weiß jede von sich selbst; `seen` bleibt nach weiten Sprüngen manchmal stehen, und ein laufender Subagent würde dann nicht mehr gefragt.
    var near: Set<String> = []
    /// Eben wurde etwas auf- oder zugeklappt. Bis jemand rollt, bleibt stehen, was dasteht, auch wenn das Ende zu sehen ist.
    var held = false
    /// Woran zu erkennen ist, ob im Projekt Dateien dazukamen
    var stock: String?
  }
  @Environment(\.accessibilityReduceMotion) private var still
  @Environment(\.scenePhase) private var phase
  private static let end = "ende"
  init(session: Session, visible: Bool, h: HistoryModel, spot: Spot? = nil) { self.session = session; self.visible = visible; self.h = h; self.spot = spot; _follow = State(initialValue: spot == nil) }

  var body: some View {
    let words = spot.map { HistoryModel.sought(h.rows, h.turns, $0) } ?? []
    let rights = store.rights(session.id), watch = Watch(open: h.open, pending: h.pending, on: visible && phase == .active && rights.online)
    ScrollViewReader { list in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) { Group {
          if h.older { OlderButton(loading: h.loading) { Task { await older(list) } } }
          ForEach(h.rows) { row in
            let far = rights.online || row.told ? nil : rights.pc
            if let spot { line(row, HistoryRow(row: row, words: HistoryModel.holds(h.turns, row, spot) ? words : [], far: far) { act(row) }.equatable().accessibilityFocused($read, equals: row.id)) }
            else { line(row, HistoryRow(row: row, words: [], far: far) { act(row) }.equatable()) }
          }
          if h.rows.isEmpty { state }
          // Unter den letzten Zeilen bleibt Platz für die Knöpfe
          Color.clear.frame(height: h.rows.contains(where: \.mine) ? 62 : 14).id(Self.end).accessibilityHidden(true)
        }
        // Den Rand trägt jede Zeile selbst. Läge er um den Stapel, hielte die Rollstelle die Zeile auch waagrecht fest und schöbe den Verlauf an den linken Rand.
        .frame(maxWidth: 720, alignment: .leading).padding(.horizontal, 18).frame(maxWidth: .infinity) }
        .scrollTargetLayout().padding(.top, 14)
      }
      .defaultScrollAnchor(.bottom, for: .initialOffset).defaultScrollAnchor(follow ? .bottom : .top, for: .sizeChanges).defaultScrollAnchor(.top, for: .alignment)
      .scrollDismissesKeyboard(.interactively)
      .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.001) { eyes.seen = Set($0); look() }
      .onChange(of: h.rows.first?.id) { look() }.onChange(of: h.older) { look() }
      .onScrollPhaseChange { _, now in hand = now != .idle && !(now == .animating && ours); if hand { eyes.mark = nil; eyes.held = false }; if now == .idle { ours = false } }
      .onScrollGeometryChange(for: Reach.self) { Reach($0) } action: { old, new in
        there = new.atEnd; low = new.height < 180
        if new.atEnd {
          if !eyes.held { follow = spot == nil }
          // Ein paar Punkte über dem Ende zählen schon als Ende. Nimmt ein Hinweis unten Platz weg, verdeckte er sonst die letzte Zeile.
          if follow, !hand, new.height < old.height { toEnd(list) }
          // Bei Zuwachs hält die Liste das Ende selbst, legt ihre Zeilen aber gleich darauf noch einmal aus und springt dabei manchmal weit nach oben (gemessen: 416 Punkte am iPad, halbe Breite)
          else if follow, !hand, new.content != old.content { eyes.rolls = .now + .milliseconds(200); trip += 1 }
        }
        else if hand { follow = false }
        // Es ist etwas dazugekommen, oder das gelbe Schild, die Tastatur, ein wachsendes Schreibfeld nehmen unten Platz weg. Wer am Ende war, bleibt dort. Springt die Liste, während der Verlauf selbst ans Ende rollt, will niemand oben lesen.
        else if follow { if new.content != old.content || new.height != old.height { toEnd(list) } else if old.atEnd, .now > eyes.rolls { follow = false } }
        top = new.atTop && !h.rows.isEmpty && (!follow && !eyes.held || new.content <= new.height)
      }
      // Die Höhen der Zeilen stimmen erst, wenn sie gezeichnet sind, und die letzte Änderung daran meldet SwiftUI manchmal nicht. Darum noch ein paarmal nachrollen, auch wenn das Ende schon da scheint.
      .task(id: trip) { for n in 0..<20 where trip > 0 { try? await Task.sleep(for: .milliseconds(80)); if Task.isCancelled || !follow || hand || there && n > 3 { return }; if !ours { eyes.rolls = .now + .milliseconds(200); list.scrollTo(Self.end, anchor: .bottom) } } }
      // Erst wenn man oben ankommt oder noch Platz ist. Beim Aufgehen steht der Verlauf einen Augenblick lang am Anfang, und das ist kein Grund, Früheres zu holen.
      .onChange(of: Need(top: top && h.loaded && h.older && (spot == nil || placed), first: h.rows.first?.id)) { _, now in if now.top, now.first != nil { Task { await older(list) } } }
      .task(id: h.loaded) { if let spot, h.loaded, !placed { await place(list, spot) } }
      // Wer etwas abschickt, will es dort stehen sehen, und die Antwort danach auch
      .onChange(of: store.sending.contains(session.id)) { _, on in if on { toEnd(list, gently: true) } }
      .overlay(alignment: .bottomTrailing) {
        HStack(spacing: 8) {
          if !follow, !there, spot == nil, !h.rows.isEmpty { Button { toEnd(list, gently: true) } label: { Icon(.bottom, 18).frame(width: 44, height: 44).contentShape(.rect) }.modifier(Plate()).accessibilityLabel(t("app.toEnd")).transition(.opacity) }
          if back || !there, !low, h.rows.contains(where: \.mine) {
            HStack(spacing: 0) {
              Button { Task { await hop(list, back: true) } } label: { Icon(.up, 18).frame(width: 48, height: 44).contentShape(.rect).opacity(back ? 1 : 0.35) }.disabled(!back).accessibilityLabel(t("session.promptBack"))
              Color.linie2.frame(width: 1, height: 24)
              Button { Task { await hop(list, back: false) } } label: { Icon(.down, 18).frame(width: 48, height: 44).contentShape(.rect).opacity(there ? 0.35 : 1) }.disabled(there).accessibilityLabel(t("session.promptOn"))
            }
            .modifier(Plate())
          }
        }
        .padding(12)
      }
    }
    .task(id: "\(session.lastActivity)\(session.state)\(store.rights(session.id).online)") { await h.refresh() }
    .task(id: session.live?.status == .busy) { await h.working(session.live?.status == .busy) }
    // Ein Subagent, der noch läuft, meldet sich nicht von selbst
    .task(id: watch) { while watch.on, !Task.isCancelled { await h.ask(eyes.near); if !h.pending { return }; try? await Task.sleep(for: .seconds(3)) } }
    .onChange(of: store.finds, initial: true) {
      let all = store.client.assets(project: session.projectId), now = "\(all.count) \(all.map(\.at).max() ?? 0)", was = eyes.stock
      eyes.stock = now; if let was, was != now { Task { await h.recheck(eyes.near) } }
    }
    .background(Color.tisch)
  }
  private struct Watch: Equatable { let open: [HistoryModel.Open], pending: Bool, on: Bool }
  private struct Need: Equatable { let top: Bool, first: String? }
  private struct Reach: Equatable {
    let atEnd: Bool, atTop: Bool, height: CGFloat, content: CGFloat
    init(_ g: ScrollGeometry) { height = g.containerSize.height - g.contentInsets.bottom; content = g.contentSize.height; atEnd = g.contentOffset.y + height >= content - 60; atTop = g.contentOffset.y + g.contentInsets.top < 120 }
  }
  private struct Plate: ViewModifier {
    func body(content: Content) -> some View { content.buttonStyle(RowStyle()).foregroundStyle(Color.ink).background(Color.tisch, in: .rect(cornerRadius: 8)).overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.linie2) } }
  }
  /// Die Zeile, von der aus ein Sprung zählt. Steht der letzte Sprung noch da, zählt er: Am Ende lässt sich nicht jede Nachricht ganz nach oben rollen, und dann käme man nicht weiter.
  private var base: Int {
    // Wer schnell weitertippt, springt von dort weiter, wohin er schon unterwegs ist. Wer nicht am Ende mitliest, steht noch am Ziel, bis er selbst rollt (dann ist `mark` leer):
    // `seen` darf dort nicht mitreden, denn nach einem weiten Sprung meldet die Liste die sichtbaren Zeilen manchmal nicht, und es ginge vom Anfang aus weiter (gemessen beim Aufgehen einer Fundstelle)
    if let m = eyes.mark, eyes.hops > 0 || !follow || eyes.seen.contains(m), let i = h.rows.firstIndex(where: { $0.id == m }) { return i }
    return h.rows.firstIndex { eyes.seen.contains($0.id) } ?? h.rows.endIndex
  }
  private func line(_ row: HistoryModel.Row, _ content: some View) -> some View {
    content.modifier(CopyMenu(on: row.told) { copyMenu(row) })
      .onAppear { eyes.near.insert(row.id) }.onDisappear { eyes.near.remove(row.id) }
  }
  /// Ein Tipp auf einen Subagent, seinen Auftrag oder „Frühere Nachrichten“ darin. Was aufgeht, wächst nach unten; hielte der Verlauf dabei sein Ende fest, schöbe es alles darüber hinaus.
  private func act(_ row: HistoryModel.Row) {
    // Der letzte Sprung zählt nicht mehr: Am Ende las jemand schon längst etwas anderes
    if follow { eyes.mark = nil }
    eyes.held = true; follow = false
    Task {
      if case .more = row.kind { if let a = row.path.last { await h.earlier(a) }; return }
      await h.toggle(row)
      // Ist nach dem Zuklappen das Ende wieder da, zieht der Verlauf auch wieder mit
      switch row.kind { case .agent(_, open: true), .brief(open: true): break; default: return }
      try? await Task.sleep(for: .milliseconds(300)); if eyes.held, there { eyes.held = false; follow = spot == nil }
    }
  }
  private func look() { let now = h.older || HistoryModel.hop(h.rows, from: base, back: true) != nil; if now != back { back = now } }
  /// Von einer deiner Nachrichten zur nächsten. Davor wird nachgeladen, bis eine kommt; hinter der letzten geht es ans Ende.
  private func hop(_ list: ScrollViewProxy, back: Bool) async {
    guard !eyes.loading else { return }
    if !back, HistoryModel.hop(h.rows, from: base, back: false) == nil { eyes.mark = nil; toEnd(list, gently: true); return }
    follow = false; eyes.held = false
    eyes.loading = true; let found = await target(back: back); eyes.loading = false
    guard let to = found else { return }
    eyes.mark = to; eyes.hops += 1; defer { eyes.hops -= 1 }; UIAccessibility.post(notification: .pageScrolled, argument: nil)
    // Weit weg stimmt die Stelle erst, wenn die Zeilen dort gezeichnet sind
    for _ in 0..<6 { list.scrollTo(to, anchor: .top); try? await Task.sleep(for: .milliseconds(60)); if hand || eyes.mark != to { return } }
    look()
  }
  private func target(back: Bool) async -> String? {
    while back, HistoryModel.hop(h.rows, from: base, back: true) == nil, h.older {
      let first = h.rows.first?.id
      if h.loading { try? await Task.sleep(for: .milliseconds(60)) } else { await h.loadOlder(); if h.rows.first?.id == first { return nil } }
      if Task.isCancelled { return nil }
    }
    return HistoryModel.hop(h.rows, from: base, back: back) ?? h.rows.first?.id
  }
  private func toEnd(_ list: ScrollViewProxy, gently: Bool = false) {
    follow = spot == nil; eyes.held = false; trip += 1; eyes.rolls = .now + .milliseconds(200)
    if gently, visible, !still, !there { ours = true; withAnimation(.snappy(duration: 0.25)) { list.scrollTo(Self.end, anchor: .bottom) } } else { list.scrollTo(Self.end, anchor: .bottom) }
  }
  /// Die oberste sichtbare Zeile bleibt, wo sie ist, wenn darüber etwas dazukommt
  private func older(_ list: ScrollViewProxy) async {
    let first = h.rows.first?.id
    await h.loadOlder()
    // Ein Sprung kann inzwischen weitergeführt haben: Beim Rollen dorthin kommt die Liste kurz am Anfang vorbei und lädt deshalb nach
    let now = eyes.hops > 0 ? eyes.mark : h.rows.first { eyes.seen.contains($0.id) }?.id
    if let to = now ?? first, !follow { list.scrollTo(to, anchor: .top) }
  }
  /// Bringt die Fundstelle ins Bild. Auch hier stimmt die Lage erst, wenn die Zeilen rundherum gezeichnet sind.
  private func place(_ list: ScrollViewProxy, _ spot: Spot) async {
    defer { placed = true }
    guard let to = HistoryModel.find(h.rows, h.turns, spot) else { return }
    eyes.mark = to.row
    for _ in 0..<8 { list.scrollTo(to.row, anchor: UnitPoint(x: 0.5, y: to.y)); try? await Task.sleep(for: .milliseconds(60)); if hand || Task.isCancelled { return } }
    read = to.row; look()
  }
  @ViewBuilder private var state: some View {
    // Ist der PC weg, sagt das schon die Zeile unter dem Verlauf
    if let e = h.error { if store.rights(session.id).online { Note(e).padding(.top, 8) } }
    else if !h.loaded { HStack(spacing: 10) { ProgressView(); Text(t("session.historyLoading")).foregroundStyle(Color.ink2) }.frame(maxWidth: .infinity, minHeight: 120) }
    else { Text(t("session.historyEmpty")).foregroundStyle(Color.ink2).frame(maxWidth: .infinity, minHeight: 120) }
  }
  @ViewBuilder private func copyMenu(_ row: HistoryModel.Row) -> some View {
    if let turn = h.said(row) {
      if case .piece(let p) = row.kind, case .code(let c, _) = p.kind { Button { copy(c, store) } label: { MenuItem(t("app.copyCode"), .copy) } }
      Button { copy(turn.text, store) } label: { MenuItem(t("app.copyMessage"), .copy) }
      ShareLink(item: turn.text) { MenuItem(t("app.share"), .share) }
    }
  }
}

@MainActor func copy(_ s: String, _ store: Store, secret: Bool = false) {
  // Passwörter verlassen dieses Gerät nicht über die gemeinsame Zwischenablage und verfallen nach zwei Minuten
  UIPasteboard.general.setItems([["public.utf8-plain-text": s]], options: secret ? [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(120)] : [:])
  store.tell(t("common.copied"))
}

/// Ein leeres Menü soll sich gar nicht erst regen
private struct CopyMenu<M: View>: ViewModifier {
  let on: Bool
  @ViewBuilder let menu: () -> M
  func body(content: Content) -> some View { if on { content.contextMenu(menuItems: menu) } else { content } }
}
private struct OlderButton: View {
  let loading: Bool, run: () -> Void
  var body: some View {
    Button(action: run) { HStack(spacing: 8) { if loading { ProgressView().controlSize(.small) }; Text(t(loading ? "session.olderLoading" : "session.older")) }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.gruen).frame(maxWidth: .infinity, minHeight: 48).contentShape(.rect) }
      .buttonStyle(RowStyle())
  }
}

private struct HistoryRow: View, Equatable {
  let row: HistoryModel.Row
  /// Gesuchte Wörter, die hier angestrichen sind
  let words: [String]
  /// Der PC, auf dem der Verlauf liegt, solange er weg ist
  let far: String?
  /// Was ein Tipp tut, wo es etwas zu tippen gibt
  let act: () -> Void
  nonisolated static func == (a: Self, b: Self) -> Bool { a.row == b.row && a.words == b.words && a.far == b.far }
  var body: some View { content.modifier(Nested(depth: row.path.count)) }
  @ViewBuilder private var content: some View {
    switch row.kind {
    case .mine(let turn):
      VStack(alignment: .leading, spacing: 5) {
        if turn.at > 0 { Text(Wording.when(turn.at)).font(.footnote).foregroundStyle(Color.ink2) }
        Text(AttributedString(turn.text).whole).font(.body.weight(.medium)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        if turn.images > 0 { Text(t("session.images", ["n": Int(turn.images)])).font(.footnote).foregroundStyle(Color.ink2) }
      }
      .padding(.horizontal, 14).padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(Color.ink)
      .background(Color.gruenHell, in: UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 9, bottomTrailingRadius: 9, topTrailingRadius: 9)).padding(.vertical, 12)
      // Wer von wem ist, zeigt sonst nur die Farbe. Zeit und Bilder gehören dazu, nach dem Text
      .accessibilityElement(children: .combine)
      .accessibilityLabel([t("app.youSaid", ["text": turn.text]), turn.at > 0 ? Wording.when(turn.at) : "", turn.images > 0 ? t("session.images", ["n": Int(turn.images)]) : ""].filter { !$0.isEmpty }.joined(separator: ", "))
    case .lead(let at, let n): Text([Wording.when(at), n > 0 ? t("session.steps", ["n": Int(n)]) : ""].filter { !$0.isEmpty }.joined(separator: ", ")).font(.footnote).foregroundStyle(Color.ink2).padding(.top, 8).padding(.bottom, 4)
    case .piece(let p): PieceView(piece: p, words: words)
    case .assets(let ids): Files(ids: ids)
    case .agent(let a, let open): AgentHead(run: a, open: open, act: act)
    case .brief(let open): Fold(name: t("session.agentBrief"), open: open, act: act) { Text(t("session.agentBrief")).font(.subheadline.weight(.semibold)) }
    case .more(let loading): OlderButton(loading: loading, run: act)
    case .note(let w): note(w)
    case .working(let n): working([t(row.path.isEmpty ? "session.working" : "session.agentWorks"), n > 0 ? t("session.steps", ["n": Int(n)]) : ""].filter { !$0.isEmpty }.joined(separator: ", "))
    }
  }
  private func small(_ s: String) -> some View { Text(s).font(.subheadline).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true).padding(.vertical, 8) }
  @ViewBuilder private func note(_ w: HistoryModel.Row.Word) -> some View {
    if case .empty = w { small(t("session.agentEmpty")) }
    // Ist der PC weg, ist das der Grund, gleich woran es zuletzt lag
    else if let far { small(t("session.farHistory", ["name": far])) }
    else if case .error(let e) = w { Note(e).padding(.vertical, 6) }
    else { HStack(spacing: 10) { ProgressView().controlSize(.small); small(t("session.historyLoading")) } }
  }
  private func working(_ s: String) -> some View {
    HStack(spacing: 8) { AgentSign(look: .busy, size: 14); Text(s).font(.footnote).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true) }.padding(.vertical, 8).accessibilityElement(children: .combine)
  }
}
/// Rückt ein, was zu einem Subagent gehört. Die Striche gehen von Zeile zu Zeile durch, wie bei einem Zitat. Mit sehr großer Schrift reicht einer, sonst bliebe für den Text nichts übrig.
private struct Nested: ViewModifier {
  let depth: Int
  @Environment(\.dynamicTypeSize) private var type
  func body(content: Content) -> some View {
    let n = min(depth, type.isAccessibilitySize ? 1 : 3)
    if n == 0 { content } else {
      content.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, CGFloat(n) * 14)
        .background(alignment: .leading) { HStack(spacing: 12) { ForEach(0..<n, id: \.self) { _ in Color.linie2.frame(width: 2) } }.accessibilityHidden(true) }
    }
  }
}
/// Zeile zum Auf- und Zuklappen. Ob sie offen ist, sagt der Pfeil, für VoiceOver das Merkmal und was ein Tipp tut
private struct Fold<L: View>: View {
  let name: String, open: Bool, act: () -> Void
  @ViewBuilder let label: () -> L
  var body: some View {
    Button(action: act) {
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        Icon(open ? .down : .chevron, 13).foregroundStyle(Color.ink2).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
        label().multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
      }
      .foregroundStyle(Color.ink).padding(.vertical, 6).frame(minHeight: 44).contentShape(.rect)
    }
    .buttonStyle(RowStyle()).accessibilityAddTraits(open ? .isSelected : []).accessibilityHint(t(open ? "sidebar.collapse" : "sidebar.expand", ["name": name]))
  }
}
/// Ein Subagent: Titel, darunter Modell, Dauer und Zustand. Für VoiceOver eine Zeile und eine Überschrift, damit man von einem zum nächsten kommt
private struct AgentHead: View {
  let run: AgentRun, open: Bool, act: () -> Void
  var body: some View {
    let kind = t("session.agent"), name = run.title.nonEmpty ?? kind
    let facts = [run.model, run.at > 0 && run.until > run.at ? Wording.span(run.until - run.at) : "", Wording.state(run.status)].filter { !$0.isEmpty }.joined(separator: ", ")
    Fold(name: name, open: open, act: act) {
      VStack(alignment: .leading, spacing: 2) {
        Text(name).font(.subheadline.weight(.semibold))
        HStack(spacing: 6) { if run.status == .running { AgentSign(look: .busy, size: 12) }; Text(facts).font(.footnote).foregroundStyle(Color.ink2) }
      }
    }
    .accessibilityLabel((name == kind ? [name, facts] : [kind, name, facts]).joined(separator: ", ")).accessibilityInputLabels([name]).accessibilityAddTraits(.isHeader)
  }
}
/// Dateien zu einer Nachricht: Bilder als Vorschau, alles andere als Zeile, beides wie auf der Seite Assets. Was der Stand nicht kennt, fehlt und kommt vielleicht noch
private struct Files: View {
  let ids: [String]
  @Environment(Store.self) private var store
  @Environment(Nav.self) private var nav
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    let _ = store.finds
    let all = ids.compactMap { store.client.asset(id: $0) }, images = all.filter { $0.kind == .image }, rest = all.filter { $0.kind != .image }
    VStack(alignment: .leading, spacing: 4) {
      if !images.isEmpty { FlowRow(spacing: 10) { ForEach(images, id: \.id) { a in link(a, AssetTile(asset: a).frame(width: type.isAccessibilitySize ? 280 : 148).padding(.bottom, 8)) } } }
      ForEach(rest, id: \.id) { a in link(a, AssetRow(asset: a)) }
    }
    // Ohne Bekanntes bleibt eine Zeile ohne Höhe stehen: Die Liste zählt eine Zeile je Kennung
    .padding(.top, all.isEmpty ? 0 : 6).padding(.bottom, all.isEmpty ? 0 : 10).frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .contain).accessibilityLabel(t("session.assets")).accessibilityHidden(all.isEmpty)
  }
  private func link(_ a: Asset, _ label: some View) -> some View {
    Button { nav.open(.asset(a.id)) } label: { label }.buttonStyle(RowStyle()).pulls(.asset(a)).contextMenu { AssetMenu(asset: a) }
  }
}

/// Ein Stück gesetzter Text
struct PieceView: View {
  let piece: Piece
  var words: [String] = []
  @Environment(Store.self) private var store
  @ScaledMetric(relativeTo: .body) private var step: CGFloat = 22
  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 0) {
      ForEach(0..<piece.quote, id: \.self) { _ in Color.linie2.frame(width: 2).padding(.trailing, 12) }
      if piece.depth > 0 {
        Color.clear.frame(width: CGFloat(min(piece.depth, 4) - 1) * step, height: 1)
        Text(piece.marker ?? "").monospacedDigit().foregroundStyle(Color.ink2).frame(minWidth: step, alignment: .leading).padding(.trailing, piece.marker == nil || piece.marker!.count > 2 ? 4 : 0).accessibilityHidden(piece.marker == "•" || piece.marker == nil)
      }
      content.frame(maxWidth: .infinity, alignment: .leading)
    }
    .foregroundStyle(Color.ink).padding(.vertical, piece.depth > 0 ? 3 : 6)
  }
  @ViewBuilder private var content: some View {
    switch piece.kind {
    case .text(let s): Text(s.styled().marked(words, strong: true)).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    case .heading(let n, let s): Text(s.styled(size: n < 3 ? 20 : 17).marked(words, strong: true)).font(.engraved(n == 1 ? 23 : n == 2 ? 20 : 17, n < 3 ? .title3 : .headline)).padding(.top, 8).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    case .rule: Color.linie.frame(height: 1).padding(.vertical, 8)
    case .code(let c, _): CodeBlock(code: c, words: words)
    case .table(let tb): TableBlock(table: tb, words: words)
    }
  }
}
private struct CodeBlock: View {
  let code: String, words: [String]
  @Environment(Store.self) private var store
  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      ScrollView(.horizontal) { Text(AttributedString(code).marked(words, strong: true)).font(.mono(13.5)).lineSpacing(3).textSelection(.enabled).padding(.leading, 13).padding(.vertical, 12).fixedSize(horizontal: true, vertical: true) }.scrollIndicators(.hidden).sideways()
      IconButton(.copy, t("app.copyCode"), size: 16) { copy(code, store) }.foregroundStyle(Color.ink2)
    }
    .background(Color.tisch2, in: .rect(cornerRadius: 7)).overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.linie) }.clipShape(.rect(cornerRadius: 7))
  }
}
private struct TableBlock: View {
  let table: Piece.Table, words: [String]
  var body: some View {
    let n = max(table.head.count, table.rows.map(\.count).max() ?? 0)
    ScrollView(.horizontal) {
      Columns(count: n, trailing: table.trailing) {
        if !table.head.isEmpty { line(table.head, n, head: true); Color.linie2.frame(height: 1) }
        ForEach(Array(table.rows.enumerated()), id: \.offset) { _, r in line(r, n, head: false); Color.linie.frame(height: 1) }
      }
    }
    .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize, axes: .horizontal).sideways()
  }
  private func line(_ cells: [AttributedString], _ n: Int, head: Bool) -> some View {
    ForEach(0..<n, id: \.self) { i in
      Text((cells[safe: i] ?? AttributedString()).styled(.subheadline, size: 15).marked(words, strong: true)).font(head ? .engraved(15, .subheadline) : .subheadline)
        .multilineTextAlignment(table.trailing[safe: i] == true ? .trailing : .leading).padding(.vertical, 9)
    }
  }
}
/// Spalten so breit wie ihr Inhalt, höchstens 280 Punkt, dann bricht er um. `Grid` misst die Zeilenhöhe vor dem Umbruch, und lange Zellen lägen übereinander.
/// Die Teile kommen Zeile für Zeile: erst die Zellen, dann der Strich darunter.
private struct Columns: Layout {
  let count: Int, trailing: [Bool]
  private let gap: CGFloat = 20, most: CGFloat = 280
  struct Sizes { var widths: [CGFloat] = [], heights: [CGFloat] = [], bases: [CGFloat] = [] }
  func makeCache(subviews: Subviews) -> Sizes {
    guard count > 0 else { return Sizes() }
    var z = Sizes(widths: Array(repeating: 0, count: count))
    for (k, v) in subviews.enumerated() where k % (count + 1) < count { z.widths[k % (count + 1)] = max(z.widths[k % (count + 1)], min(most, v.sizeThatFits(.unspecified).width.rounded(.up))) }
    for r in stride(from: 0, to: subviews.count, by: count + 1) {
      let d = (0..<count).map { subviews[r + $0].dimensions(in: .init(width: z.widths[$0], height: nil)) }, base = d.map { $0[.firstTextBaseline] }.max() ?? 0
      z.bases.append(base); z.heights.append(d.map { $0.height + base - $0[.firstTextBaseline] }.max() ?? 0)
    }
    return z
  }
  private func width(_ z: Sizes) -> CGFloat { z.widths.reduce(0, +) + gap * CGFloat(max(0, count - 1)) }
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Sizes) -> CGSize { CGSize(width: width(cache), height: cache.heights.reduce(0) { $0 + $1 + 1 }) }
  func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Sizes) {
    var y = b.minY
    for (r, h) in cache.heights.enumerated() {
      var x = b.minX
      for i in 0..<count {
        let v = subviews[r * (count + 1) + i], w = cache.widths[i], own = ProposedViewSize(width: w, height: nil), d = v.dimensions(in: own), right = trailing.indices.contains(i) && trailing[i]
        v.place(at: CGPoint(x: right ? x + w - d.width : x, y: y + cache.bases[r] - d[.firstTextBaseline]), proposal: own)
        x += w + gap
      }
      subviews[r * (count + 1) + count].place(at: CGPoint(x: b.minX, y: y + h), proposal: .init(width: width(cache), height: 1))
      y += h + 1
    }
  }
}
