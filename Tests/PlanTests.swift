import Foundation
import SwiftUI
import Testing
import WerkbankKern
@testable import Werkbank

/// Zeitpläne: was in die Felder des Systems geht und wieder zurück, und wie es in Worten dasteht
@MainActor struct PlanTests {
  private func plan(_ r: Repeat, _ days: [Int32] = [], on: Bool = true, next: Int64? = nil, time: String = "06:30") -> Plan { Plan(id: "x", projectId: "p", title: "Nacht", prompt: "fasse zusammen", time: time, repeat: r, days: days, date: "2026-12-31", on: on, next: next, runs: []) }

  @Test func timesAndDaysComeBackAsTheyWere() throws {
    // 02:30 gibt es am letzten Sonntag im März nicht; im Feld muss sie sich trotzdem einstellen lassen
    for s in ["00:00", "02:30", "06:05", "23:59"] { #expect(Planning.time(try #require(Planning.clock(s))) == s) }
    for s in ["2026-01-01", "2026-03-29", "2028-02-29", "2026-12-31"] { #expect(Planning.date(try #require(Planning.day(s))) == s) }
    #expect(Planning.clock("") == nil && Planning.clock("7") == nil && Planning.day("morgen") == nil && Planning.day("") == nil)
    #expect(Planning.date(Planning.tomorrow(try #require(Planning.day("2026-12-31")))) == "2027-01-01")
  }
  @Test func weekdaysBeginWithMonday() {
    Texts.current = Texts(.de); #expect((1...7).map { Planning.weekday($0) } == ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]); #expect((1...7).map { Planning.weekday($0, short: true) } == ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"])
    Texts.current = Texts(.en); #expect(Planning.weekday(1) == "Monday" && Planning.weekday(7, short: true) == "Sun"); Texts.current = Texts(.de)
  }
  @Test func theRhythmReadsLikeASentence() {
    Texts.current = Texts(.de)
    #expect(Planning.rhythm(plan(.daily)) == t("plan.dailyAt", ["time": "06:30"])); #expect(Planning.rhythm(plan(.workdays)) == t("plan.workdaysAt", ["time": "06:30"]))
    #expect(Planning.rhythm(plan(.weekly, [4, 1])) == t("plan.weeklyAt", ["days": "Montag und Donnerstag", "time": "06:30"])); #expect(Planning.rhythm(plan(.once)).contains("31. Dezember"))
  }
  /// Den nächsten Lauf sagt nur der PC. Ein ausgeschalteter hat keinen, und ein einmaliger steht schon in der Zeile davor
  @Test func theNextRunComesFromThePC() throws {
    Texts.current = Texts(.de); let there = try #require(Planning.day("2026-12-31")).addingTimeInterval(-5.5 * 3600).ms
    #expect(Planning.next(plan(.daily, on: false, next: there)) == t("plan.off")); #expect(Planning.next(plan(.daily)) == nil); #expect(Planning.next(plan(.daily, next: there)) == t("plan.next", ["when": Wording.near(there)]))
    #expect(Planning.next(plan(.once, next: there)) == nil); #expect(Planning.next(plan(.once, next: there, time: "21:30")) != nil, "am PC gilt eine andere Uhr")
  }
}

/// Eine Sitzung am Limit. Ob sie offen ist, sagt `live`, nicht der Zustand.
@MainActor struct LimitTests {
  private func session(_ s: SessionState, live: Bool = true, again: Int64? = nil) -> Session {
    Session(id: "a", projectId: "p", cwd: "", title: "Titel", icon: "", lastPrompt: "mach weiter", lastActivity: 0, createdAt: 0, state: s, live: live ? Live(status: .idle, here: true, startedAt: 0, statusAt: 0, memMb: 0) : nil, ptyId: nil, attention: nil, keep: false, limit: SessionLimit(kind: .fiveHours, resets: Date.now.ms + 3_600_000, at: 0, again: again))
  }
  @Test func theStateNamesTheMoment() {
    Texts.current = Texts(.de); let a = session(.atLimit), g = session(.goesOn, again: Date.now.ms + 3_780_000)
    #expect(Wording.state(a) == t("common.statusLimit", ["when": Wording.near(a.limit!.resets)])); #expect(Wording.state(g) == t("common.statusGoesOn", ["when": Wording.near(g.limit!.again!)])); #expect(Wording.state(session(.limitOver)) == t("common.statusLimitOver"))
    // In der Liste steht das statt des letzten Auftrags, und VoiceOver sagt es auch
    for s in [a, g, session(.limitOver)] { #expect(Wording.line(s) == Wording.state(s)); #expect(Wording.spoken(s, project: "Werkstatt").contains(Wording.state(s))) }
  }
  @Test func theSignFollowsWhetherItIsOpen() { for s in [SessionState.atLimit, .limitOver, .goesOn] { #expect(session(s).look == .ready); #expect(session(s, live: false).look == .parked) } }
}

/// Die Suche in Claudes Antworten: Fundstelle, Anstriche und was über den Antworten Platz hat
@MainActor struct SpotTests {
  private func turn(_ text: String, _ at: Int64, _ by: Author = .claude) -> Turn { Turn(by: by, text: text, at: at, tools: 0, images: 0) }
  private func model(_ turns: [Turn]) async -> HistoryModel { let h = HistoryModel(id: "a", end: 40) { _ in History(turns: turns, before: 12) }; await h.refresh(); return h }
  private func spot(_ at: Int64, _ q: String) -> Spot { Spot(before: 40, at: at, query: q) }
  private func text(_ h: HistoryModel, _ id: String?) -> String? { h.rows.first { $0.id == id }.flatMap { if case .piece(let p) = $0.kind { p.plain } else { nil } } }

  /// Der Abschnitt bis zur Fundstelle wird genau dort geholt und danach nie wieder: Er ändert sich nicht, und Neues gehört ans Ende
  @Test func thePartUpToTheSpotIsFetchedOnce() async {
    let asked = Box<[UInt64?]>([]), h = HistoryModel(id: "a#40", end: 40) { b in await asked.set { $0.append(b) }; return History(turns: [Turn(by: .claude, text: "eins \(b ?? 0)", at: 1, tools: 0, images: 0)], before: 12) }
    await h.refresh(); await h.refresh(); #expect(asked.value == [40]); #expect(h.older); await h.loadOlder(); #expect(asked.value == [40, 12])
  }
  @Test func aFailedFetchIsTriedAgain() async {
    let n = Box(0), h = HistoryModel(id: "a#40", end: 40) { _ in if await n.set({ $0 += 1; return $0 }) == 1 { throw Fail.Failed(phrase: Phrase(key: "remote.errRefused", params: [:])) }; return History(turns: [Turn(by: .claude, text: "da", at: 1, tools: 0, images: 0)], before: 0) }
    await h.refresh(); #expect(h.error != nil && !h.gone(self.spot(9, "x"))); await h.refresh(); #expect(h.error == nil && h.turns.count == 1)
  }
  @Test func theSpotIsTheParagraphWithTheWords() async throws {
    let h = await model([turn("Der Blitzableiter fehlt", 7), turn("Blitzableiter?", 8, .you), turn("Erster Absatz.\n\nHier steht der Blitz.\n\nDer neue Blitzableiter an Stütze 9.\n\nEnde.", 9)])
    func found(_ q: String) -> String? { text(h, HistoryModel.find(h.rows, h.turns, spot(9, q))?.row) }
    #expect(found("blitzableiter stutze")?.hasPrefix("Der neue") == true, "alle Wörter zählen mehr als eines, Akzente zählen nicht"); #expect(found("blitz") == "Hier steht der Blitz."); #expect(found("absatz fehlt") == "Erster Absatz.")
    // Steht das Gesuchte dort nicht wörtlich, beginnt man am Anfang der Nachricht
    #expect(HistoryModel.find(h.rows, h.turns, spot(9, "Kran"))?.row == h.rows.first { HistoryModel.holds(h.turns, $0, spot(9, "")) }?.id)
    #expect(HistoryModel.find(h.rows, h.turns, spot(8, "Blitzableiter")) == nil, "deine eigene Nachricht ist keine Antwort"); #expect(HistoryModel.find(h.rows, h.turns, spot(5, "x")) == nil); #expect(h.gone(spot(5, "x")) && !h.gone(spot(9, "x")))
  }
  /// In einem langen Stück Code käme sonst nur der Anfang ins Bild
  @Test func aLongPieceOpensWhereTheWordIs() async throws {
    let code = (1...40).map { $0 == 31 ? "let mast = 9" : "let a\($0) = \($0)" }.joined(separator: "\n"), h = await model([turn("```\n" + code + "\n```", 9)]), y = try #require(HistoryModel.find(h.rows, h.turns, spot(9, "mast"))).y
    #expect(y > 0.7 && y < 0.85, "\(y)")
  }
  @Test func everyWordIsMarkedOnce() {
    #expect("Mast  mast Kran a".sought == ["Mast", "Kran"]); #expect("a".sought == ["a"]); #expect("  ".sought.isEmpty)
    let s = AttributedString("Stütze 9 und STUTZE 10, Kran").marked(["stütze", "kran"], strong: true), hits = s.runs.filter { $0.backgroundColor == .gruen }.map { String(s[$0.range].characters) }
    #expect(hits == ["Stütze", "STUTZE", "Kran"]); #expect(AttributedString("Mast").marked([]) == AttributedString("Mast"))
  }
  /// Steht es wörtlich da, ist nur das gemeint und nicht jedes „der“ auf der Seite
  @Test func theWholePhraseCountsMore() async {
    #expect("der  neue".sought(in: ["Der Mast", "Der neue Mast"]) == ["der neue"]); #expect("neue der".sought(in: ["Der neue Mast"]) == ["neue", "der"]); #expect("mast".sought(in: ["Der Mast"]) == ["mast"])
    let h = await model([turn("Der Mast, der alte, und neue Seile.\n\nDann der neue Mast.", 9)]), s = spot(9, "der neue")
    #expect(HistoryModel.sought(h.rows, h.turns, s) == ["der neue"]); #expect(text(h, HistoryModel.find(h.rows, h.turns, s)?.row) == "Dann der neue Mast.")
  }
  /// Höchstens sechs andere Treffer, und das selbst Geschriebene geht dabei nie leer aus
  @Test func theAnswersStayInSight() {
    func f(_ p: Int, _ w: Int, _ a: Int = 1) -> [Int]? { SearchModelView.above(places: p, written: w, answers: a).map { [$0.places, $0.written] } }
    #expect(f(30, 30, 0) == nil, "ohne Antworten ist Platz für alle"); #expect(f(4, 2) == nil); #expect(f(7, 0) == nil, "für einen einzigen lohnt sich der Knopf nicht")
    #expect(f(30, 30) == [4, 2]); #expect(f(30, 0) == [6, 0]); #expect(f(30, 1) == [5, 1]); #expect(f(1, 30) == [1, 5]); #expect(f(0, 30) == [0, 6])
  }
  /// Aus der Suche zur Stelle, und wer die Sitzung danach wie sonst öffnet, landet am Ende
  @Test func openingTheUsualWayForgetsTheSpot() {
    let n = Nav(), s = spot(9, "x"); n.open(.session("a"), spot: s); #expect(n.spots["a"] == s && n.faces["a"] == .history)
    n.open(.session("b")); #expect(n.spots["b"] == nil); n.open(.session("a")); #expect(n.spots["a"] == nil || n.showing.contains(.session("a")))
  }
}
@MainActor private final class Box<V> { var value: V; init(_ v: V) { value = v }; func set<R: Sendable>(_ f: @Sendable (inout V) -> R) -> R { f(&value) } }
