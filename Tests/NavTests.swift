import Foundation
import Testing
@testable import Werkbank

@MainActor struct NavTests {
  @Test func phonePushesAndNeverTwice() { let n = Nav(); n.open(.session("a")); n.open(.session("a")); #expect(n.paths[.board] == [.session("a")]); n.back(); #expect(n.current == .board) }
  @Test func openingOnThePadUsesOneTabPerProject() {
    let n = Nav(); n.layout(wide: true); n.open(.project("p", .agents)); n.open(.project("p", .links))
    #expect(n.panes[0].tabs == [.board, .project("p", .links)]); #expect(n.current == .project("p", .links))
  }
  @Test func foldingKeepsWhatWasOpen() {
    let n = Nav(); n.open(.session("a")); n.layout(wide: true); #expect(n.current == .session("a"))
    n.open(.session("b")); n.layout(wide: false); #expect(n.current == .session("b"))
  }
  @Test func besideMovesTheTabAndClosingMergesBack() {
    let n = Nav(); n.layout(wide: true); n.open(.session("a")); n.openBeside()
    #expect(n.panes.map(\.tabs) == [[.board], [.session("a")]]); #expect(n.focus == 1)
    n.closeActive(); #expect(n.panes.count == 1); #expect(n.reopen()); #expect(n.current == .session("a"))
  }
  @Test func splittingNeverShowsASessionTwice() {
    let n = Nav(); n.layout(wide: true); n.open(.session("a")); n.close(0, 0); #expect(n.panes[0].tabs == [.session("a")])
    n.openBeside(); #expect(n.panes.map(\.tabs) == [[.board], [.session("a")]])
    n.open(.session("b")); n.openBeside(); #expect(n.panes.map(\.tabs) == [[.board, .session("b")], [.session("a")]]); #expect(n.current == .session("b"))
    n.focus = 1; n.openBeside(); #expect(n.panes.map(\.tabs) == [[.board, .session("b"), .session("a")], [.board]]); #expect(n.panes[1].route == .board)
  }
  @Test func anOpenTabIsFoundInTheOtherPane() { let n = Nav(); n.layout(wide: true); n.open(.session("a")); n.openBeside(); n.focus = 0; n.open(.session("a")); #expect(n.focus == 1); #expect(n.panes.flatMap(\.tabs).filter { $0 == .session("a") }.count == 1) }
  /// Der Tab behält sein Terminal beim Wechseln, beim Wandern und wenn das Fenster schmal wird. Neu geöffnet fängt die Sitzung von vorn an.
  @Test func theFaceStaysWithTheTab() {
    let n = Nav(); n.layout(wide: true); n.open(.session("a")); n.faces["a"] = .terminal
    n.openBeside(); #expect(n.faces["a"] == .terminal); n.layout(wide: false); #expect(n.faces["a"] == .terminal); n.layout(wide: true); #expect(n.faces["a"] == .terminal)
    n.step(1); n.open(.session("a")); #expect(n.faces["a"] == .terminal); n.closeActive(); n.open(.session("a")); #expect(n.faces["a"] == nil)
  }
  /// Schmal gezogen und wieder breit: Was inzwischen offen war, steht dort, wo es schon war, und nicht in beiden Hälften
  @Test func narrowAndWideAgainShowsNothingTwice() {
    let n = Nav(); n.layout(wide: true); n.open(.session("b")); n.openBeside(.session("a")); n.focus = 0
    n.layout(wide: false); #expect(n.current == .session("b")); n.back(); n.open(.session("a")); n.layout(wide: true)
    #expect(n.panes.map(\.tabs) == [[.board, .session("b")], [.session("a")]]); #expect(n.focus == 1)
  }
  @Test func droppingAtTheEdgeAndIntoAHalf() {
    let n = Nav(); n.layout(wide: true); n.drop(.session("a"), on: 0, side: .leading); #expect(n.panes.map(\.tabs) == [[.session("a")], [.board]]); #expect(n.focus == 0)
    n.drop(.asset("x"), on: 1, side: .trailing); #expect(n.panes.map(\.tabs) == [[.session("a")], [.board, .asset("x")]]); #expect(n.focus == 1)
    n.drop(.session("a"), on: 1, side: nil); #expect(n.panes.map(\.tabs) == [[.board], [.board, .asset("x"), .session("a")]])
    let m = Nav(); m.layout(wide: true); m.drop(.session("a"), on: 0, side: .trailing); #expect(m.panes.map(\.tabs) == [[.board], [.session("a")]]); #expect(m.focus == 1)
  }
  @Test func whereADraggedRowLands() {
    #expect(Aim.at(10, of: 700, panes: 1, opens: true, agent: true) == .left); #expect(Aim.at(690, of: 700, panes: 1, opens: true, agent: true) == .right)
    #expect(Aim.at(350, of: 700, panes: 1, opens: true, agent: true) == .agent); #expect(Aim.at(350, of: 700, panes: 1, opens: true, agent: false) == .tab)
    // Eine Adresse im Netz lässt sich nur einem Agent geben, und mehr als zwei Hälften gibt es nicht
    #expect(Aim.at(10, of: 700, panes: 1, opens: false, agent: false) == nil); #expect(Aim.at(10, of: 700, panes: 1, opens: false, agent: true) == .agent); #expect(Aim.at(10, of: 350, panes: 2, opens: true, agent: false) == .tab)
  }
  /// Beim Tippen auf die andere Hälfte wechselt die Tastatur erst, wenn der Finger weg ist, mit einem Kürzel sofort
  @Test func theKeyboardMovesWhenTheFingerIsGone() {
    let n = Nav(); n.layout(wide: true); n.open(.session("a")); n.openBeside(); #expect(n.typing == 1)
    n.touch(0); #expect(n.focus == 0 && n.typing == 1); n.release(); #expect(n.typing == 0)
  }
  @Test func theLastTabLeavesTheBoard() { let n = Nav(); n.layout(wide: true); n.closeActive(); #expect(n.panes[0].tabs == [.board]) }
  @Test func disconnectingTakesTabsAway() { let n = Nav(); n.layout(wide: true); n.open(.session("a")); n.open(.asset("x")); n.drop { $0 == .session("a") }; #expect(n.panes[0].tabs == [.board, .asset("x")]); #expect(!n.reopen()) }
}

@MainActor struct WordingTests {
  let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 14))!
  private func ms(_ s: Double) -> Int64 { Int64((now.timeIntervalSince1970 - s) * 1000) }
  @Test func ages() {
    Texts.current = Texts(.de, system: ["de-AT"])
    #expect(Wording.ago(ms(10), now: now) == "jetzt"); #expect(Wording.ago(ms(240), now: now) == "4 min"); #expect(Wording.ago(ms(3 * 3600), now: now) == "3 h")
    #expect(Wording.ago(ms(20 * 3600), now: now) == "gestern"); #expect(Wording.ago(ms(3 * 86400), now: now) == "Sonntag"); #expect(Wording.ago(ms(10 * 86400), now: now).hasPrefix("13. Dez"))
  }
  @Test func buckets() { #expect(Wording.bucket(ms(60), now: now) == .today); #expect(Wording.bucket(ms(86400), now: now) == .yesterday); #expect(Wording.bucket(ms(5 * 86400), now: now) == .week); #expect(Wording.bucket(ms(20 * 86400), now: now) == .month); #expect(Wording.bucket(ms(90 * 86400), now: now) == .older) }
  @Test func unknownTimesStayEmpty() { #expect(Wording.ago(0, now: now).isEmpty && Wording.when(0).isEmpty && Wording.agoSpoken(0).isEmpty); #expect(!Wording.ago(ms(60), now: now).isEmpty && !Wording.when(ms(60)).isEmpty) }
  @Test func lengths() { #expect(Wording.length(2534) == "42:14"); #expect(Wording.length(3725) == "1:02:05"); #expect(Wording.length(7.9) == "0:07") }
}
