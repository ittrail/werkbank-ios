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
}
