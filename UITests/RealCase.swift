import Network
import XCTest

/// Grundlage der Prüfungen gegen eine echte Werkbank hinter einem echten Proxy, beides auf diesem Mac. `bau/echt.sh` startet die Gegenstelle und reicht ihren Ordner
/// herein; ohne ihn wird übersprungen. Der Einladungslink steht nur in Dateien, die nur dieser Benutzer lesen kann: Er wird nie getippt, denn XCUITest schreibt
/// Getipptes ins Protokoll.
@MainActor class RealCase: AppCase {
  var dir: String { ProcessInfo.processInfo.environment["GEGENSTELLE"] ?? "" }
  override func setUp() async throws {
    try await super.setUp()
    try XCTSkipIf(dir.isEmpty, "braucht bau/echt.sh")
    app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_AT"]
  }
  /// Ein Befehl an die Gegenstelle, siehe werkbank-client-kern/probe/gegenstelle.mjs
  @discardableResult func ask(_ what: String) async throws -> String { try await Self.ask(dir, what) }
  /// Auch von daneben: Solange XCUITest tippt, steht der Hauptfaden
  nonisolated static func ask(_ dir: String, _ what: String) async throws -> String {
    let c = NWConnection(to: .unix(path: dir + "/steuer.sock"), using: .tcp); c.start(queue: .global()); defer { c.cancel() }
    let q = Data("GET /\(what.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!) HTTP/1.0\r\n\r\n".utf8)
    try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, any Error>) in c.send(content: q, completion: .contentProcessed { if let e = $0 { k.resume(throwing: e) } else { k.resume() } }) }
    var all = Data()
    while true {
      let (d, end) = try await withCheckedThrowingContinuation { (k: CheckedContinuation<(Data?, Bool), any Error>) in
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { d, _, end, e in if let e { k.resume(throwing: e) } else { k.resume(returning: (d, end)) } }
      }
      if let d { all += d }; if end { break }
    }
    let s = String(decoding: all, as: UTF8.self)
    return String(s[(s.range(of: "\r\n\r\n")?.upperBound ?? s.startIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
  }
  func until(_ what: @autoclosure () -> String, _ s: TimeInterval = 30, _ ok: () async throws -> Bool) async throws {
    let end = Date.now.addingTimeInterval(s)
    while try await !ok() { if Date.now > end { XCTFail("nicht eingetreten: \(what())"); return }; try await Task.sleep(for: .milliseconds(300)) }
  }
  /// Was die Tafel sagt. Der PC taugt als Zeuge nicht: Dort steht ein Handy eine Weile als „verbindet“ und dann als „offline“, auch während es arbeitet, denn es gibt selbst nichts frei.
  var connected: Bool { button("Verbindungen").value as? String == "1 gekoppelt, 1 gerade verbunden" }
  /// Offene Leitungen der App zum Proxy, gezählt vom Mac aus
  func lines() -> Int { (try? String(contentsOfFile: dir + "/leitungen", encoding: .utf8)).flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? -1 }
  func state() async throws -> [String: Any] { try JSONSerialization.jsonObject(with: Data(try await ask("stand").utf8)) as? [String: Any] ?? [:] }
  func typed(_ pty: String) async throws -> String { ((try await state()["getippt"] as? [String: Any])?[pty] as? [String: Any])?["text"] as? String ?? "" }
  func uploads() async throws -> Int { (try await state()["hochgeladen"] as? [Any])?.count ?? 0 }
  let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
  func allowFaceID() { let a = board.alerts.buttons.matching(NSPredicate(format: "label IN {'Erlauben', 'OK', 'Allow'}")).firstMatch; if a.waitForExistence(timeout: 2) { a.tap() } }
  /// Zeigt der App das richtige Gesicht, wenn sie gesperrt ist
  func unlock() async throws {
    guard some("Werkbank ist gesperrt").waitForExistence(timeout: 4) else { return }
    allowFaceID()
    for _ in 0..<5 where some("Werkbank ist gesperrt").exists { try wish("gesicht-richtig"); try await Task.sleep(for: .seconds(1.5)) }
  }
  /// Bricht eine Prüfung mitten im Abriss ab, soll nicht jede danach daran scheitern
  func begin() async throws { try await ask("start"); try await ask("verzoegern/0"); app.launch(); try await unlock(); see(row("Rechnungen als PDF"), 25); try await until("verbunden") { connected } }
  /// Über die Projekte zu einem Bereich von „laden“. Am iPad stehen sie immer in der Leiste.
  func open(_ area: String) { if !wide { button("Projekte").tap() }; let p = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'laden'")).firstMatch; see(p); p.tap(); let a = row(area); see(a); a.tap() }
  /// Was nur simctl kann, erledigt bau/echt.sh
  func wish(_ s: String) throws { try s.write(toFile: dir + "/wunsch", atomically: true, encoding: .utf8) }
  /// Öffnet eine neue Einladung wie ein angetippter Link
  func openLink(_ name: String) async throws {
    try await ask("link"); try wish(name); await confirmOpen()
  }
  func confirmOpen() async {
    let go = board.alerts.buttons.matching(NSPredicate(format: "label IN {'Öffnen', 'Open'}")).firstMatch
    if go.waitForExistence(timeout: 6) { go.tap() }
  }
  func enterCode(_ s: String) { let f = app.secureTextFields.firstMatch; see(f, 20); f.tap(); f.typeText(s); button("Zugangscode eintragen").tap() }
  func compareAndConfirm() async throws {
    see(button("Stimmt überein"), 30)
    let there = try await ask("ziffern"); XCTAssertEqual(there.count, 6)
    // VoiceOver liest die Ziffern einzeln vor, am Schild stehen sie in zwei Gruppen
    XCTAssertTrue(some(there.map(String.init).joined(separator: " ")).exists, "andere Ziffern als am PC")
    shot("kopplung-ziffern"); button("Stimmt überein").tap(); XCTAssertTrue(some("Warte auf Bestätigung").waitForExistence(timeout: 10)); shot("kopplung-warten")
    try await ask("ja"); see(row("Rechnungen als PDF"), 30); try await until("verbunden") { connected }
  }
}
