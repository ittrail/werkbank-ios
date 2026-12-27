import SwiftUI
import WerkbankKern

/// Bereiche eines Projekts, Reihenfolge wie am Desktop
enum Area: String, CaseIterable, Hashable, Codable, Sendable {
  case agents, assets, apps, sitebin, links, contacts, meetings, plans
  var glyph: Glyph { switch self { case .agents: .agents; case .assets: .assets; case .apps: .apps; case .sitebin: .sitebin; case .links: .links; case .contacts: .contacts; case .meetings: .meetings; case .plans: .plans } }
  func count(_ c: Counts) -> Int { let n = switch self { case .agents: c.sessions; case .assets: c.assets; case .apps: c.apps; case .sitebin: c.sites; case .links: c.links; case .contacts: c.contacts; case .meetings: c.meetings; case .plans: c.plans }; return Int(n) }
}

/// Was von einer Sitzung zu sehen ist
enum Face { case history, terminal }

/// Eine Stelle weiter vorne im Verlauf, zu der jemand aus der Suche gesprungen ist: `before` und `at` wie in `AnswerHit`
struct Spot: Equatable, Sendable { let id = UUID(); let before: UInt64, at: Int64, query: String }

/// Alles, was sich öffnen lässt. Am Handy ein Schritt nach vorn, am Tablet ein Tab.
enum Route: Hashable, Codable, Sendable {
  case board
  case session(String)
  case project(String, Area)
  case asset(String)
  case shell(pty: String, project: String)
  case web(project: String, url: String, title: String)
  case meeting(String, project: String)
  case connections
  case settings
  case usage
  case licences
}

enum Sheet: Identifiable {
  case newAgent(project: String?, cwd: String?), newProject, editProject(String)
  case give(Gift), move(String)
  case link(project: String, WebLink?), site(project: String, Site?), contact(project: String, Contact?), plan(project: String, Plan?)
  case pair, keys, paste(Pasting)
  var id: String { switch self {
    case .newAgent: "agent"; case .newProject: "project"; case .editProject(let p): "edit" + p; case .give: "give"; case .move(let s): "move" + s
    case .link: "link"; case .site: "site"; case .contact: "contact"; case .plan: "plan"; case .pair: "pair"; case .keys: "keys"; case .paste: "paste" } }
}
struct Question { let title: String, text: String, go: String, keep: String; var danger = true; let run: @MainActor () -> Void }
/// Was man einem Agent in die Eingabe legen kann
enum Gift: Hashable, Sendable { case asset(Asset), meeting(Meeting), text(String, project: String), files([URL], project: String) }

enum Tab: String, CaseIterable, Hashable, Codable { case board, projects, search
  var glyph: Glyph { switch self { case .board: .board; case .projects: .folder; case .search: .search } }
}

/// Wo man gerade ist. Hält beide Formen, schmal und breit, und setzt sie beim Drehen, Falten und Teilen ineinander um.
@MainActor @Observable final class Nav {
  struct Pane: Identifiable, Codable, Equatable { var id = UUID(); var tabs: [Route]; var active = 0; var route: Route? { tabs.indices.contains(active) ? tabs[active] : nil } }

  var tab: Tab = .board
  var paths: [Tab: [Route]] = [:]
  var panes: [Pane] = [Pane(tabs: [.board])]
  var focus = 0 { didSet { if !touching { typing = focus } } }
  /// Welche Hälfte die Tastatur hat. Wechselt sie durch eine Berührung, dann erst, wenn der Finger weg ist: Geht die Tastatur zu, rückt alles nach, und der Tipper ginge ins Leere.
  private(set) var typing = 0
  @ObservationIgnored private var touching = false
  func touch(_ i: Int) { touching = true; if focus != i { focus = i } }
  func release() { touching = false; if typing != focus { typing = focus } }
  /// Anteil des linken Bereichs
  var split: CGFloat = 0.5
  var sidebar = true
  /// Verlauf oder Terminal, je offener Sitzung. Wer eine öffnet, die nicht zu sehen ist, fängt dort an, wo sie gerade steht: bei einer offenen Frage im Terminal.
  var faces: [String: Face] = [:]
  /// Wer an eine frühere Stelle gesprungen ist, liest dort, bis er selbst ans Ende geht oder die Sitzung neu öffnet
  var spots: [String: Spot] = [:]
  var sheet: Sheet?
  /// Rückfrage vor etwas, das sich nicht oder nur schwer zurücknehmen lässt
  var question: Question?
  /// Sprungfeld am Tablet
  var jumping = false
  /// Womit das Suchfeld aufgeht, für Bildschirmfotos und Prüfungen
  @ObservationIgnored var seek: String?
  /// Gerade sucht jemand Fotos, Dateien oder Kontakte zum Beilegen aus
  var choosing = false
  @ObservationIgnored private var closed: [Route] = []
  private(set) var wide = false

  /// Ab dieser Breite gilt die Aufteilung des Desktops
  static let wideFrom: CGFloat = 700
  /// Darunter bleibt neben dem, was man gerade schreibt, für nichts anderes Platz. So wenig ist es nur quer am Handy mit offener Tastatur: am größten iPhone im Terminal genau 260
  /// (dort fehlt der Tastatur die Zeile mit den Vorschlägen).
  nonisolated static let lowBelow: CGFloat = 280

  /// Eine Adresse auf dem PC selbst geht durch den Tunnel, alles andere in den Browser
  func tunnel(_ u: URL, project: String?) -> Bool {
    guard let project, ["localhost", "127.0.0.1"].contains(u.host()?.lowercased() ?? "") else { return false }
    open(.web(project: project, url: u.absoluteString, title: "\(u.host() ?? ""):\(u.port ?? (u.scheme == "https" ? 443 : 80))")); return true
  }
  func layout(wide w: Bool) {
    guard w != wide else { return }
    wide = w
    if w {
      // Was am Handy zuletzt offen war, steht am Tablet als Tab
      let was = (faces, spots); for r in (paths[tab] ?? []) { open(r) }; (faces, spots) = was
      if tab == .search { jumping = true }
    } else if let r = panes[safe: focus]?.route {
      tab = .board; paths[.board] = r == .board ? [] : [r]
    }
  }

  func open(_ r: Route, beside: Bool = false, spot: Spot? = nil) {
    jumping = false
    if case .session(let id) = r, spot != nil || !showing.contains(r) { faces[id] = spot.map { _ in .history }; spots[id] = spot }
    guard wide else {
      if r == .board { tab = .board; paths[.board] = []; return }
      if paths[tab]?.last != r { paths[tab, default: []].append(r) }
      return
    }
    if beside { openBeside(r); return }
    // Schon irgendwo offen: dorthin, statt es zweimal zu zeigen
    for (i, p) in panes.enumerated() { if let k = p.tabs.firstIndex(of: r) { focus = i; panes[i].active = k; return } }
    add(r, to: focus)
  }
  private func add(_ r: Route, to i: Int) {
    let i = panes.indices.contains(i) ? i : 0
    // Ein anderer Bereich desselben Projekts ersetzt den Tab, sonst wächst die Leiste mit jedem Blick
    if case .project(let p, _) = r, let k = panes[i].tabs.firstIndex(where: { if case .project(p, _) = $0 { true } else { false } }) { panes[i].tabs[k] = r; panes[i].active = k; return }
    if let k = panes[i].tabs.firstIndex(of: r) { panes[i].active = k; return }
    let at = panes[i].tabs.isEmpty ? 0 : panes[i].active + 1
    panes[i].tabs.insert(r, at: at); panes[i].active = at
  }
  /// Ersetzt, was gerade zu sehen ist, etwa beim Wechsel des Bereichs
  func swap(_ old: Route, for new: Route) {
    if wide { for i in panes.indices { if let k = panes[i].tabs.firstIndex(of: old) { panes[i].tabs[k] = new } } }
    else if let k = paths[tab]?.lastIndex(of: old) { paths[tab]?[k] = new }
  }
  func openBeside(_ r: Route? = nil) {
    guard wide else { return }
    let r = r ?? panes[focus].route ?? .board
    move(r, to: panes.count == 1 ? 1 : 1 - focus)
  }
  /// Abgelegt, was aus einer Liste gezogen wurde: am Rand daneben, sonst als Tab in dieser Hälfte
  func drop(_ r: Route, on i: Int, side: HorizontalEdge?) {
    guard wide, panes.indices.contains(i) else { return }
    guard panes.count == 1, let side else { move(r, to: i); return }
    move(r, to: 1); if side == .leading { panes.swapAt(0, 1); focus = 0 }
  }
  private func move(_ r: Route, to: Int) {
    // Der Tab wandert: Zweimal dasselbe gäbe es sonst nirgends, und ein Terminal hat nur eine Ansicht
    if let i = panes.indices.first(where: { $0 != to && panes[$0].tabs.contains(r) }), let k = panes[i].tabs.firstIndex(of: r) {
      panes[i].tabs.remove(at: k); if panes[i].tabs.isEmpty { panes[i].tabs = [.board] }
      if panes[i].active >= k { panes[i].active = max(0, panes[i].active - 1) }
    }
    if to == panes.count { panes.append(Pane(tabs: [r])) } else { add(r, to: to) }
    focus = to
  }
  func close(_ i: Int, _ k: Int) {
    guard panes.indices.contains(i), panes[i].tabs.indices.contains(k) else { return }
    closed.append(panes[i].tabs.remove(at: k))
    if panes[i].active > k || panes[i].active >= panes[i].tabs.count { panes[i].active = max(0, panes[i].active - 1) }
    if panes[i].tabs.isEmpty { if panes.count > 1 { panes.remove(at: i); focus = 0 } else { panes[i].tabs = [.board]; panes[i].active = 0 } }
  }
  func closeOthers(_ i: Int, _ k: Int) { let keep = panes[i].tabs[k]; closed += panes[i].tabs.filter { $0 != keep }; panes[i].tabs = [keep]; panes[i].active = 0 }
  func closeActive() { close(focus, panes[focus].active) }
  func reopen() -> Bool { guard let r = closed.popLast() else { return false }; open(r); return true }
  /// Zur nächsten Sitzung, die auf jemanden wartet
  func next(_ store: Store) { if let s = store.needs.first(where: { current != .session($0.id) }) { open(.session(s.id)) } else { store.tell(t("common.nothingWaiting")) } }
  func step(_ d: Int) { guard wide else { return }; let n = panes[focus].tabs.count; panes[focus].active = (panes[focus].active + d + n) % n }
  func pick(_ n: Int) { guard wide else { return }; let c = panes[focus].tabs.count; panes[focus].active = n == 9 ? c - 1 : min(n - 1, c - 1) }
  func back() { if !(paths[tab]?.isEmpty ?? true) { paths[tab]?.removeLast() } }

  var current: Route? { wide ? panes[safe: focus]?.route : paths[tab]?.last ?? (tab == .board ? .board : nil) }
  /// Alle Ansichten, die gerade zu sehen sind
  var showing: [Route] { wide ? panes.compactMap(\.route) : [current].compactMap { $0 } }
  /// Verschwundenes aus Tabs und Wegen nehmen, etwa nach dem Trennen
  func drop(_ gone: (Route) -> Bool) {
    for t in paths.keys { paths[t]?.removeAll(where: gone) }
    for i in panes.indices.reversed() { for k in panes[i].tabs.indices.reversed() where gone(panes[i].tabs[k]) { close(i, k) } }
    closed.removeAll(where: gone)
  }
}

extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }
