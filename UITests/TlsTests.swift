import XCTest

/// Der Proxy hinter TLS, wie ihn die App draußen vorfindet: `TLS=1 bau/echt.sh`. Die Zertifikate macht probe/tls.mjs im Kern für jeden Lauf neu, die Prüfstelle steht nur in diesem Simulator.
/// Die App weiß von alledem nichts, sie prüft wie beim echten Proxy gegen das, was das Gerät für vertrauenswürdig hält. Auch diese Prüfungen bauen aufeinander auf.
@MainActor final class TlsTests: RealCase {
  override func setUp() async throws { try await super.setUp(); try XCTSkipIf(ProcessInfo.processInfo.environment["TLS"] == nil, "braucht TLS=1 bau/echt.sh") }
  private func said(_ lang: String) -> XCUIElement { some(lang == "de" ? "Das Zertifikat von proxy.localhost" : "The certificate of proxy.localhost") }
  /// Abgelehnt, mit dem richtigen Grund und in beiden Sprachen; zu Ziffern oder Zugangscode kommt es nicht
  private func refused(_ kind: String, _ name: String) async throws {
    for lang in ["de", "en"] {
      app.launchArguments = ["-AppleLanguages", "(\(lang))", "-AppleLocale", lang == "de" ? "de_AT" : "en_GB"]
      app.launch(); see(button(lang == "de" ? "PC verbinden" : "Connect a PC")); try await openLink("tls-\(kind)")
      see(said(lang), 30); shot("tls-\(name)-\(lang)")
      XCTAssertTrue(said(lang).label.contains(lang == "de" ? "verbindet sich deshalb nicht" : "won’t connect"))
      XCTAssertFalse(button(lang == "de" ? "Stimmt überein" : "They match").exists); XCTAssertFalse(app.secureTextFields.firstMatch.exists)
      let there = try await ask("ziffern"); XCTAssertNotEqual(there.count, 6, "der PC zeigt Ziffern")
    }
  }

  /// Ein gültiges Zertifikat, dessen Prüfstelle das Gerät nicht kennt
  func test01UnknownAuthority() async throws { try await refused("gut", "stelle-unbekannt") }
  func test02ExpiredOrWrongName() async throws {
    try wish("stelle-eintragen"); try await Task.sleep(for: .seconds(2))
    try await refused("abgelaufen", "abgelaufen"); try await refused("falsch", "falscher-name"); try await refused("fremd", "andere-stelle")
  }
  /// Klartext spricht die App nur mit dem eigenen Gerät. Hier wartet unter einem anderen Namen ein Proxy ohne TLS, der jeden Klartext annähme: Die App versucht es mit TLS und gibt auf.
  func test03NoPlainTextToOthers() async throws {
    for form in ["klartext", "klartext-http"] {
      app.launch(); see(button("PC verbinden")); try await openLink(form); see(some("antwortet nicht"), 40); shot("tls-\(form)")
      XCTAssertFalse(button("Stimmt überein").exists); let there = try await ask("ziffern"); XCTAssertNotEqual(there.count, 6, "der PC zeigt Ziffern")
    }
  }
  /// Koppeln, im Terminal antworten, App beenden, neu starten: Die Leitung kommt wieder, und das Terminal geht weiter
  func test04PairWorkAndRestart() async throws {
    app.launch(); see(button("PC verbinden")); try await openLink("tls-gut"); try await compareAndConfirm(); shot("tls-gekoppelt")
    row("Rechnungen als PDF").tap(); see(some("Darf ich die Datei anlegen?"), 25); let yes = some("Antwort 1"); see(yes); yes.tapWhenRead()
    try await until("Antwort 1 am PC") { try await typed("t1").hasSuffix("1") }; shot("tls-terminal")
    app.terminate(); try await begin(); XCTAssertGreaterThan(lines(), 0)
    row("Rechnungen als PDF").tap(); see(some("Darf ich die Datei anlegen?"), 25); see(yes); yes.tapWhenRead(); try await until("Antwort nach dem Neustart am PC") { try await typed("t1").hasSuffix("11") }; shot("tls-nach-neustart")
  }
  /// Was im Betrieb wirklich vorkommt: Niemand hat das Zertifikat erneuert. Die Tafel sagt es, statt nur „nicht erreichbar“, und mit dem neuen geht es von selbst weiter.
  func test05CertificateExpiresLater() async throws {
    try await begin(); try wish("ablaufen"); try await Task.sleep(for: .seconds(1)); try await ask("kappen")
    see(said("de"), 60); shot("tls-abgelaufen-tafel"); XCTAssertTrue(row("Rechnungen als PDF").exists); XCTAssertFalse(connected)
    said("de").tap(); see(button("Trennen …")); see(said("de")); shot("tls-abgelaufen-verbindungen"); if button("Zurück").exists { button("Zurück").tap() }
    try wish("ablaufen"); try await until("mit neuem Zertifikat verbunden", 90) { connected }; XCTAssertTrue(said("de").waitForNonExistence(timeout: 10))
  }
}
