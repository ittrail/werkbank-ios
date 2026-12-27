import SwiftUI
import WerkbankKern

/// Verlauf einer Sitzung, seitenweise vom PC geholt und in einzeln ladbare Zeilen zerlegt
@MainActor @Observable final class HistoryModel {
  struct Row: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable { case mine(Turn), lead(at: Int64, steps: UInt32), piece(Piece) }
    let id: String
    let kind: Kind
    /// Ganze Nachricht, zu der die Zeile gehört, zum Kopieren und Vorlesen
    let turn: Int
    /// Eine Nachricht von dir: dorthin führen die Sprünge
    var mine: Bool { if case .mine = kind { true } else { false } }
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
  /// Gehört die Zeile zur gesuchten Nachricht?
  nonisolated static func holds(_ turns: [Turn], _ r: Row, _ spot: Spot) -> Bool { turns[safe: r.turn].map { $0.by != .you && $0.at == spot.at } ?? false }
  let id: String
  private(set) var turns: [Turn] = []
  private(set) var rows: [Row] = []
  private(set) var older = false
  private(set) var loading = false
  private(set) var loaded = false
  private(set) var error: String?
  @ObservationIgnored private(set) var used = Date.now
  @ObservationIgnored private var before: UInt64 = 0
  @ObservationIgnored private var cache: [String: [Row]] = [:]
  @ObservationIgnored private var busy = false
  @ObservationIgnored private var again = false
  @ObservationIgnored private var taken = false
  @ObservationIgnored private var queue: [CheckedContinuation<Void, Never>] = []
  /// Hier hört der Abschnitt auf; nil = am Ende des Verlaufs. Was davor kommt, ändert sich nicht mehr, darum wird er nur einmal geholt.
  @ObservationIgnored private let end: UInt64?
  typealias Fetch = @Sendable (_ before: UInt64?) async throws -> History
  @ObservationIgnored private let fetch: Fetch

  init(id: String, end: UInt64? = nil, fetch: @escaping Fetch) { self.id = id; self.end = end; self.fetch = fetch }

  /// Auffrischen und Nachladen lesen beide, was da ist, warten auf den PC und schreiben danach alles neu. Zugleich verlöre das eine, was das andere eben geholt hat.
  private func alone(_ work: @MainActor () async -> Void) async {
    if taken { await withCheckedContinuation { queue.append($0) } } else { taken = true }
    await work()
    // Der Nächste übernimmt den Platz gleich, sonst käme das Nachladen bei einer Sitzung, die ständig schreibt, nie an die Reihe
    if queue.isEmpty { taken = false } else { queue.removeFirst().resume() }
  }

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
      await alone {
        do {
          let page = try await fetch(end)
          var merged = page.turns, start = page.before
          if let k = Self.joint(turns, page.turns), k > 0 { merged = turns[..<k] + page.turns; start = before }
          before = start
          await show(merged)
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
    guard before > 0, !loading else { return }
    loading = true; defer { loading = false }
    await alone {
      guard before > 0 else { return }
      do {
        let page = try await fetch(before)
        before = page.before
        await show(page.turns + turns)
      } catch { self.error = sentence(loading: error) }
    }
  }

  private func show(_ list: [Turn]) async {
    guard list != turns || !loaded else { older = before > 0; return }
    let known = cache
    let (rows, next) = await Task.detached(priority: .userInitiated) { Self.rows(list, known) }.value
    turns = list; cache = next; older = before > 0
    self.rows = rows
  }
  nonisolated private static func rows(_ list: [Turn], _ known: [String: [Row]]) -> ([Row], [String: [Row]]) {
    var out: [Row] = [], next: [String: [Row]] = [:], seen: [String: Int] = [:]
    for (i, turn) in list.enumerated() {
      // Zeit und Absender kennzeichnen eine Nachricht; wächst die letzte noch, ändert sich nur ihre Länge
      let base = "\(turn.at)\(turn.by == .you ? "d" : "c")", n = seen[base, default: 0]; seen[base] = n + 1
      let id = n == 0 ? base : "\(base)-\(n)", key = "\(id)/\(turn.text.utf8.count)/\(turn.tools)/\(turn.images)/\(i)"
      if let r = known[key] { out += r; next[key] = r; continue }
      var r: [Row] = []
      if turn.by != .you, turn.at > 0 || turn.tools > 0 { r.append(Row(id: id + "s", kind: .lead(at: turn.at, steps: turn.tools), turn: i)) }
      if turn.by == .you { r.append(Row(id: id, kind: .mine(turn), turn: i)) } else { r += Markup.pieces(turn.text).map { Row(id: "\(id).\($0.id)", kind: .piece($0), turn: i) } }
      out += r; next[key] = r
    }
    return (out, next)
  }
}
