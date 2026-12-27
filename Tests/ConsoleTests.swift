import Foundation
import Testing
import WerkbankKern
@testable import Werkbank
@testable import WerkbankTerminal

/// Solange eine Ansicht das Terminal zeigt, bleibt es am PC angehängt
@MainActor struct ConsoleTests {
  private func until(_ ok: () -> Bool) async -> Bool {
    for _ in 0..<100 { if ok() { return true }; try? await Task.sleep(for: .milliseconds(50)) }
    return ok()
  }
  @Test func aRebuiltViewKeepsTheLine() async throws {
    let client = Client.demo(lang: "de", scene: "voll", cacheDir: NSTemporaryDirectory() + UUID().uuidString, watcher: Ear())
    let pty = try #require(client.sessions().first { $0.ptyId != nil && $0.state == .waitingPermission }?.ptyId), c = Console(pty: pty, client: client)
    // Die neue Ansicht kommt, dann geht die alte
    c.appear(); c.resize(cols: 60, rows: 30); c.appear(); c.disappear()
    #expect(await until { !c.model.sizedBy.isEmpty }, "die Szene hat eine fremde Größe")
    c.takeSize(); #expect(await until { c.model.sizedBy.isEmpty }, "das Terminal nimmt nichts mehr an")
    c.disappear(); c.disappear(); c.appear(); #expect(await until { c.model.hasContent })
  }
  /// Aus dem Verlauf geschrieben und nie angesehen: Hinge es für immer, parkte der PC die Sitzung nie
  @Test func writingFromTheHistoryLetsGoAgain() async throws {
    let client = Client.demo(lang: "de", scene: "voll", cacheDir: NSTemporaryDirectory() + UUID().uuidString, watcher: Ear())
    let pty = try #require(client.sessions().first { $0.ptyId != nil && $0.state == .done }?.ptyId), c = Console(pty: pty, client: client, linger: .milliseconds(300))
    c.send("weiter"); #expect(c.attached); #expect(await until { !c.attached }, "hängt noch"); #expect(c.idle != nil)
    c.send("noch etwas"); c.appear(); try await Task.sleep(for: .milliseconds(800)); #expect(c.attached, "hängt ab, obwohl jemand hinsieht"); c.disappear(); #expect(!c.attached)
  }
  /// Wer nach dem Tipp kurz in den Verlauf wechselt und zurück, stünde an einem neu angehängten Terminal wieder vor der alten Frage. Es bleibt darum, bis die Antwort da ist, und Dateipfade warten so lange.
  @Test func anAnswerOnItsWayKeepsTheTerminal() async throws {
    let client = Client.demo(lang: "de", scene: "voll", cacheDir: NSTemporaryDirectory() + UUID().uuidString, watcher: Ear())
    let pty = try #require(client.sessions().first { $0.ptyId != nil && $0.state == .waitingPermission }?.ptyId), c = Console(pty: pty, client: client); var said = 0; c.onAnswered = { said += 1 }
    c.appear(); c.resize(cols: 60, rows: 30); c.model.awaitsApproval = true; #expect(await until { c.model.hasContent }); try await Task.sleep(for: .milliseconds(500))
    // Ohne Ansicht hat die Frage niemand gelesen
    c.model.write("1"); #expect(c.model.answering == nil); c.model.onScreen(); #expect(await until { c.model.answerable && !c.model.lapsing })
    c.model.write("1"); #expect(c.model.answering == "1"); c.disappear(); #expect(c.attached, "hängt mitten in der Antwort ab"); c.appear(); #expect(c.model.answering == "1")
    c.disappear(); #expect(await until { c.model.answering == nil }); #expect(await until { !c.attached }, "hängt danach für immer"); #expect(said == 1)
  }
  /// Ging eine Antwort nicht hinaus, zählt die nächste erst auf ein frisches Bild. Das holt sich das Terminal selbst, auch wenn gar nichts abriss: Sonst bliebe es für immer gesperrt.
  @Test func aLostAnswerFetchesTheScreenAgain() async throws {
    let client = Client.demo(lang: "de", scene: "voll", cacheDir: NSTemporaryDirectory() + UUID().uuidString, watcher: Ear())
    // Diese Sitzung fragt nichts, darum nimmt der Kern keine Antwort an
    let pty = try #require(client.sessions().first { $0.ptyId != nil && $0.state == .done }?.ptyId), c = Console(pty: pty, client: client); var said = 0; c.onAnswered = { said += 1 }
    c.appear(); c.resize(cols: 60, rows: 30); c.model.awaitsApproval = true; #expect(await until { c.model.hasContent && c.model.current }); c.model.onScreen(); #expect(await until { c.model.answerable })
    let before = c.model.engine.take().turns; c.model.write("1"); #expect(c.model.answering == "1"); #expect(await until { c.model.answering == nil })
    #expect(await until { c.model.current }, "für immer gesperrt"); #expect(c.model.engine.take().turns > before, "frei, ohne das Bild neu zu holen"); #expect(said == 0 && c.attached); c.disappear(); #expect(!c.attached)
  }
  /// Nicht mehr freigegeben oder der PC neu gestartet: Das ist kein Ende, und kommt es wieder, geht es von selbst weiter
  @Test func whatIsAwayComesBack() async {
    let c = Console(pty: "p", client: Client.demo(lang: "de", scene: "voll", cacheDir: NSTemporaryDirectory() + UUID().uuidString, watcher: Ear())), s = c.sink()
    for back in [{ s.resumed() }, { s.reset() }, { s.ended(code: 0) }] { s.away(); #expect(await until { c.away }, "steht still, ohne es zu sagen"); #expect(c.model.exitCode == nil); back(); #expect(await until { !c.away }) }
  }
  /// Ein Programm, das eingefügte Zeilen sofort ausführt, solange `loose` gilt
  private final class Pipe: TerminalOutput {
    var got: [String] = [], asked: [String] = [], yes = false, loose = true, thinks = 50
    func write(_ text: String) { got.append(text) }; func answer(_ text: String) async -> Bool { true }; func resize(cols: Int, rows: Int) {}; func takeSize() {}; func open(link: String) {}; func attach(_ items: [NSItemProvider]) {}; func fontSizeChanged(_ points: Double) {}
    func paste(_ text: String, bracketed: Bool) { got.append(text) }
    func runsAtOnce(_ text: String) async -> Int { try? await Task.sleep(for: .milliseconds(50)); return loose ? text.count(where: { $0 == "\r" }) : 0 }
    func mayPaste(_ text: String, runs: Int) async -> Bool { asked.append(text); try? await Task.sleep(for: .milliseconds(thinks)); return yes }
  }
  /// Mehrere Zeilen gehen erst hinein, wenn jemand ja sagt, eine einzelne sofort
  @Test func severalLinesWaitForTheAnswer() async {
    let m = TerminalModel(), p = Pipe(); m.output = p; m.canWork = true
    m.insert("ls"); #expect(p.got == ["ls"] && p.asked.isEmpty)
    m.insert("eins\nzwei"); #expect(await until { p.asked == ["eins\rzwei"] }); try? await Task.sleep(for: .milliseconds(150)); #expect(p.got == ["ls"], "ging ohne Zustimmung hinein")
    p.yes = true; m.insert("eins\r\nzwei\n"); #expect(await until { p.got == ["ls", "eins\rzwei\r"] })
  }
  /// Wer gleich weitertippt, überholt das Eingefügte nicht. Die Rückfrage steht hier lang genug offen, dass das zweite Enter auch auf einem vollen Mac in sie fällt. Kommt die Rückfrage, galt das Getippte ihr und geht auch nach dem Ja nicht hinaus.
  @Test func whatIsTypedAfterAPasteStaysBehindIt() async {
    let m = TerminalModel(), p = Pipe(); m.output = p; m.canWork = true; p.loose = false
    m.insert("a\nb"); m.write("c"); m.insert("d\ne"); m.write("\r"); #expect(p.got.isEmpty, "überholt")
    #expect(await until { p.got.count == 4 }); #expect(p.got == ["a\rb", "c", "d\re", "\r"]); #expect(p.asked.isEmpty)
    p.got = []; p.loose = true; p.yes = true; p.thinks = 800; m.insert("a\nb"); m.write("\r"); #expect(await until { !p.asked.isEmpty }); m.write("\r")
    #expect(await until { !p.got.isEmpty }); try? await Task.sleep(for: .milliseconds(100)); #expect(p.got == ["a\rb"]); m.write("x"); #expect(p.got.last == "x", "bleibt gesperrt")
  }
  /// Der Titel nennt alle Zeilen, auch die eine, die auf Enter wartet. Geantwortet wird genau einmal.
  @Test func theQuestionCountsEveryLine() {
    var said: [Bool] = []; func ask(_ s: String, _ n: Int) -> Pasting { Pasting(text: s, runs: n) { said.append($0) } }
    #expect(ask("a\rb\rc", 2).lines == 3); #expect(ask("a\rb\r", 2).lines == 2); #expect(ask("a\r", 1).lines == 1); #expect(ask("a\rb", 1).lines == 2)
    let x = ask("a\r", 1); x.answer(true); x.answer(false); #expect(said == [true])
    #expect(t("app.pasteRunsTitle", ["n": 1]) != t("app.pasteRunsTitle", ["n": 3]))
  }
  @Test func onlyAFewScreensStay() {
    let ear = Ear(), s = Store(demo: true, client: Client.demo(lang: "de", scene: "voll", cacheDir: NSTemporaryDirectory() + UUID().uuidString, watcher: ear), ear: ear), seen = s.console("p0"); seen.appear()
    for i in 1..<30 { _ = s.console("p\(i)") }
    #expect(s.consoles.count <= 8); #expect(s.console("p0") === seen, "das sichtbare ist weg"); #expect(s.consoles["p29"] != nil && s.consoles["p1"] == nil); seen.disappear()
  }
  @Test func whatIsSeenOutlivesTheOldView() {
    let ear = Ear(), s = Store(demo: true, client: Client.demo(lang: "de", scene: "voll", cacheDir: NSTemporaryDirectory() + UUID().uuidString, watcher: ear), ear: ear), old = UUID(), new = UUID()
    s.sees(old, ptys: ["p1"], session: "a"); s.sees(new, ptys: ["p1"], session: "a"); s.sees(old)
    #expect(s.viewed.ptys == ["p1"] && s.viewed.session == "a")
    // Nebeneinander zählen beide Terminals, und als gesehen gilt, was zuletzt angesehen wurde
    s.sees(old, ptys: ["p2"], session: "b"); #expect(s.viewed.ptys == ["p1", "p2"] && s.viewed.session == "b")
    s.sees(old); s.sees(new); #expect(s.viewed.ptys.isEmpty && s.viewed.session.isEmpty)
  }
}
