import SwiftUI
import WerkbankKern

/// Der Stand, wie ihn die Ansichten lesen. Der Kern meldet nur, welcher Teil sich geändert hat; geholt wird abseits des Hauptfadens und
/// gebündelt, damit auch 3000 Sitzungen keinen Bildwechsel kosten.
@MainActor @Observable final class Store {
  @ObservationIgnored let client: Client
  let demo: Bool

  /// Alle Projekte, auch ausgeblendete, zuletzt Benutztes zuerst
  private(set) var projects: [Project] = []
  private(set) var board = Board(needs: [], working: [], rest: [], more: 0)
  private(set) var needs: [Session] = []
  private(set) var peers: [Peer] = []
  private(set) var pairing: Pairing?
  private(set) var device = Device(id: "", name: "")
  /// Was je Projekt läuft
  private(set) var running: [String: Tally] = [:]
  /// Zählen hoch, wenn sich etwas geändert hat, das nur einzelne Ansichten brauchen: `.task(id:)` lädt dann nach
  private(set) var finds = 0
  private(set) var apps = 0
  private(set) var terms = 0
  private(set) var sessions = 0
  private(set) var links = 0
  private(set) var limits = 0
  private(set) var plans = 0

  private var projectById: [String: Project] = [:]
  private var sessionById: [String: Session] = [:]
  private var dots: [String: String] = [:]

  /// Tafel nur für ein Projekt
  var filter: String? { didSet { if filter != oldValue { limit = Self.page; load([.sessions]) } } }
  private var limit = Store.page
  private static let page: UInt32 = 120

  /// Zuletzt geöffnete Sitzungen und Projekte. Kennungen enthalten Ordnernamen, darum liegt auch diese Liste nur verschlüsselt da.
  private(set) var recent: [String] = []
  func opened(_ r: Route) {
    let id: String
    switch r { case .session(let s): id = s; case .project(let p, _): id = p; default: return }
    guard recent.first != id else { return }
    recent = Array(([id] + recent.filter { $0 != id }).prefix(12))
    if !demo, recalled { try? Sealed.write(recent, to: "zuletzt") }
  }

  /// Meldungszeile unten
  var notice: Notice?
  /// Getipptes, das nicht ankam, je Terminal und in der Reihenfolge des Tippens: Wer ohne Leitung langsam tippt, bekommt vom Kern mehrere Stücke.
  /// Der Text bleibt im Kern, er kann ein Passwort sein.
  private(set) var unsent: [String: [Unsent]] = [:]
  /// Sitzungen und einzelne Eingabezeilen, die gerade zu sehen sind. Ihre Meldung steht dort und nicht noch einmal in der Zeile unten.
  @ObservationIgnored var watched: [String: Int] = [:]
  /// Zu welcher Sitzung ein Terminal gehört. Ist der PC weg, sagt es der Stand nicht mehr.
  @ObservationIgnored var homes: [String: String] = [:]
  /// Angefangene Nachrichten je Sitzung. Bleiben, bis sie abgeschickt sind, auch beim Drehen, Falten und Wechseln
  var drafts: [String: String] = [:]
  /// Sitzungen, für die gerade eine Nachricht unterwegs ist, die weckt oder einen neuen Agent anlegt. Steht hier und nicht in der Ansicht: Nach dem Drehen stünde sonst
  /// ein frischer Knopf da, der dasselbe noch einmal täte.
  private(set) var sending: Set<String> = []
  /// Von hier geweckt: Das Terminal gibt es schon, der Stand nennt es aber noch nicht
  private(set) var woken: [String: String] = [:]
  /// Ob Entwürfe und zuletzt Geöffnetes schon gelesen sind. Weckt iOS die App bei gesperrtem Gerät, geht das noch nicht, und wer dann schriebe, löschte sie.
  @ObservationIgnored private var recalled = false
  /// Nicht privat: Die Prüfungen legen einen langen Verlauf hinein
  @ObservationIgnored var histories: [String: HistoryModel] = [:]
  @ObservationIgnored private(set) var consoles: [String: Console] = [:]
  @ObservationIgnored private let ear: Ear
  @ObservationIgnored private var waiting: Set<Part> = []
  @ObservationIgnored private var loading = false
  /// Wird gerufen, wenn neu jemand wartet: Haptik und Meldung
  @ObservationIgnored var onNeeds: (([Session]) -> Void)?
  /// Ein PC ist gekommen oder gegangen
  @ObservationIgnored var onPeers: (() -> Void)?

  struct Tally: Equatable, Sendable { var needs = 0, live = 0, busy = 0 }
  struct Notice: Identifiable, Equatable { let id = UUID(); let text: String; var error = false; var undo: String? }

  init(demo: Bool, client: Client, ear: Ear) {
    self.ear = ear; self.demo = demo; self.client = client
    ear.store = self
    // Der letzte Stand steht sofort da, noch bevor eine Verbindung steht
    let all: Set<Part> = [.sessions, .finds, .apps, .terms, .peers, .pairing, .settings]
    take(Snapshot(client, all, nil, limit))
    recall()
    client.start()
  }
  /// Beim Verlassen: iOS darf die App jederzeit beenden, Angefangenes soll das überleben
  func keep() { recall(); if !demo, recalled { try? Sealed.write(drafts.filter { !$0.value.isEmpty }, to: "entwuerfe") } }
  /// Beim Start und jedes Mal, wenn die App wieder vorne ist, bis es gelungen ist. Was man inzwischen selbst geschrieben oder geöffnet hat, gilt vor dem Gespeicherten.
  func recall() {
    guard !demo, !recalled else { return }
    do {
      let d = try Sealed.stored([String: String].self, in: "entwuerfe") ?? [:], r = try Sealed.stored([String].self, in: "zuletzt") ?? []
      recalled = true; drafts.merge(d) { now, _ in now }; recent = Array((recent + r.filter { !recent.contains($0) }).prefix(12))
    } catch { /* Noch gesperrt. Beim nächsten Mal */ }
  }
  /// Der Kern sichert dabei auf die Platte, darum abseits des Hauptfadens
  func stop() -> Task<Void, Never> { ear.store = nil; for c in consoles.values { c.detach() }; return Task.detached { [client] in client.stop() } }

  // MARK: Nachladen

  fileprivate func load(_ parts: Set<Part>) {
    waiting.formUnion(parts)
    guard !loading else { return }
    loading = true
    Task {
      while !waiting.isEmpty {
        let now = waiting, client = client, filter = filter, limit = limit
        waiting = []
        take(await Task.detached(priority: .userInitiated) { Snapshot(client, now, filter, limit) }.value)
      }
      loading = false
    }
  }
  private func take(_ s: Snapshot) {
    if let p = s.projects { projects = p; projectById = Dictionary(p.map { ($0.id, $0) }) { a, _ in a } }
    if let l = s.sessions {
      sessionById = l; running = s.running; sessions += 1
      let known = Set(needs.map(\.id)), fresh = s.needs.filter { !known.contains($0.id) }
      if needs != s.needs { needs = s.needs }
      if !fresh.isEmpty { onNeeds?(fresh) }
      // Ist der PC weg, kann die Sitzung drüben enden, ohne dass es hier jemand erfährt: Danach gilt nur noch, was der Stand sagt
      for id in woken.keys where l[id].map({ $0.ptyId != nil || project($0.projectId)?.offline == true }) ?? true { woken[id] = nil }
    }
    if let b = s.board, b != board { board = b }
    if let p = s.peers { peers = p; dots = Dictionary(p.map { ($0.id, $0.color) }) { a, _ in a }; links += 1; judge(); onPeers?() }
    if s.parts.contains(.pairing), pairing != s.pairing { pairing = s.pairing }
    if let d = s.device { device = d }
    if s.parts.contains(.finds) { finds += 1 }
    if s.parts.contains(.apps) { apps += 1 }
    if s.parts.contains(.terms) { terms += 1 }
    if s.parts.contains(.usage) { limits += 1 }
    if s.parts.contains(.plans) { plans += 1 }
  }
  func more() { limit += Self.page; load([.sessions]) }

  // MARK: Nachschlagen

  func project(_ id: String) -> Project? { projectById[id] }
  func session(_ id: String) -> Session? { sessionById[id] }
  func peer(_ id: String) -> Peer? { peers.first { $0.id == id } }
  /// Farbe des Punkts an der Marke. Alles hier liegt auf einem anderen PC; der Punkt sagt, auf welchem, sobald es mehr als einen gibt.
  func dot(_ p: Project) -> String? { peers.count > 1 ? dots[p.peer] ?? "" : (dots[p.peer].flatMap { $0.isEmpty ? nil : $0 }) }
  /// Was sich damit gerade machen lässt
  func rights(_ id: String) -> Rights { _ = links; _ = projects; return client.rights(id: id) }
  /// Warum es gerade nicht geht. „Sobald der PC wieder da ist, geht es hier weiter“ gilt nur für einen, der bloß weg ist. Laut Proxy getrennt oder mit einer anderen Version kommt er so nicht wieder.
  func why(_ r: Rights, _ project: String?) -> String? {
    if !r.online, let s = project.flatMap(self.project).flatMap({ peer($0.peer) }).flatMap(AwayNote.reason) { return s }
    return r.why.map { sentence($0) }
  }
  /// Claude-Konten mit gültigen Limits, das engste vorne. Was inzwischen abgelaufen ist, lässt der Kern weg.
  func accounts() -> [ClaudeAccount] { _ = limits; return client.accounts() }
  var visible: [Project] { projects.filter { !$0.hidden } }
  /// PCs, die gerade weg sind, aber eigentlich da sein sollten
  var away: [Peer] { peers.filter { [.offline, .versions, .removed].contains($0.status) || $0.proxyLocked || late.contains($0.id) } }
  /// Kurze Abrisse heilen von selbst, davon muss niemand lesen. Bis der Kern einen PC aufgibt, vergeht aber fast eine Minute, und so lange sähe der alte Stand aus wie der jetzige.
  private(set) var late: Set<String> = []
  @ObservationIgnored private var patience = Patience()
  private func judge() {
    let l = patience.late(Set(peers.filter { $0.status == .connecting || $0.status == .offline }.map(\.id))); if l != late { late = l }
    if let next = patience.next { Task { try? await Task.sleep(until: next, clock: .continuous); if patience.next == next { judge() } } }
  }
  /// Solange die App weg war, hat sie selbst aufgelegt. Die Zeit zählt nicht.
  func back() { patience = Patience(); if !late.isEmpty { late = [] }; judge() }

  /// Der Verlauf bis zum Ende oder, mit `spot`, der Abschnitt bis zu einer Fundstelle. Beide stehen für sich: So ist das Ende gleich wieder da.
  func history(_ session: String, _ spot: Spot? = nil) -> HistoryModel {
    let id = spot.map { "\(session)#\($0.before)" } ?? session
    if let h = histories[id] { return h }
    // Verläufe sind groß: Die zuletzt gelesenen reichen
    if histories.count > 8, let old = histories.values.filter({ $0.id != id }).min(by: { $0.used < $1.used }) { histories[old.id] = nil }
    let h = HistoryModel(id: id, end: spot?.before) { [client] in try await client.history(session: session, before: $0) } agents: { [client] in try await client.agentHistory(session: session, agent: $0, before: $1) }
    histories[id] = h; return h
  }
  /// Was gerade zu sehen ist, je Ansicht: Am iPad stehen zwei Sitzungen nebeneinander, und beim Drehen kommt die neue Ansicht, bevor die alte geht.
  @ObservationIgnored private var eyes: [(id: UUID, ptys: [String], session: String)] = []
  var viewed: (ptys: [String], session: String) { (eyes.flatMap(\.ptys), eyes.last { !$0.session.isEmpty }?.session ?? "") }
  func sees(_ id: UUID, ptys: [String] = [], session: String = "") {
    eyes.removeAll { $0.id == id }; if !ptys.isEmpty || !session.isEmpty { eyes.append((id, ptys, session)) }
    let v = viewed; client.viewing(ptys: v.ptys, session: v.session)
  }
  func console(_ pty: String) -> Console {
    if let c = consoles[pty] { return c }
    // Jedes hält seinen ganzen Bildschirm samt Verlauf: Die zuletzt benutzten reichen, die anderen liest der PC neu vor
    if consoles.count > 7, let old = consoles.values.filter({ $0.idle != nil }).min(by: { $0.idle! < $1.idle! }) { consoles[old.pty] = nil }
    let c = Console(pty: pty, client: client); consoles[pty] = c
    // Wer die Frage inzwischen beantwortet hat, braucht den Hinweis auf den Versuch davor nicht mehr: eine einzelne Taste, die niemand noch einmal schicken darf.
    // Alles andere, etwa ein Auftrag, der noch im Eingabefeld steht, bleibt zu lesen.
    c.onAnswered = { [weak self] in
      guard let self, let all = unsent[pty] else { return }
      let left = all.filter { $0.canSendAgain() || $0.chars() > 1 || $0.why().key == "remote.errPasted" }; unsent[pty] = left.isEmpty ? nil : left
    }
    return c
  }
  func lost(_ u: Unsent) {
    unsent[u.id(), default: []].append(u); consoles[u.id()]?.model.lost()
    guard let all = unsent[u.id()] else { return }
    if watched[homes[u.id()] ?? u.id(), default: 0] == 0 { tell([homes[u.id()].flatMap(session)?.title, LostNote.text(all)].compactMap { $0 }.joined(separator: ": "), error: true) }
    else if all.count == 1 { AccessibilityNotification.Announcement(LostNote.text(all)).post() }
  }
  func drop(unsent pty: String) { unsent[pty] = nil }
  /// Startet der PC neu, läuft die Sitzung in einem neuen Terminal weiter. Was für das alte gedacht war, gehört trotzdem noch zu ihr.
  func strays(_ session: String, besides pty: String?) -> [String] { unsent.keys.filter { $0 != pty && homes[$0] == session }.sorted() }
  /// Nur auf ausdrücklichen Wunsch. Jedes Stück geht für sich hinaus, darum mit etwas Abstand: Sonst könnten zwei sich überholen.
  func sendAgain(_ pty: String) {
    let all = unsent[pty] ?? []; unsent[pty] = nil
    Task { for u in all { u.sendAgain(); try? await Task.sleep(for: .milliseconds(150)) } }
  }

  // MARK: Abschicken

  /// Das Terminal, in dem die Sitzung gerade läuft
  func pty(_ s: Session) -> String? { s.ptyId ?? woken[s.id] }
  /// Ist im Terminal eine Frage offen, wäre die Eingabetaste hinter der Nachricht die Antwort darauf, meist „Ja“, auch wenn „nein, warte“ darin steht. Dasselbe gilt für die Frage,
  /// ob man dem Ordner vertraut, während der Agent startet. Gefragt wird der Stand von jetzt und nicht der vom letzten Zeichnen.
  func held(_ s: Session) -> Bool { let now = session(s.id) ?? s; return pty(now) != nil && now.wantsKeys }
  /// Schickt den Entwurf ab: in das laufende Terminal, oder er weckt die Sitzung. Liefert, ob er hinausging.
  func send(_ s: Session) async -> Bool {
    guard let msg = drafts[s.id], !held(s) else { return false }
    if let pty = pty(session(s.id) ?? s) { console(pty).send(msg); drafts[s.id] = nil; return true }
    return await once(s.id) { size in
      let p = try await client.openSession(session: s.id, prompt: msg, cols: size.cols, rows: size.rows)
      if session(s.id)?.ptyId == nil {
        woken[s.id] = p
        // Endet sie, bevor der Stand sie je als wach zeigt, bliebe sie hier sonst für immer wach
        Task { try? await Task.sleep(for: .seconds(30)); if woken[s.id] == p { woken[s.id] = nil } }
      }
      sent(msg, s.id); return true
    } ?? false
  }
  /// Derselbe Entwurf als neuer Agent im selben Ordner. Liefert dessen Sitzung.
  func startAnew(_ s: Session) async -> String? {
    guard let msg = drafts[s.id] else { return nil }
    return await once(s.id) { size in
      let n = try await client.newSession(project: s.projectId, cwd: s.cwd, prompt: msg, cols: size.cols, rows: size.rows)
      sent(msg, s.id); return n.sessionId
    }
  }
  /// Solange für diese Sitzung etwas unterwegs ist, bewirkt ein zweites Tippen nichts
  private func once<T>(_ id: String, _ work: @MainActor ((cols: UInt16, rows: UInt16)) async throws -> T) async -> T? {
    guard sending.insert(id).inserted else { return nil }
    defer { sending.remove(id) }
    do { return try await work(Console.lastSize) } catch { fail(error); return nil }
  }
  /// Nimmt aus dem Entwurf, was hinausging. Was man inzwischen dazugeschrieben oder beigelegt hat, bleibt stehen.
  private func sent(_ msg: String, _ id: String) {
    guard var d = drafts[id], let r = d.range(of: msg) else { return }
    d.removeSubrange(r); d = String(d.drop(while: \.isWhitespace)); drafts[id] = d.isEmpty ? nil : d
  }

  func close(shell pty: String, project: String, _ nav: Nav) { run { try await $0.closeTerm(pty: pty) }; leave(shell: pty, project: project, nav) }
  /// Nur hier zu, am PC gibt es sie nicht mehr
  func leave(shell pty: String, project: String, _ nav: Nav) { forget(console: pty); nav.drop { $0 == .shell(pty: pty, project: project) } }
  func shells(_ project: String) -> [TermInfo] { _ = terms; return client.terms(project: project).filter { $0.kind == .shell } }
  func forget(console pty: String) { unsent[pty] = nil; consoles[pty]?.detach(); consoles[pty] = nil }

  // MARK: Handeln

  /// Führt etwas am anderen PC aus. Geht es nicht, steht der Satz dazu in der Meldungszeile.
  @discardableResult func act(_ work: @Sendable (Client) async throws -> Void) async -> Bool {
    do { try await work(client); return true } catch { fail(error); return false }
  }
  func run(_ work: @escaping @Sendable (Client) async throws -> Void) { Task { await act(work) } }
  func fail(_ e: any Error) { if !(e is CancellationError) { tell(sentence(e), error: true) } }
  func tell(_ text: String, error: Bool = false, undo: String? = nil) {
    notice = Notice(text: text, error: error, undo: undo)
    AccessibilityNotification.Announcement(text).post()
  }
}

/// Alles, was ein Nachladen braucht, auf einmal und abseits des Hauptfadens geholt
private struct Snapshot: Sendable {
  let parts: Set<Part>
  var projects: [Project]?, sessions: [String: Session]?, needs: [Session] = [], running: [String: Store.Tally] = [:], board: Board?, peers: [Peer]?, pairing: Pairing?, device: Device?
  init(_ c: Client, _ parts: Set<Part>, _ filter: String?, _ limit: UInt32) {
    self.parts = parts
    if parts.contains(.sessions) {
      projects = c.projects()
      let all = c.sessions()
      for s in all where s.live != nil || s.attention != nil {
        var t = running[s.projectId] ?? .init()
        if s.attention != nil { t.needs += 1 }
        if s.live != nil { t.live += 1 }
        if s.state == .busy || s.state == .starting || s.state == .shell { t.busy += 1 }
        running[s.projectId] = t
      }
      sessions = Dictionary(all.map { ($0.id, $0) }) { a, _ in a }
      needs = c.needsYou()
      board = c.board(project: filter, limit: limit)
    }
    if parts.contains(.peers) { peers = c.peers() }
    if parts.contains(.pairing) { pairing = c.pairing() }
    if parts.contains(.settings) { device = c.device() }
  }
}

/// Nimmt Rückrufe des Kerns aus seinem Faden an
final class Ear: Watcher, @unchecked Sendable {
  @MainActor weak var store: Store?
  func unsent(lost: Unsent) { Task { @MainActor in store?.lost(lost) } }
  func changed(parts: [Part]) { Task { @MainActor in store?.load(Set(parts)) } }
  func message(kind: MessageKind, phrase: Phrase) { Task { @MainActor in store?.tell(sentence(phrase), error: kind == .error) } }
}

/// Der Satz zu einem Baustein aus dem Kern
@MainActor func sentence(_ p: Phrase) -> String { t(p.key, p.params) }
@MainActor func sentence(_ e: any Error) -> String {
  if case Fail.Failed(let p)? = e as? Fail { return sentence(p) }
  return t("app.errUnknown")
}
/// Beim Laden riss es ab. „Schau nach, ob es noch angekommen ist“ passt nur zu dem, was zum PC unterwegs war.
@MainActor func sentence(loading e: any Error) -> String {
  if case Fail.Failed(let p)? = e as? Fail, p.key == "remote.errLost" { return t("ios.loadTorn", p.params) }
  return sentence(e)
}

/// Wer länger als acht Sekunden keine Verbindung hat
struct Patience {
  static let limit = Duration.seconds(8)
  private var since: [String: ContinuousClock.Instant] = [:]
  /// Wann der nächste dazukommt
  private(set) var next: ContinuousClock.Instant?
  mutating func late(_ gone: Set<String>, now: ContinuousClock.Instant = .now) -> Set<String> {
    since = Dictionary(uniqueKeysWithValues: gone.map { ($0, since[$0] ?? now) })
    next = since.values.map { $0 + Self.limit }.filter { $0 > now }.min()
    return Set(since.filter { $0.value + Self.limit <= now }.keys)
  }
}
