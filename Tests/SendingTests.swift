import Foundation
import Testing
import WerkbankKern
@testable import Werkbank

/// Was abgeschickt wird, geht genau einmal hinaus, und nichts Angefangenes geht dabei verloren
@MainActor @Suite(.serialized) struct SendingTests {
  private func store(demo: Bool = true) -> Store { let ear = Ear(); return Store(demo: demo, client: Client.demo(lang: "de", scene: "voll", cacheDir: NSTemporaryDirectory() + UUID().uuidString, watcher: ear), ear: ear) }
  private func asleep(_ s: Store) throws -> Session { try #require(s.client.sessions().first { $0.live == nil && $0.ptyId == nil && s.rights($0.id).work }) }
  private func until(_ ok: () -> Bool) async -> Bool {
    for _ in 0..<100 { if ok() { return true }; try? await Task.sleep(for: .milliseconds(50)) }
    return ok()
  }

  @Test func tappingTwiceStartsOneAgent() async throws {
    let s = store(), x = try asleep(s), before = s.client.sessions().count; s.drafts[x.id] = "räum den Eingang auf"
    async let a = s.startAnew(x), b = s.startAnew(x), c = s.send(x)
    let new = await [a, b].compactMap { $0 }, woke = await c
    #expect(new.count + (woke ? 1 : 0) == 1, "geht mehr als einmal hinaus"); try await Task.sleep(for: .milliseconds(500))
    #expect(s.client.sessions().count == before + new.count); #expect(s.drafts[x.id] == nil && s.sending.isEmpty)
  }
  @Test func whatIsTypedWhileWakingStays() async throws {
    let s = store(), x = try asleep(s); s.drafts[x.id] = "erster Satz"
    let go = Task { await s.send(x) }
    #expect(await until { s.sending.contains(x.id) }); s.drafts[x.id]? += " \"C:\\Foto.jpg\" zweiter Satz"
    #expect(await go.value); #expect(s.drafts[x.id] == "\"C:\\Foto.jpg\" zweiter Satz")
  }
  /// Danach sagt nur noch der Stand, ob sie läuft. Bliebe das von hier Geweckte stehen, gingen Nachrichten in ein Terminal, das es nicht mehr gibt.
  @Test func wakingOnlyBridgesTheGap() async throws {
    let s = store(), x = try asleep(s); s.drafts[x.id] = "weiter"; #expect(await s.send(x)); #expect(s.pty(x) != nil || s.session(x.id)?.ptyId != nil)
    #expect(await until { s.session(x.id)?.ptyId != nil && s.woken.isEmpty }, "bleibt neben dem Stand stehen")
    let pty = try #require(s.session(x.id)?.ptyId); try await s.client.closeTerm(pty: pty)
    #expect(await until { s.session(x.id).map { s.pty($0) == nil } ?? false }, "gilt noch als wach")
  }
  /// iOS weckt die App auch bei gesperrtem Gerät. Dann liest sich nichts, und das darf nicht als leer gelten. Ein Verbot im Dateisystem meldet denselben Fehler wie die Sperre.
  @Test func aLockedDeviceLosesNoDrafts() throws {
    let file = Sealed.base.appending(path: "entwuerfe"), fm = FileManager.default; defer { try? fm.removeItem(at: file) }
    try Sealed.write(["a": "angefangen", "b": "alt"], to: "entwuerfe"); try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: file.path)
    let s = store(demo: false); #expect(s.drafts.isEmpty); s.drafts["b"] = "neu"; s.keep()
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path); s.recall(); #expect(s.drafts == ["a": "angefangen", "b": "neu"])
    s.keep(); #expect(store(demo: false).drafts == ["a": "angefangen", "b": "neu"])
    // Unleserlich für immer ist etwas anderes: Dann fängt die App leer an und sichert wieder
    try Data("kaputt".utf8).write(to: file); let t = store(demo: false); #expect(t.drafts.isEmpty); t.drafts["c"] = "x"; t.keep(); #expect(store(demo: false).drafts == ["c": "x"])
  }
}
