import Foundation
import Testing
import WerkbankKern
@testable import Werkbank

/// Getipptes, das nicht ankam: je Terminal gebündelt, nie von selbst wiederholt, der Text nie in einer Meldung
@MainActor struct UnsentTests {
  private static var title = ""
  private func away() -> (Store, String)? {
    let ear = Ear(), c = Client.demo(lang: "de", scene: "offline", cacheDir: NSTemporaryDirectory() + UUID().uuidString, watcher: ear), s = Store(demo: true, client: c, ear: ear)
    // Das Terminal war schon offen, als die Leitung ging: Seine Kennung kommt aus der Szene mit Leitung
    guard let one = Client.demo(lang: "de", scene: "voll", cacheDir: NSTemporaryDirectory(), watcher: Ear()).sessions().first(where: { $0.ptyId != nil }), let pty = one.ptyId else { return nil }
    s.homes[pty] = one.id; Self.title = one.title
    return (s, pty)
  }
  private func until(_ ok: () -> Bool) async -> Bool {
    for _ in 0..<100 { if ok() { return true }; try? await Task.sleep(for: .milliseconds(50)) }
    return ok()
  }
  private func type(_ text: String, _ s: Store, _ pty: String) { s.client.attach(pty: pty, sink: Quiet(), resume: false).write(bytes: Data(text.utf8)) }

  @Test func slowTypingStaysOneNoteInOrder() async throws {
    let (s, pty) = try #require(away()); s.watched[s.homes[pty] ?? ""] = 1
    type("geheim", s, pty); #expect(await until { s.unsent[pty]?.count == 1 })
    type("wort\r", s, pty); #expect(await until { s.unsent[pty]?.count == 2 })
    let all = s.unsent[pty] ?? []
    #expect(all.first?.text() == "geheim"); #expect(all.allSatisfy { $0.canSendAgain() }); #expect(s.unsent.count == 1)
    #expect(LostNote.text(all).hasPrefix(t("app.unsent"))); #expect(!LostNote.text(all).contains("geheim"))
    // Wer das Terminal vor sich hat, liest es dort und nicht auch noch unten
    #expect(s.notice == nil)
  }
  @Test func elsewhereTheLineBelowTellsWhichSession() async throws {
    let (s, pty) = try #require(away()); type("geheim", s, pty)
    #expect(await until { s.notice != nil }); let n = try #require(s.notice)
    #expect(n.error); #expect(n.text.hasPrefix(Self.title + ": ")); #expect(n.text.contains(t("app.unsent"))); #expect(!n.text.contains("geheim")); #expect(s.unsent[pty]?.count == 1)
  }
  /// Eine Antwort ohne Leitung bietet niemand noch einmal an, und die nächste angenommene räumt den Hinweis weg. Getippter Text bleibt stehen.
  @Test func aLostAnswerIsToldAndGoesWithTheNextOne() async throws {
    let (s, pty) = try #require(away()); s.watched[s.homes[pty] ?? ""] = 1; let c = s.console(pty)
    let ok = await s.client.attach(pty: pty, sink: Quiet(), resume: false).answer(data: Data("1".utf8)); #expect(!ok)
    #expect(await until { s.unsent[pty]?.count == 1 }); #expect(s.unsent[pty]?.first?.canSendAgain() == false); #expect(LostNote.text(s.unsent[pty] ?? []).hasPrefix(t("app.unsent")))
    type("geheim", s, pty); #expect(await until { s.unsent[pty]?.count == 2 }); c.onAnswered?(); #expect(s.unsent[pty]?.map { $0.text() } == ["geheim"])
  }
  @Test func sendingAgainNeedsAHandAndWorksOnce() async throws {
    let (s, pty) = try #require(away()); s.watched[s.homes[pty] ?? ""] = 1; type("noch da", s, pty)
    #expect(await until { s.unsent[pty] != nil }); let old = try #require(s.unsent[pty]?.first)
    try await Task.sleep(for: .seconds(1)); #expect(old.canSendAgain(), "von selbst geschickt")
    // Ohne Leitung kommt es als neue Meldung zurück
    s.sendAgain(pty); #expect(s.unsent[pty] == nil); #expect(await until { s.unsent[pty]?.count == 1 }); #expect(!old.canSendAgain())
    s.drop(unsent: pty); #expect(s.unsent[pty] == nil)
  }
  /// Nach einem Neustart des PCs läuft die Sitzung in einem neuen Terminal. Was für das alte gedacht war, bleibt bei ihr zu sehen.
  @Test func aNewTerminalKeepsTheOldNote() async throws {
    let (s, pty) = try #require(away()); type("verirrt", s, pty); #expect(await until { s.unsent[pty] != nil }); let id = try #require(s.homes[pty])
    #expect(s.notice != nil); s.notice = nil
    // Steht die Sitzung schon mit dem neuen Terminal da, zeigt sie es selbst, und unten steht nicht dasselbe noch einmal
    s.watched[id] = 1; type("wieder", s, pty); #expect(await until { s.unsent[pty]?.count == 2 }); #expect(s.notice == nil)
    #expect(s.strays(id, besides: "neu") == [pty]); #expect(s.strays(id, besides: pty).isEmpty); #expect(s.strays("andere", besides: nil).isEmpty)
  }
}
private final class Quiet: TermSink, @unchecked Sendable {
  func away() {}
  func reset() {}
  func resumed() {}
  func data(bytes: Data) {}
  func size(cols: UInt16, rows: UInt16, mine: Bool, by: String) {}
  func caughtUp() {}
  func ended(code: Int32) {}
}
