import SwiftUI
import Testing
import WerkbankKern
@testable import Werkbank

/// Was dasteht, muss stimmen: der Zustand in den Listen und Pfade im Verlauf
@MainActor struct ReadingTests {
  /// Jemand hat die Frage am PC schon gesehen und ist gegangen. „Braucht dich“ zeigt sie dann nicht mehr, die Liste muss es sagen.
  @Test func aSeenQuestionStillShows() async throws {
    Texts.current = Texts(.de); let c = Client.demo(lang: "de", scene: "voll", cacheDir: NSTemporaryDirectory() + UUID().uuidString, watcher: Ear())
    let s = try #require(c.sessions().first { $0.state == .waitingPermission }); try await c.seen(session: s.id); let now = try #require(c.session(id: s.id))
    #expect(now.attention == nil && now.state == .waitingPermission && now.lastPrompt != ""); #expect(now.look == .needs, "das Zeichen ist nicht gelb"); #expect(Wording.line(now) == t("common.waitingPermission"))
    let done = try #require(c.sessions().first { $0.state == .parked && $0.lastPrompt != "" }); #expect(done.look == .parked && Wording.line(done) == done.lastPrompt)
  }

  /// Kurze Abrisse meldet niemand, nach acht Sekunden steht da, dass der PC weg ist
  @Test func aPCThatIsGoneIsNamedAfterEightSeconds() {
    var p = Patience(); let t = ContinuousClock.now
    for (at, gone, late) in [(0, ["a"], []), (5, ["a", "b"], []), (6, ["b"], []), (7, ["a", "b"], []), (13, ["a", "b"], ["b"]), (15, ["a", "b"], ["a", "b"]), (16, ["a"], ["a"]), (17, [], [])] as [(Int, Set<String>, Set<String>)] {
      let got = p.late(gone, now: t + .seconds(at)); #expect(got == late, "bei \(at)"); if at == 7 { #expect(p.next == t + .seconds(13)) }
    }
    #expect(p.next == nil)
  }
  @Test func theSupportPagesFollowTheLanguage() {
    #expect(Support.privacy.url(.de).path() == "/datenschutz/" && Support.privacy.url(.en).path() == "/privacy/" && Support.help.url(.de).path() == "/hilfe/" && Support.help.url(.en).path() == "/help/")
    #expect(Support.allCases.allSatisfy { $0.url(.de).scheme == "https" })
  }

  private final class Seen: @unchecked Sendable { var glyphs = 0, lines = 0 }
  private struct Counting: TextRenderer {
    let seen: Seen
    func draw(layout: Text.Layout, in g: inout GraphicsContext) { seen.lines = layout.count; seen.glyphs = layout.reduce(0) { $0 + $1.reduce(0) { $0 + $1.count } }; for l in layout { g.draw(l) } }
  }
  private func set(_ s: AttributedString, _ width: CGFloat) -> Seen {
    let seen = Seen(), r = ImageRenderer(content: Text(s).textRenderer(Counting(seen: seen)).fixedSize(horizontal: false, vertical: true).frame(width: width).environment(\.locale, Locale(identifier: "de-AT"))); _ = r.uiImage; return seen
  }
  /// Bricht ein Pfad um, darf kein Bindestrich dazukommen: Er läse sich wie ein anderer Pfad
  @Test(arguments: ["`C:\\Projekte\\Verwaltungsgebäude\\Schichtübergabe\\Rechnungen.txt`", "Die Datei ist angelegt: `C:\\Projekte\\Verwaltungsgebäude\\Schichtübergabe\\Rechnungen.txt` mit Inhalt.", "Siehe C:\\Projekte\\Verwaltungsgebäude\\Schichtübergabe\\Rechnungen.txt", "https://beispiel.example/Verwaltungsgebäude/Schichtübergabe/Rechnungen"])
  func pathsBreakWithoutAHyphen(_ source: String) throws {
    guard case .text(let s) = try #require(Markup.pieces(source).first).kind else { Issue.record("kein Text"); return }
    for text in [s.styled(), AttributedString(source).whole] {
      #expect(source.replacing("`", with: "") == String(text.characters).replacing("`", with: ""), "der Text ist ein anderer"); let wide = set(text, 4000)
      #expect(wide.lines == 1 && wide.glyphs > 30)
      for w in stride(from: 180.0, through: 340, by: 20) { let narrow = set(text, w); #expect(narrow.lines > 1 && narrow.glyphs <= wide.glyphs, "\(Int(w)) Punkte: \(narrow.glyphs - wide.glyphs) Zeichen zu viel") }
    }
  }
  /// Ein deutsches Wort, das nicht in die Zeile passt, trennt iOS weiterhin richtig
  @Test func wordsAreStillHyphenated() { let s = AttributedString("Betriebsleitungsbesprechungsprotokoll").whole; #expect(set(s, 200).glyphs > set(s, 4000).glyphs) }
}
