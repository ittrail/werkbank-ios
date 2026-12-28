import Testing
import WerkbankKern
@testable import Werkbank

/// Das neu geholte Ende des Verlaufs schließt an der richtigen Stelle an das schon Gelesene an
struct HistoryTests {
  /// Beim Laden war nichts zum PC unterwegs, was dort noch ankommen könnte
  @MainActor @Test func whatBrokeWhileLoadingIsTriedAgain() async {
    let torn = Fail.Failed(phrase: Phrase(key: "remote.errLost", params: ["name": "Evas PC"])), h = HistoryModel(id: "a") { _ in throw torn }
    await h.refresh(); #expect(h.error == t("ios.loadTorn", ["name": "Evas PC"])); #expect(h.error != sentence(torn))
    let other = Fail.Failed(phrase: Phrase(key: "remote.errRefused", params: [:])); #expect(sentence(loading: other) == sentence(other))
  }
  private func turn(_ text: String, _ at: Int64, _ by: Author = .you) -> Turn { Turn(by: by, text: text, at: at, tools: 0, images: 0) }

  @Test func theNewEndMeetsTheOldText() {
    let old = [turn("eins", 1), turn("zwei", 2, .claude), turn("drei", 3), turn("vier", 4, .claude)]
    #expect(HistoryModel.joint(old, [turn("drei", 3), turn("vier", 4, .claude), turn("fünf", 5)]) == 2)
    #expect(HistoryModel.joint(old, [turn("vier und mehr", 4, .claude)]) == 3, "die letzte ist gewachsen")
    // Ist inzwischen mehr dazugekommen, als eine Seite fasst, gibt es keine Naht
    #expect(HistoryModel.joint(old, [turn("neun", 9)]) == nil); #expect(HistoryModel.joint(old, []) == nil); #expect(HistoryModel.joint([], old) == nil)
  }
  /// Über jeder Nachricht von Claude steht, wann sie kam, auch wenn keine Arbeitsschritte davor liegen
  @Test @MainActor func claudesMessagesSayWhen() async {
    let steps = Turn(by: .claude, text: "zwei", at: 2, tools: 3, images: 0), h = HistoryModel(id: "a") { _ in History(turns: [self.turn("eins", 1), steps, self.turn("drei", 3, .claude), self.turn("vier", 0, .claude)], before: 0) }
    await h.refresh(); #expect(h.rows.compactMap { if case .lead(let at, let n) = $0.kind { "\(at) \(n)" } else { nil } } == ["2 3", "3 0"])
    #expect(Set(h.rows.map(\.id)).count == h.rows.count)
  }
  /// Die zwei Knöpfe springen von einer deiner Nachrichten zur nächsten, über Claudes Antworten hinweg
  @Test @MainActor func theButtonsGoFromYourMessageToYourMessage() async throws {
    let h = HistoryModel(id: "a") { _ in History(turns: [self.turn("eins", 1), self.turn("zwei", 2, .claude), self.turn("drei", 3), self.turn("vier", 4, .claude), self.turn("fünf", 5, .claude)], before: 0) }
    await h.refresh(); let r = h.rows, mine = r.filter(\.mine).map(\.id); #expect(mine.count == 2); let one = try #require(r.firstIndex { $0.id == mine[0] }), three = try #require(r.firstIndex { $0.id == mine[1] })
    #expect(HistoryModel.hop(r, from: r.count, back: true) == mine[1]); #expect(HistoryModel.hop(r, from: three, back: true) == mine[0]); #expect(HistoryModel.hop(r, from: one, back: true) == nil)
    #expect(HistoryModel.hop(r, from: one, back: false) == mine[1]); #expect(HistoryModel.hop(r, from: three, back: false) == nil); #expect(HistoryModel.hop([], from: 0, back: false) == nil)
  }
  /// Ohne Uhrzeit sehen alle gleich alt aus: Die Naht darf nicht an der ersten solchen liegen, sonst fehlte alles dazwischen
  @Test func withoutTimesTheTextDecides() {
    let old = ["a", "b", "c", "d", "e"].map { turn($0, 0) }
    #expect(HistoryModel.joint(old, [turn("d", 0), turn("e", 0), turn("f", 0)]) == 3)
    let same = ["ja", "b", "ja", "d"].map { turn($0, 0) }
    #expect(HistoryModel.joint(same, [turn("ja", 0), turn("d", 0)]) == 2, "gleiche Antworten unterscheidet, was danach kommt")
  }
  /// Ein PC, der erst antwortet, wenn die Prüfung es sagt
  private actor Slow {
    private var open: [(before: UInt64?, go: CheckedContinuation<History, Never>)] = []
    var asked: [UInt64?] { open.map(\.before) }
    func fetch(_ b: UInt64?) async -> History { await withCheckedContinuation { open.append((b, $0)) } }
    func answer(_ h: History) { if !open.isEmpty { open.removeFirst().go.resume(returning: h) } }
  }
  @MainActor private func until(_ ok: @MainActor () async -> Bool) async -> Bool {
    for _ in 0..<100 { if await ok() { return true }; try? await Task.sleep(for: .milliseconds(20)) }
    return await ok()
  }
  /// Man blättert zurück, während die Sitzung weiterschreibt: Weder das Alte noch das Neue darf dabei verloren gehen
  @Test @MainActor func olderAndNewerTogetherLoseNothing() async {
    let pc = Slow(), h = HistoryModel(id: "a") { await pc.fetch($0) }
    let five = turn("fünf", 5), six = turn("sechs", 6, .claude), seven = turn("sieben", 7)
    async let first: Void = h.refresh(); #expect(await until { await pc.asked == [nil] }); await pc.answer(History(turns: [five, six], before: 4)); await first
    #expect(h.turns.count == 2)
    let older = Task { await h.loadOlder() }; #expect(await until { await pc.asked == [4] }); let newer = Task { await h.refresh() }; try? await Task.sleep(for: .milliseconds(100))
    let both = await pc.asked.count
    // Fragt es doch beides zugleich, kommt das Neue zuerst an, während das Alte noch unterwegs ist
    await pc.answer(History(turns: [turn("drei", 3), turn("vier", 4, .claude)], before: 2)); #expect(await until { await pc.asked == [nil] }); await pc.answer(History(turns: [five, six, seven], before: 4))
    await older.value; await newer.value; #expect(both == 1, "fragt beides zugleich")
    #expect(h.turns.map(\.text) == ["drei", "vier", "fünf", "sechs", "sieben"]); #expect(h.older)
    let last = Task { await h.loadOlder() }; #expect(await until { await pc.asked == [2] }); await pc.answer(History(turns: [turn("eins", 1)], before: 0)); await last.value
    #expect(h.turns.first?.text == "eins" && !h.older)
  }

  // MARK: Subagents und Dateien

  /// Ein PC mit einer Sitzung und ihren Subagents. Was er nicht kennt, scheitert
  private actor Desk {
    var main: History, talks: [String: History], asked: [String] = []
    init(_ main: History, _ talks: [String: History] = [:]) { self.main = main; self.talks = talks }
    func set(_ h: History) { main = h }
    func set(_ id: String, _ h: History?) { talks[id] = h }
    func talk(_ id: String, _ before: UInt64?) throws -> History {
      let key = before.map { "\(id)#\($0)" } ?? id; asked.append(key)
      guard let h = talks[key] else { throw Fail.Failed(phrase: Phrase(key: "remote.errRefused", params: [:])) }
      return h
    }
  }
  @MainActor private func model(_ pc: Desk) -> HistoryModel { HistoryModel(id: "a") { _ in await pc.main } agents: { try await pc.talk($0, $1) } }
  private func run(_ id: String, _ status: AgentStatus = .done) -> AgentRun { AgentRun(id: id, title: "Titel \(id)", kind: "Explore", model: "Sonnet 5.6", at: 1000, until: 61_000, status: status, steps: 2) }
  private func said(_ text: String, _ at: Int64, tools: UInt32 = 0, _ agents: [AgentRun] = [], _ assets: [String] = []) -> Turn { Turn(by: .claude, text: text, at: at, tools: tools, images: 0, agents: agents, assets: assets) }
  /// Die Zeilen in Kurzform, eingerückt wie am Schirm
  @MainActor private func shape(_ h: HistoryModel) -> [String] {
    h.rows.map { (r: HistoryModel.Row) -> String in
      let what: String
      switch r.kind {
      case .mine(let t): what = "du: \(t.text)"
      case .lead(let at, let n): what = "um \(at), \(n)"
      case .piece(let p): what = p.plain
      case .assets(let l): what = "Dateien \(l.joined(separator: " "))"
      case .agent(let a, let open): what = (open ? "v " : "> ") + a.id
      case .brief(let open): what = (open ? "v " : "> ") + "Auftrag"
      case .more(let loading): what = loading ? "lädt Früheres" : "Früheres"
      case .note(.loading): what = "lädt"
      case .note(.empty): what = "nichts"
      case .note(.error): what = "Fehler"
      case .working(let n): what = "arbeitet \(n)"
      }
      return String(repeating: "  ", count: r.path.count) + what
    }
  }
  @MainActor private func row(_ h: HistoryModel, _ agent: String) throws -> HistoryModel.Row { try #require(h.rows.first { if case .agent(let a, _) = $0.kind { a.id == agent } else { false } }) }
  @MainActor private func brief(_ h: HistoryModel) throws -> HistoryModel.Row { try #require(h.rows.first { if case .brief = $0.kind { true } else { false } }) }
  @MainActor private func near(_ h: HistoryModel) -> Set<String> { Set(h.rows.map(\.id)) }

  /// Über dem Text der Antwort ihre Subagents, darunter ihre Dateien, am Ende, was gerade geschieht. Aufgeklappt folgt der Auftrag, dann die Antworten, und darin geht es genauso weiter
  @Test @MainActor func agentsAndFilesStandWithTheirMessage() async throws {
    let mine = Turn(by: .you, text: "eins", at: 1, tools: 0, images: 1, assets: ["bild"])
    let pc = Desk(History(turns: [mine, said("zwei", 2, tools: 3, [run("x"), run("y", .stopped)], ["plan", "liste"])], before: 0, now: Meanwhile(at: 3, tools: 4, agents: [run("z", .running)])), [
      "x": History(turns: [turn("such alles", 10), said("gefunden", 11, tools: 1, [run("n")])], before: 0), "n": History(turns: [turn("zähl", 12), said("drei", 13)], before: 0), "y": History(turns: [], before: 0),
    ])
    let h = model(pc); await h.refresh()
    // Ein PC, der mehr nennt, als die Sitzung tut: Arbeitet sie nicht mehr, bleiben nur die Subagents
    #expect(shape(h) == ["du: eins", "Dateien bild", "um 2, 3", "> x", "> y", "zwei", "Dateien plan liste", "> z"])
    await h.working(true); #expect(shape(h).suffix(2) == ["arbeitet 4", "> z"]); let shut = shape(h)
    // Geladen wird erst beim Aufklappen
    await h.ask([]); #expect(await pc.asked.isEmpty)
    await h.toggle(try row(h, "x")); #expect(shape(h)[3...5] == ["v x", "  lädt", "> y"]); #expect(h.open == [HistoryModel.Open(id: "x", status: .done)])
    await h.ask([]); #expect(shape(h)[3...8] == ["v x", "  > Auftrag", "  um 11, 1", "  > n", "  gefunden", "> y"])
    await h.toggle(try brief(h)); #expect(shape(h)[4...6] == ["  v Auftrag", "  such alles", "  um 11, 1"])
    await h.toggle(try row(h, "n")); await h.ask([]); #expect(shape(h)[7...11] == ["  v n", "    > Auftrag", "    um 13, 0", "    drei", "  gefunden"])
    await h.toggle(try row(h, "y")); await h.ask([]); #expect(shape(h).contains("  nichts")); #expect(!h.pending)
    #expect(Set(h.rows.map(\.id)).count == h.rows.count, "eine Kennung kommt doppelt vor"); #expect(await pc.asked == ["x", "n", "y"])
    // Kopiert wird die Nachricht, zu der die Zeile gehört, auch in einem Subagent
    for r in h.rows { if case .piece(let p) = r.kind { #expect(h.said(r)?.text == p.plain) } }
    for id in ["x", "y"] { await h.toggle(try row(h, id)) }; #expect(shape(h) == shut); #expect(h.open.isEmpty)
    // Was in einem offenen steckt, merkt er sich
    await h.toggle(try row(h, "x")); #expect(shape(h).contains("    drei")); await h.ask([]); #expect(await pc.asked.count == 3, "fragt noch einmal, obwohl sich nichts geändert hat")
  }
  /// Wird aus dem, was gerade geschieht, eine Antwort, bleiben Kennungen und Aufgeklapptes. Danach wird noch einmal gefragt und dann nie wieder
  @Test @MainActor func anOpenAgentStaysOpenWhenTheAnswerComes() async throws {
    let ask = turn("prüf das", 10), one = said("Schritt eins", 11), pc = Desk(History(turns: [turn("eins", 1)], before: 0, now: Meanwhile(at: 1, tools: 2, agents: [run("z", .running)])), ["z": History(turns: [ask, one], before: 0, now: Meanwhile(at: 11, tools: 5, agents: []))])
    let h = model(pc); await h.working(true); await h.refresh(); await h.toggle(try row(h, "z")); await h.ask([]); await h.toggle(try brief(h))
    #expect(shape(h) == ["du: eins", "arbeitet 2", "v z", "  v Auftrag", "  prüf das", "  um 11, 0", "  Schritt eins", "  arbeitet 5"]); let was = h.rows.map(\.id)
    // Er läuft: gefragt wird immer wieder, aber nur, solange etwas von ihm gezeichnet ist
    #expect(h.pending); await h.ask([]); #expect(await pc.asked.count == 1); await h.ask([was[6]]); #expect(await pc.asked.count == 2)
    await pc.set("z", History(turns: [ask, one, said("fertig", 12)], before: 0)); await pc.set(History(turns: [turn("eins", 1), said("Antwort", 20, tools: 3, [run("z")])], before: 0)); await h.refresh(); await h.working(false)
    #expect(shape(h) == ["du: eins", "um 20, 3", "v z", "  v Auftrag", "  prüf das", "  um 11, 0", "  Schritt eins", "Antwort"])
    let now = Set(h.rows.map(\.id)); for i in 2...6 { #expect(now.contains(was[i]), "die Kennung von „\(shape(h)[i])“ ist neu") }
    #expect(h.pending, "was er zuletzt geschrieben hat, fehlt noch"); await h.ask(near(h)); #expect(shape(h).contains("  fertig")); #expect(!h.pending); await h.ask(near(h)); #expect(await pc.asked.count == 3)
  }
  /// Ändern sich nur Subagents, Dateien oder Schritte, bleibt der Text gleich lang. Zu sehen sein muss es trotzdem
  @Test @MainActor func whatChangesBesidesTheTextShows() async {
    let pc = Desk(History(turns: [said("zwei", 2)], before: 0)), h = model(pc); await h.refresh(); #expect(shape(h) == ["um 2, 0", "zwei"]); let text = h.rows.last?.id
    await pc.set(History(turns: [said("zwei", 2, [], ["plan"])], before: 0)); await h.refresh(); #expect(shape(h) == ["um 2, 0", "zwei", "Dateien plan"])
    await pc.set(History(turns: [said("zwei", 2, [run("x", .running)], ["plan"])], before: 0)); await h.refresh(); #expect(shape(h) == ["um 2, 0", "> x", "zwei", "Dateien plan"])
    await pc.set(History(turns: [said("zwei", 2, [run("x")], ["plan", "liste"])], before: 0)); await h.refresh(); #expect(h.rows[1].kind == .agent(run("x"), open: false)); #expect(shape(h).last == "Dateien plan liste")
    await pc.set(History(turns: [said("zwei", 2, tools: 7)], before: 0)); await h.refresh(); #expect(shape(h) == ["um 2, 7", "zwei"]); #expect(h.rows.last?.id == text)
  }
  /// Jeder Abschnitt eines Subagents beginnt mit seinem Auftrag. Der steht trotzdem nur einmal da, und Früheres kommt darunter
  @Test @MainActor func theBriefStandsOnlyOnce() async throws {
    let ask = turn("prüf das", 10), pc = Desk(History(turns: [], before: 0, now: Meanwhile(at: 0, tools: 0, agents: [run("z", .running)])), ["z": History(turns: [ask, said("c", 13), said("d", 14)], before: 9), "z#9": History(turns: [ask, said("a", 11), said("b", 12)], before: 0)])
    let h = model(pc); await h.refresh(); await h.toggle(try row(h, "z")); await h.ask([])
    #expect(shape(h) == ["v z", "  > Auftrag", "  Früheres", "  um 13, 0", "  c", "  um 14, 0", "  d", "  arbeitet 0"])
    // Neues schließt an, und was schon dasteht, bleibt, auch wenn der Abschnitt nicht mehr so weit zurückreicht
    await pc.set("z", History(turns: [ask, said("d", 14), said("e", 15)], before: 12)); await h.ask(near(h)); #expect(shape(h)[2...8] == ["  Früheres", "  um 13, 0", "  c", "  um 14, 0", "  d", "  um 15, 0", "  e"])
    await h.earlier("z"); #expect(shape(h).filter { !$0.contains("um ") } == ["v z", "  > Auftrag", "  a", "  b", "  c", "  d", "  e", "  arbeitet 0"]); #expect(await pc.asked == ["z", "z", "z#9"])
  }
  /// Klappt das Holen nicht, steht da, warum. Noch einmal auf- und zugeklappt, wird neu gefragt
  @Test @MainActor func aFailedAgentIsAskedAgain() async throws {
    let pc = Desk(History(turns: [said("zwei", 2, [run("x")])], before: 0)), h = model(pc); await h.refresh(); await h.toggle(try row(h, "x")); await h.ask([]); #expect(shape(h)[1...2] == ["v x", "  Fehler"]); #expect(!h.pending)
    await pc.set("x", History(turns: [turn("such", 10), said("da", 11)], before: 0)); for _ in 0..<2 { await h.toggle(try row(h, "x")) }; #expect(shape(h)[2] == "  lädt"); await h.ask([]); #expect(shape(h).contains("  da"))
  }
  /// Aufklappen wartet nicht auf den PC, und was er danach schickt, klappt nichts wieder zu
  @Test @MainActor func unfoldingDoesNotWaitForTheHistory() async throws {
    let pc = Slow(), h = HistoryModel(id: "a") { await pc.fetch($0) }, old = said("zwei", 2, [run("x")])
    async let first: Void = h.refresh(); #expect(await until { await pc.asked == [nil] }); await pc.answer(History(turns: [old], before: 0)); await first
    let next = Task { await h.refresh() }; #expect(await until { await pc.asked == [nil] }); await h.toggle(try row(h, "x")); #expect(shape(h) == ["um 2, 0", "v x", "  lädt", "zwei"])
    await pc.answer(History(turns: [old, turn("drei", 3)], before: 0)); await next.value; #expect(shape(h) == ["um 2, 0", "v x", "  lädt", "zwei", "du: drei"])
  }
  /// Sprünge und Fundstellen gelten dem Gespräch mit dir. Was ein Subagent schreibt oder als Auftrag bekam, zählt dort nicht
  @Test @MainActor func jumpsAndSpotsPassOverAgents() async throws {
    let pc = Desk(History(turns: [turn("eins", 1), said("Der Mast steht.\n\nDer Kran auch.", 2, [run("x")], ["plan"]), turn("drei", 3)], before: 0), ["x": History(turns: [turn("such den Kran", 2), said("Kran, Kran, Mast", 2)], before: 0)])
    let h = model(pc); await h.refresh(); await h.toggle(try row(h, "x")); await h.ask([]); await h.toggle(try brief(h)); let r = h.rows, mine = r.filter(\.mine); #expect(mine.map { h.said($0)?.text } == ["eins", "drei"])
    let inside = try #require(r.firstIndex { !$0.path.isEmpty }); #expect(HistoryModel.hop(r, from: inside, back: true) == mine[0].id); #expect(HistoryModel.hop(r, from: inside, back: false) == mine[1].id)
    let spot = Spot(before: 40, at: 2, query: "Kran Mast"), to = try #require(HistoryModel.find(r, h.turns, spot)), hit = try #require(r.first { $0.id == to.row }); #expect(hit.path.isEmpty); #expect(h.said(hit)?.at == 2)
    #expect(r.allSatisfy { $0.path.isEmpty || !HistoryModel.holds(h.turns, $0, spot) })
  }
  @Test @MainActor func howLongItTook() {
    #expect(Wording.span(41_000) == t("session.seconds", ["n": 41])); #expect(Wording.span(59_400) == t("session.seconds", ["n": 59])); #expect(Wording.span(59_600) == t("time.minutes", ["n": 1])); #expect(Wording.span(-5) == t("session.seconds", ["n": 0]))
    #expect(Wording.span(3_600_000) == t("time.hours", ["n": 1])); #expect(Wording.span(4_320_000) == t("time.hours", ["n": 1]) + " " + t("time.minutes", ["n": 12]))
  }
}
