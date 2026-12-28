import SwiftUI
import WerkbankKern

/// Verlauf einer Sitzung, seitenweise vom PC geholt und in einzeln ladbare Zeilen zerlegt
@MainActor @Observable final class HistoryModel {
  struct Row: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
      case mine(Turn), lead(at: Int64, steps: UInt32), piece(Piece)
      /// Dateien zu einer Nachricht, als Kennungen
      case assets([String])
      /// Ein Subagent. Offen folgt darunter sein Verlauf
      case agent(AgentRun, open: Bool)
      /// Der Auftrag eines Subagents, für sich noch einmal zugeklappt
      case brief(open: Bool)
      /// Früheres aus dem Verlauf eines Subagents
      case more(loading: Bool)
      /// Was dasteht, solange es von einem Subagent nichts zu lesen gibt
      case note(Word)
      /// Was seit der letzten Antwort geschieht
      case working(steps: UInt32)
    }
    enum Word: Equatable, Sendable { case loading, empty, error(String) }
    let id: String
    let kind: Kind
    /// Ganze Nachricht, zu der die Zeile gehört, zum Kopieren und Vorlesen
    let turn: Int
    /// Die Subagents, in deren Verlauf die Zeile steht, der äußerste zuerst; leer = im Verlauf der Sitzung. `turn` zählt im innersten
    var path: [String] = []
    /// Eine Nachricht von dir: dorthin führen die Sprünge
    var mine: Bool { if case .mine = kind { true } else { false } }
    /// Gehört zum Text einer Nachricht, den man kopieren kann
    var told: Bool { switch kind { case .mine, .lead, .piece: true; default: false } }
    /// Gehört zu diesem Subagent: seine Kopfzeile oder etwas darunter
    func belongs(to agent: String) -> Bool { if case .agent(let a, _) = kind, a.id == agent { true } else { path.contains(agent) } }
  }
  /// Wohin ein Sprung von der Zeile `base` aus führt: zu deiner Nachricht davor oder danach
  nonisolated static func hop(_ rows: [Row], from base: Int, back: Bool) -> String? {
    back ? rows.prefix(max(0, base)).last(where: \.mine)?.id : rows.dropFirst(base + 1).first(where: \.mine)?.id
  }
  /// Wo eine Fundstelle steht: in Claudes Nachricht mit dieser Zeit die erste Zeile mit den meisten gesuchten Wörtern. `y` = wie weit unten in ihr; bei einer Zeile, die höher ist als
  /// der Schirm, käme sonst nur ihr Anfang ins Bild. Liefert nil, wenn es die Nachricht nicht mehr gibt.
  nonisolated static func find(_ rows: [Row], _ turns: [Turn], _ spot: Spot) -> (row: String, y: Double)? {
    let mine = rows.filter { holds(turns, $0, spot) }, words = sought(rows, turns, spot)
    guard let first = mine.first else { return nil }
    var best: (row: String, y: Double, n: Int) = (first.id, 0, 0)
    for r in mine {
      guard case .piece(let p) = r.kind else { continue }
      let text = p.plain, hits = words.compactMap { text.holds($0) }
      guard hits.count > best.n, let at = hits.map(\.lowerBound).min() else { continue }
      let lines = text.count(where: { $0 == "\n" }), tall = lines > 12 || text.count > 600
      best = (r.id, !tall ? 0.3 : lines > 12 ? Double(text[..<at].count(where: { $0 == "\n" })) / Double(lines) : Double(text.distance(from: text.startIndex, to: at)) / Double(text.count), hits.count)
    }
    return (best.row, best.y)
  }
  /// Was in der gesuchten Nachricht anzustreichen ist
  nonisolated static func sought(_ rows: [Row], _ turns: [Turn], _ spot: Spot) -> [String] {
    spot.query.sought(in: rows.compactMap { r in if case .piece(let p) = r.kind, holds(turns, r, spot) { p.plain } else { nil } })
  }
  /// Gehört die Zeile zur gesuchten Nachricht? Was ein Subagent darunter schreibt, zählt nicht dazu
  nonisolated static func holds(_ turns: [Turn], _ r: Row, _ spot: Spot) -> Bool { r.path.isEmpty && turns[safe: r.turn].map { $0.by != .you && $0.at == spot.at } ?? false }

  /// Der Verlauf eines Subagents, soweit er geholt ist
  struct Talk: Equatable, Sendable {
    var turns: [Turn] = [], before: UInt64 = 0, now: Meanwhile?
    var loaded = false, loading = false, error: String?
    /// Wie es um ihn stand, als zuletzt gefragt wurde
    var asked: AgentStatus?
    /// Das frisch geholte Ende. Schon Gelesenes bleibt stehen.
    mutating func take(_ page: History, _ status: AgentStatus) {
      // Jeder Abschnitt beginnt mit dem Auftrag, der nächste also auch: Zählte er mit, läge die Naht immer bei ihm
      let head = same(page) ? 1 : 0, old = Array(turns.dropFirst(head)), new = Array(page.turns.dropFirst(head))
      if let k = HistoryModel.joint(old, new), k > 0 { turns = Array(turns.prefix(head + k)) + new } else { turns = page.turns; before = page.before }
      now = page.now; asked = status; loaded = true; error = nil
    }
    mutating func prepend(_ page: History) { turns = page.turns + turns.dropFirst(same(page) ? 1 : 0); before = page.before }
    private func same(_ page: History) -> Bool { guard let a = turns.first, let b = page.turns.first else { return false }; return a.by == .you && a == b }
  }
  /// Alles, woraus die Zeilen entstehen
  private struct Stand: Equatable, Sendable {
    var turns: [Turn] = [], before: UInt64 = 0, now: Meanwhile?
    /// Ob die Sitzung gerade arbeitet
    var works = false
    /// Aufgeklappte Subagents und Aufträge. Gemerkt nach der Kennung und nicht nach der Stelle: Wird aus `now` eine Antwort, bleibt er dort offen
    var open: Set<String> = []
    var talks: [String: Talk] = [:]
  }
  /// Ein aufgeklappter Subagent und wie es um ihn steht
  struct Open: Equatable, Sendable { let id: String, status: AgentStatus }

  let id: String
  private var stand = Stand()
  private(set) var rows: [Row] = []
  private(set) var open: [Open] = []
  var turns: [Turn] { stand.turns }
  var older: Bool { stand.before > 0 }
  private(set) var loading = false
  private(set) var loaded = false
  private(set) var error: String?
  @ObservationIgnored private(set) var used = Date.now
  @ObservationIgnored private var pieces: [String: [Piece]] = [:]
  @ObservationIgnored private var busy = false
  @ObservationIgnored private var again = false
  /// Auffrischen und Nachladen lesen beide, was da ist, warten auf den PC und schreiben danach alles neu. Zugleich verlöre das eine, was das andere eben geholt hat.
  @ObservationIgnored private let fetching = Gate()
  /// Eigens fürs Zeichnen: Ein Tipp aufs Aufklappen soll nicht auf den PC warten
  @ObservationIgnored private let drawing = Gate()
  /// Hier hört der Abschnitt auf; nil = am Ende des Verlaufs. Was davor kommt, ändert sich nicht mehr, darum wird er nur einmal geholt.
  @ObservationIgnored private let end: UInt64?
  typealias Fetch = @Sendable (_ before: UInt64?) async throws -> History
  typealias AgentFetch = @Sendable (_ agent: String, _ before: UInt64?) async throws -> History
  @ObservationIgnored private let fetch: Fetch
  @ObservationIgnored private let agents: AgentFetch

  init(id: String, end: UInt64? = nil, fetch: @escaping Fetch, agents: @escaping AgentFetch = { _, _ in History(turns: [], before: 0) }) { self.id = id; self.end = end; self.fetch = fetch; self.agents = agents }

  /// Geladen, aber die gesuchte Nachricht ist nicht mehr darin
  func gone(_ s: Spot) -> Bool { loaded && !turns.contains { $0.by != .you && $0.at == s.at } }

  /// Holt das Ende des Verlaufs und fügt an, was neu ist. Schon Gelesenes bleibt stehen.
  func refresh() async {
    used = .now
    if end != nil, !turns.isEmpty { return }
    if busy { again = true; return }
    busy = true; defer { busy = false }
    repeat {
      again = false
      await fetching.alone {
        do {
          let page = try await fetch(end), k = Self.joint(turns, page.turns) ?? 0
          // Was gerade geschieht, steht nur am Ende. Ein Abschnitt, der früher aufhört, weiß davon nichts
          let now = end == nil ? page.now : nil
          await show { s in
            if k > 0 { s.turns = s.turns[..<k] + page.turns } else { s.turns = page.turns; s.before = page.before }
            s.now = now
          }
          error = nil; loaded = true
        } catch { self.error = sentence(loading: error) }
      }
    } while again
  }
  /// Wo das frisch geholte Ende im schon Geladenen beginnt. Die Uhrzeit allein genügt nicht: Fehlt sie am PC, ist sie 0, und dann fielen alle Nachrichten zwischen zwei solchen weg.
  /// Darum müssen auch der Text und die nächsten Nachrichten passen. Die letzte darf dabei gewachsen sein.
  nonisolated static func joint(_ old: [Turn], _ page: [Turn]) -> Int? {
    guard !page.isEmpty else { return nil }
    return old.indices.first { k in zip(old[k...], page).prefix(4).allSatisfy { $0.at == $1.at && $0.by == $1.by && $1.text.hasPrefix($0.text) } }
  }
  func loadOlder() async {
    guard older, !loading else { return }
    loading = true; defer { loading = false }
    await fetching.alone {
      guard older else { return }
      do {
        let page = try await fetch(stand.before)
        await show { $0.turns = page.turns + $0.turns; $0.before = page.before }
      } catch { self.error = sentence(loading: error) }
    }
  }

  // MARK: Subagents

  /// Ob die Sitzung gerade arbeitet, sagt ihr Stand und nicht der Verlauf
  func working(_ on: Bool) async { await show { $0.works = on } }
  /// Klappt einen Subagent oder seinen Auftrag auf oder zu
  func toggle(_ row: Row) async {
    var agent: String?
    switch row.kind { case .agent(let a, _): agent = a.id; case .brief: break; default: return }
    let key = agent.map(Self.key) ?? row.id
    await show { s in
      if s.open.remove(key) != nil { return }
      s.open.insert(key)
      // Ging es beim letzten Mal schief, wird neu gefragt, und so lange steht der alte Fehler nicht mehr da
      if let agent, s.talks[agent]?.loaded != true { s.talks[agent] = nil }
    }
  }
  /// Was von den aufgeklappten fehlt oder noch wachsen kann. Was schon dasteht, wird nur neu gefragt, solange etwas davon gezeichnet ist (`near`).
  func ask(_ near: Set<String>) async {
    for a in open {
      if Task.isCancelled { return }
      if stand.talks[a.id]?.loaded == true { guard a.status == .running || stale(a), rows.contains(where: { near.contains($0.id) && $0.belongs(to: a.id) }) else { continue } }
      await load(a)
    }
  }
  /// Kommt von einem aufgeklappten noch etwas nach?
  var pending: Bool { open.contains { $0.status == .running || stale($0) } }
  /// Als zuletzt gefragt wurde, stand es anders um ihn: Was er danach noch geschrieben hat, fehlt
  private func stale(_ a: Open) -> Bool { stand.talks[a.id].map { $0.loaded && $0.asked != a.status } ?? false }
  private func load(_ a: Open) async {
    await fetching.alone {
      do {
        let page = try await agents(a.id, nil)
        await show { $0.talks[a.id, default: Talk()].take(page, a.status) }
      } catch {
        // Abgebrochen, weil sich eben etwas anderes geändert hat: Gleich wird noch einmal gefragt
        if Task.isCancelled { return }
        let why = sentence(loading: error); await show { $0.talks[a.id, default: Talk()].error = why }
      }
    }
  }
  /// Früheres eines Subagents. Es kommt unter seinen Auftrag, also nach unten
  func earlier(_ agent: String) async {
    guard let talk = stand.talks[agent], talk.before > 0, !talk.loading else { return }
    await show { $0.talks[agent]?.loading = true }
    await fetching.alone {
      let from = stand.talks[agent]?.before ?? 0, page = from > 0 ? (try? await agents(agent, from)) : nil
      await show { s in
        if let page { s.talks[agent]?.prepend(page) }
        s.talks[agent]?.loading = false
      }
    }
  }
  /// Am PC sind Dateien dazugekommen: Erst jetzt kann er sie bei Nachrichten nennen, die schon dastehen
  func recheck(_ near: Set<String>) async {
    await refresh()
    await show { s in for k in Array(s.talks.keys) { s.talks[k]?.asked = nil } }
    await ask(near)
  }

  // MARK: Zeilen

  /// Ändert den Stand und zeichnet, was daraus wird. Eins nach dem anderen und immer vom letzten Stand aus: So geht nichts verloren, und Zeilen und Nachrichten passen zusammen.
  private func show(_ change: (inout Stand) -> Void) async {
    await drawing.alone {
      var s = stand; change(&s)
      guard s != stand else { return }
      let next = s, known = pieces
      let draft = await Task.detached(priority: .userInitiated) { Draft(next, known) }.value
      stand = next; pieces = draft.pieces
      if draft.open != open { open = draft.open }
      rows = draft.rows
    }
  }
  nonisolated private static func key(_ agent: String) -> String { "a:" + agent }

  /// Baut die Zeilen. Nur Texte zu zerlegen dauert, darum bleibt davon, was es schon gibt. Alles andere entsteht jedes Mal neu und kann nicht veralten: Schritte, Bilder, Subagents, Dateien.
  private struct Draft: Sendable {
    let stand: Stand, known: [String: [Piece]]
    var rows: [Row] = [], open: [Open] = [], pieces: [String: [Piece]] = [:]
    /// Wie oft ein Subagent schon vorkam, denn eine Kennung darf es in der Liste nur einmal geben
    var met: [String: Int] = [:]

    init(_ stand: Stand, _ known: [String: [Piece]]) {
      self.stand = stand; self.known = known
      add(stand.turns)
      let end = stand.turns.count
      if stand.works, let now = stand.now { rows.append(Row(id: "jetzt", kind: .working(steps: now.tools), turn: end)) }
      for a in stand.now?.agents ?? [] { add(a, end, []) }
    }
    /// `pre` steht vor jeder Kennung. `more`: Es gibt Früheres, und ob es schon unterwegs ist. Der Auftrag steht davor, denn mit ihm beginnt jeder Abschnitt.
    private mutating func add(_ turns: [Turn], _ path: [String] = [], _ pre: String = "", more: Bool? = nil) {
      var seen: [String: Int] = [:], more = more
      for (i, turn) in turns.enumerated() {
        if let loading = more, i > 0 || turn.by != .you { rows.append(Row(id: pre + "m", kind: .more(loading: loading), turn: i, path: path)); more = nil }
        // Zeit und Absender kennzeichnen eine Nachricht; wächst die letzte noch, ändert sich nur ihre Länge
        let base = "\(turn.at)\(turn.by == .you ? "d" : "c")", n = seen[base, default: 0]; seen[base] = n + 1
        let id = pre + (n == 0 ? base : "\(base)-\(n)")
        if turn.by != .you {
          if turn.at > 0 || turn.tools > 0 { rows.append(Row(id: id + "s", kind: .lead(at: turn.at, steps: turn.tools), turn: i, path: path)) }
        } else if path.isEmpty { rows.append(Row(id: id, kind: .mine(turn), turn: i)) } else {
          // Der Auftrag steht immer an erster Stelle. Seine Zeit braucht es dafür nicht
          let key = i == 0 ? pre + "b" : id, on = stand.open.contains(key); rows.append(Row(id: key, kind: .brief(open: on), turn: i, path: path))
          if on { add(turn.text, key, i, path) }
        }
        for a in turn.agents { add(a, i, path) }
        if turn.by != .you { add(turn.text, id, i, path) }
        if !turn.assets.isEmpty { rows.append(Row(id: id + "a", kind: .assets(turn.assets), turn: i, path: path)) }
      }
      if let loading = more { rows.append(Row(id: pre + "m", kind: .more(loading: loading), turn: turns.count, path: path)) }
    }
    private mutating func add(_ text: String, _ id: String, _ i: Int, _ path: [String]) {
      let key = "\(id)/\(text.utf8.count)", all = known[key] ?? Markup.pieces(text); pieces[key] = all
      for p in all { rows.append(Row(id: "\(id).\(p.id)", kind: .piece(p), turn: i, path: path)) }
    }
    private mutating func add(_ a: AgentRun, _ i: Int, _ path: [String]) {
      // Steckte einer in sich selbst, hörte das Aufklappen nie auf
      let key = HistoryModel.key(a.id), n = met[key, default: 0], on = stand.open.contains(key) && !path.contains(a.id); met[key] = n + 1
      let id = n == 0 ? key : "\(key)-\(n)", pre = id + "/", inner = path + [a.id]
      rows.append(Row(id: id, kind: .agent(a, open: on), turn: i, path: path))
      guard on else { return }
      open.removeAll { $0.id == a.id }; open.append(Open(id: a.id, status: a.status))
      guard let talk = stand.talks[a.id], talk.loaded else {
        let why = stand.talks[a.id]?.error
        rows.append(Row(id: pre + "n", kind: .note(why.map(Row.Word.error) ?? .loading), turn: 0, path: inner)); return
      }
      let end = talk.turns.count
      if end == 0 { rows.append(Row(id: pre + "n", kind: .note(.empty), turn: 0, path: inner)) }
      add(talk.turns, inner, pre, more: talk.before > 0 ? talk.loading : nil)
      if a.status == .running { rows.append(Row(id: pre + "w", kind: .working(steps: talk.now?.tools ?? 0), turn: end, path: inner)) }
      for b in talk.now?.agents ?? [] { add(b, end, inner) }
    }
  }
  /// Die ganze Nachricht, zu der eine Zeile gehört
  func said(_ r: Row) -> Turn? {
    guard let agent = r.path.last else { return turns[safe: r.turn] }
    return stand.talks[agent]?.turns[safe: r.turn]
  }
}

/// Lässt immer nur eins laufen und die anderen in der Reihenfolge warten, in der sie kamen
@MainActor private final class Gate {
  private var taken = false
  private var queue: [CheckedContinuation<Void, Never>] = []
  func alone(_ work: @MainActor () async -> Void) async {
    if taken { await withCheckedContinuation { queue.append($0) } } else { taken = true }
    await work()
    // Der Nächste übernimmt den Platz gleich, sonst käme das Nachladen bei einer Sitzung, die ständig schreibt, nie an die Reihe
    if queue.isEmpty { taken = false } else { queue.removeFirst().resume() }
  }
}
