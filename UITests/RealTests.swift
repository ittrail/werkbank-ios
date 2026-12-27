import CoreImage.CIFilterBuiltins
import CryptoKit
import XCTest

/// Koppeln und Arbeiten mit einer echten Werkbank. Die Prüfungen bauen aufeinander auf, darum die Nummern.
@MainActor final class RealTests: RealCase {
  /// Der Link ohne Zugangscode: Die App fragt danach, nimmt einen falschen nicht hin und macht mit dem richtigen weiter
  func test01PairAndAskForTheCode() async throws {
    app.launch(); see(button("PC verbinden")); shot("kopplung-start")
    try await openLink("link-ohne-code")
    see(app.secureTextFields.firstMatch, 25); shot("kopplung-code-gefragt")
    enterCode("stimmt-nicht"); see(some("nimmt den Zugangscode nicht an"), 25); shot("kopplung-code-falsch")
    enterCode("Probe-Code-4711"); try await compareAndConfirm(); shot("kopplung-tafel")
  }
  func test02ReplyReachesThePC() async throws {
    try await begin(); row("Bestand zählen").tap()
    if button("Verlauf").waitForExistence(timeout: 5) { button("Verlauf").tap() }
    let f = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Nachricht an'")).firstMatch
    see(f); shot("verlauf"); f.tap(); f.typeText("zaehl die Schrauben auch"); button("Abschicken").tap()
    try await until("Text im Terminal am PC") { try await ask("stand").contains("zaehl die Schrauben auch") }
  }
  func test03FileFromThePC() async throws {
    try await begin(); open("Assets"); see(row("Notiz.txt"), 25); row("Notiz.txt").tap(); see(some("Text mit halbem Zeichen"), 20); shot("datei")
  }
  func test04SearchAsksThePC() async throws {
    try await begin(); button("Suchen").tap()
    let f = app.textFields.firstMatch; see(f, 20); f.tap(); f.typeText("schrauben"); see(some("schrauben auf Probe-PC"), 25); shot("suche")
  }
  func test05WebAppThroughTheTunnel() async throws {
    try await begin(); open("Apps"); see(row("Kassenprobe"), 25); row("Kassenprobe").tap(); see(app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS '3 von 3 Anfragen'")).firstMatch, 30); shot("web-app")
  }
  /// Eine Seite vom PC, die ohne Unterlass auf ihren eigenen Link klickt
  func test06PageCannotLeaveByItself() async throws {
    try await begin(); open("Assets"); see(row("Falle.html"), 25); row("Falle.html").tap()
    let way = app.webViews.links["Zur Anleitung"].firstMatch; see(way, 25)
    try await Task.sleep(for: .seconds(4)); XCTAssertEqual(app.state, .runningForeground); XCTAssertFalse(button("Hier bleiben").exists); shot("falle-ohne-tippen")
    way.tap(); see(button("Hier bleiben"), 5); see(some("https://example.org/")); shot("falle-gefragt")
    button("Hier bleiben").tap(); XCTAssertTrue(button("Hier bleiben").waitForNonExistence(timeout: 5))
    try await Task.sleep(for: .seconds(4)); XCTAssertFalse(button("Hier bleiben").exists); XCTAssertEqual(app.state, .runningForeground)
  }
  func test07SurvivesRestartAndCutLine() async throws {
    try await begin(); try await ask("kappen"); try await ask("fertig")
    // „Bestand zählen“ ist fertig und braucht einen: Das kommt nur an, wenn die Leitung wieder steht
    let done = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Bestand zählen' AND label CONTAINS 'fertig'")).firstMatch
    try await until("Meldung kommt nach dem Abriss an") { done.exists }; shot("nach-abriss")
  }
  func test08BackgroundHangsUpAndComesBack() async throws {
    try await begin(); XCUIDevice.shared.press(.home)
    try await until("legt im Hintergrund auf, offen: \(lines())", 60) { lines() == 0 }
    try await ask("schreib/Waehrend die App weg war")
    app.activate(); try await unlock(); try await until("nach der Rückkehr verbunden") { connected }
    XCTAssertGreaterThan(lines(), 0); row("Rechnungen als PDF").tap(); see(some("Waehrend die App weg war"), 20)
  }
  /// Kein Netz: Der Proxy ist weg. Die Tafel bleibt stehen und sagt es, und mit dem Netz kommt alles zurück.
  func test09NoNetwork() async throws {
    try await begin(); try await ask("stopp"); see(some("nicht erreichbar"), 60); XCTAssertTrue(row("Rechnungen als PDF").exists); shot("ohne-netz")
    app.terminate(); app.launch(); try await unlock(); see(row("Rechnungen als PDF"), 20); shot("ohne-netz-nach-neustart")
    try await ask("start"); try await until("wieder verbunden", 90) { connected }; XCTAssertTrue(some("nicht erreichbar").waitForNonExistence(timeout: 15))
  }
  func test10ChangedProxyCode() async throws {
    try await begin(); try await ask("code/Neuer-Code-0815")
    let hint = some("verlangt einen Zugangscode"); see(hint, 60); shot("code-geaendert"); hint.tap()
    enterCode("Neuer-Code-0815"); let on = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Verbunden'")).firstMatch
    XCTAssertTrue(on.waitForExistence(timeout: 30), "mit neuem Zugangscode nicht verbunden")
    XCTAssertTrue(app.secureTextFields.firstMatch.waitForNonExistence(timeout: 15))
  }
  func test11ShareFromPhotos() async throws {
    // Beim Verlassen schreibt die App, was das Teilen-Ziel zeigen darf
    try await begin(); XCUIDevice.shared.press(.home); try await Task.sleep(for: .seconds(2))
    let photos = XCUIApplication(bundleIdentifier: "com.apple.mobileslideshow"); photos.launch()
    for n in ["Fortfahren", "Continue", "Weiter", "Jetzt nicht", "Not Now"] where photos.buttons[n].waitForExistence(timeout: 1.5) { photos.buttons[n].tap() }
    // Nicht das erste Bild: Über der obersten Reihe liegt gern ein Tipp von Fotos selbst
    let first = photos.images.matching(identifier: "PXGGridLayout-Info").element(boundBy: 4); see(first, 20)
    let share = photos.buttons.matching(NSPredicate(format: "label IN {'Teilen', 'Share'}")).firstMatch
    // Solange Fotos noch lädt, verpufft der erste Tipp
    for _ in 0..<4 where !share.waitForExistence(timeout: 4) { first.tap() }
    see(share); share.tap()
    let target = photos.descendants(matching: .any).matching(NSPredicate(format: "label == 'Werkbank' AND (elementType == 75 OR elementType == 9)")).firstMatch; see(target, 20); target.tap()
    let place = photos.buttons.matching(NSPredicate(format: "label CONTAINS 'laden'")).firstMatch
    // Ist die App gesperrt, zeigt auch das Teilen-Ziel Projektnamen erst nach dem Gesicht
    for _ in 0..<6 where !place.waitForExistence(timeout: 2.5) { shot("teilen-gesperrt"); try wish("gesicht-richtig") }
    see(place, 5); shot("teilen"); place.tap()
    photos.buttons["Übergeben"].firstMatch.tap(); XCTAssertTrue(place.waitForNonExistence(timeout: 20))
    app.activate(); try await unlock(); try await until("Foto ist am PC") { try await uploads() > 0 }
  }
  /// Mit eingerichtetem Gesicht ist die App von selbst gesperrt, denn die Verbindung darf „Arbeiten“
  func test12LockedWithFaceID() async throws {
    app.launch(); see(some("Werkbank ist gesperrt"), 15); allowFaceID()
    XCTAssertFalse(row("Rechnungen als PDF").exists, "gesperrt, aber für VoiceOver lesbar")
    try await Task.sleep(for: .seconds(2)); try wish("gesicht-fremd"); try await Task.sleep(for: .seconds(2))
    let no = board.buttons.matching(NSPredicate(format: "label IN {'Abbrechen', 'Cancel'}")).firstMatch; if no.waitForExistence(timeout: 5) { no.tap() }
    see(button("Entsperren"), 10); shot("gesperrt"); XCTAssertFalse(row("Rechnungen als PDF").exists)
    // Mit einer Tastatur ließe sich sonst blind ein Agent starten oder in ein Terminal schreiben
    app.typeKey("n", modifierFlags: [.command, .shift]); app.typeKey("k", modifierFlags: .command); app.typeKey("j", modifierFlags: [.command, .shift]); try await Task.sleep(for: .seconds(1))
    button("Entsperren").tap(); try await Task.sleep(for: .seconds(2)); try wish("gesicht-richtig"); see(row("Rechnungen als PDF"), 15)
    try await Task.sleep(for: .seconds(1)); XCTAssertFalse(button("Starten").exists || app.textFields.firstMatch.exists, "ein Kürzel hat unter der Sperre gewirkt")
  }
  /// Die Einladung ist älter als der Zugangscode: Im Link steht noch der alte, eingetippt wird der neue. Der zweite Link kommt, während das Blatt schon offen ist.
  func test14OutdatedCodeInTheLink() async throws {
    // Ein neuer Code am PC macht die offene Einladung ungültig, darum trägt hier ein gültiger Link einen Code von früher
    try await ask("code/Noch-ein-Code-4712"); try await ask("link")
    let old = Data("laengst-geaendert".utf8), part = (Data([UInt8(old.count)]) + SHA256.hash(data: old).prefix(4) + old).base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    let good = try String(contentsOfFile: dir + "/link-ohne-code", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), stale = dir + "/link-veraltet"
    XCTAssertTrue(FileManager.default.createFile(atPath: stale, contents: Data("\(good)~\(part)".utf8), attributes: [.posixPermissions: 0o600]))
    app.launch(); see(button("PC verbinden")); button("PC verbinden").tap(); try wish("link-veraltet"); await confirmOpen()
    see(app.secureTextFields.firstMatch, 30); enterCode("Noch-ein-Code-4712"); try await compareAndConfirm(); try await removedAtThePC()
  }
  func test13RemovedAtThePC() async throws {
    try await begin(); try await removedAtThePC(); shot("getrennt")
  }
  /// Kann der PC die Trennung beweisen, ist hier sofort alles weg. Sonst behauptet es nur der Proxy: Dann bleibt der PC stehen, die App sagt es, und getrennt wird von Hand.
  private func removedAtThePC() async throws {
    try await ask("trennen"); let said = some("Laut Proxy getrennt")
    for _ in 0..<30 where !said.exists && row("Rechnungen als PDF").exists { try await Task.sleep(for: .seconds(1)) }
    if said.exists {
      XCTAssertTrue(row("Rechnungen als PDF").exists, "schon gelöscht, obwohl nichts bewiesen ist"); shot("laut-proxy-tafel"); said.tap()
      see(some("kann es aber nicht belegen")); shot("laut-proxy-verbindungen"); let cut = button("Trennen …"); see(cut); bring(cut); cut.tap()
      see(app.alerts.firstMatch); app.alerts.buttons["Jetzt trennen"].tap(); XCTAssertTrue(cut.waitForNonExistence(timeout: 10)); if button("Zurück").exists { button("Zurück").tap() }
    }
    XCTAssertTrue(row("Rechnungen als PDF").waitForNonExistence(timeout: 30)); see(button("PC verbinden"))
  }
  /// Der ganze Link mit Zugangscode, so lang wie im echten Leben, als QR-Bild wie am Desktop. Gelesen wird er aus dem Bild, dann koppelt die App damit, ohne nach dem Code zu fragen.
  func test15PairFromTheQRCode() async throws {
    try await ask("link"); let link = try String(contentsOfFile: dir + "/link", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    XCTAssertGreaterThan(link.count, 140); let read = try XCTUnwrap(Self.read(Self.code(link)), "QR-Code nicht lesbar"); XCTAssertTrue(read == link, "anders gelesen als geschrieben")
    app.launch(); see(button("PC verbinden")); try await openLink("link")
    see(button("Stimmt überein"), 30); XCTAssertFalse(app.secureTextFields.firstMatch.exists); try await compareAndConfirm()
  }
  /// Freigeben mit einem Tipp, schreiben, Abriss mitten in der Arbeit, zum Verlauf und zurück: Der Bildschirm bleibt, und was am PC inzwischen kam, steht darunter
  func test16TerminalAnswersTypesAndSurvivesTheCut() async throws {
    try await begin(); row("Rechnungen als PDF").tap()
    let asked = some("Darf ich die Datei anlegen?"); see(asked, 25); shot("terminal")
    let yes = some("Antwort 1"); see(yes); yes.tapWhenRead(); try await until("Antwort 1 am PC") { try await typed("t1").hasSuffix("1") }
    let keys = some("Tastatur zeigen"); see(keys); keys.tap(); see(app.keyboards.firstMatch); try await free(); app.typeText("ls lager\n")
    try await until("Getipptes am PC") { try await typed("t1").contains("ls lager\r") }; shot("terminal-getippt")
    try await ask("kappen"); try await ask("schreib/Nach dem Abriss geschrieben"); see(some("Nach dem Abriss geschrieben"), 40); XCTAssertTrue(asked.exists, "der Bildschirm von vorher ist weg")
    try await free(); app.typeText("weiter\n"); try await until("nach dem Abriss getippt") { try await typed("t1").contains("weiter\r") }; shot("terminal-nach-abriss")
    button("Verlauf").tap(); try await ask("schreib/Waehrend des Lesens"); try await Task.sleep(for: .seconds(1)); button("Terminal").tap()
    see(some("Waehrend des Lesens"), 20); XCTAssertTrue(asked.exists, "der Bildschirm von vorher ist weg")
  }
  func test17UploadFromTheApp() async throws {
    try await begin(); let before = try await uploads(); open("Assets")
    let add = button("Datei ablegen"); see(add, 20); add.tap(); see(some("Aus Fotos")); some("Aus Fotos").tap()
    let photo = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch; see(photo, 25); photo.tap()
    let done = app.buttons.matching(NSPredicate(format: "label IN {'Hinzufügen', 'Add', 'Fertig', 'Done'}")).firstMatch; see(done); shot("foto-waehlen"); done.tap()
    try await until("Foto ist am PC") { try await uploads() > before }; shot("foto-hochgeladen")
  }
  /// Was ohne Leitung getippt wurde, geht nie von selbst hinaus, steht aber als Meldung am Terminal
  func test18TypedWithoutALineIsToldAndSentAgainByHand() async throws {
    try await begin(); try await openStock("fertig", says: "fertig"); see(button("Terminal"), 25); button("Terminal").tap(); see(some("Zeile um Zeile"), 25)
    let keys = some("Tastatur zeigen"); see(keys); keys.tap(); see(app.keyboards.firstMatch); let before = try await typed("t2")
    // Merkt die App den Abriss, sperrt sie das Terminal, und nichts geht verloren. Verloren geht, was man in eine tote Leitung tippt.
    try wish("einfrieren"); try await Task.sleep(for: .seconds(1)); app.typeText("verirrt")
    let told = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'ging nicht hinaus' OR label CONTAINS 'dabei abgerissen'")).firstMatch
    see(told, 40); shot("nicht-gesendet"); XCTAssertGreaterThanOrEqual(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Bestand zählen,'")).firstMatch.frame.minY, 20, "der Kopf steckt in der Statusleiste"); let again = button("Noch einmal senden"); XCTAssertFalse(again.exists, "ohne Leitung bietet sie es nicht an")
    try wish("auftauen"); see(again, 60); shot("noch-einmal"); try await Task.sleep(for: .seconds(3))
    // Geht inzwischen eine Freigabe auf, gäbe der Knopf womöglich die Antwort. Er kommt erst wieder, wenn sie beantwortet ist
    try await ask("frage"); see(some("sobald die Frage im Terminal beantwortet ist"), 20); XCTAssertFalse(again.exists, "der Knopf steht bei offener Frage da"); shot("noch-einmal-gesperrt"); try await ask("fertig"); see(again, 20)
    // Wer nachsehen soll, ob es ankam, muss das Terminal darunter noch lesen können, auch mit der größten Schrift
    let key = some("Esc"); see(key); XCTAssertGreaterThan(key.frame.minY - again.frame.maxY, 120, "die Meldung lässt dem Terminal keinen Platz")
    // Beim Auftauen holt der PC noch, was in seinem Eingang lag. Mehr als einmal darf es ohne den Knopf nicht dort stehen.
    let there = try await typed("t2"); XCTAssertTrue(there == before || there == before + "verirrt", "von selbst geschickt")
    again.tap(); try await until("nach dem Knopf am PC") { try await typed("t2") == there + "verirrt" }; XCTAssertTrue(told.waitForNonExistence(timeout: 5))
  }
  /// Bei offener Freigabe kommt aus dem Verlauf nichts am PC an, auch kein Enter
  func test20HistoryNeverAnswersTheQuestion() async throws {
    try await begin(); let before = try await typed("t1"); row("Rechnungen als PDF").tap(); see(button("Verlauf"), 25); button("Verlauf").tap()
    let f = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Nachricht an'")).firstMatch; see(f); f.tap(); f.typeText("nein, warte"); see(some("sobald die Frage im Terminal beantwortet ist"))
    app.typeKey(.return, modifierFlags: []); XCTAssertFalse(button("Abschicken").isEnabled); try await still("t1", before)
  }
  /// Die Freigabe geht auf, während der Auftrag schon unterwegs ist: Die App weiß noch nichts davon, der PC sieht vor dem Einfügen nach. Bestätigt wird nichts, und die App sagt, was war.
  func test21QuestionOpensWhileThePromptIsOnItsWay() async throws {
    let f = try await history(); let before = try await typed("t2"); f.typeText("zaehl die Muttern"); see(button("Abschicken")); try await ask("frage-still"); button("Abschicken").tap()
    see(some("nichts eingefügt und nichts abgeschickt"), 25); shot("auftrag-frage-offen"); try await still("t2", before)
    // Erst nach der Antwort geht er von Hand hinaus, und dann genau einmal
    try await ask("frage"); see(some("sobald die Frage im Terminal beantwortet ist"), 20); XCTAssertFalse(button("Noch einmal senden").exists); try await ask("fertig")
    let again = button("Noch einmal senden"); see(again, 20); again.tap(); try await until("nach der Antwort am PC") { try await typed("t2") != before }; try await Task.sleep(for: .seconds(2)); let now = try await typed("t2")
    XCTAssertEqual(now.dropFirst(before.count).components(separatedBy: "zaehl die Muttern").count, 2, "nicht genau einmal angekommen"); XCTAssertTrue(some("nichts abgeschickt").waitForNonExistence(timeout: 5))
  }
  /// Dasselbe eine Spur später: Der Text steht schon in der Eingabezeile, nur das Enter fehlt noch. Es bleibt weg, und noch einmal schicken lässt sich das nicht, sonst stünde er doppelt da.
  func test22QuestionOpensBetweenTextAndEnter() async throws {
    let f = try await history(); let before = try await typed("t2"); f.typeText("zaehl die Naegel"); see(button("Abschicken")); try await ask("frage-mitten"); button("Abschicken").tap()
    see(some("ist aber nicht abgeschickt"), 25); shot("auftrag-ohne-enter"); try await Task.sleep(for: .seconds(2)); let now = try await typed("t2").dropFirst(before.count)
    XCTAssertTrue(now.contains("zaehl die Naegel")); XCTAssertFalse(now.contains("\r"), "das Enter hat die Freigabe bestätigt"); XCTAssertFalse(button("Noch einmal senden").exists)
    try await ask("fertig"); try await Task.sleep(for: .seconds(2)); XCTAssertFalse(button("Noch einmal senden").exists)
  }
  /// Zehn Sekunden ohne Netz, während eine Web-App offen ist: Ein Neuladen sagt, dass nichts kommt, und danach kommt dieselbe Seite von selbst wieder, samt ihren Anfragen
  func test23WebAppAfterTenSecondsWithoutNet() async throws {
    try await begin(); open("Apps"); see(row("Kassenprobe"), 25); row("Kassenprobe").tap()
    let all = app.webViews.staticTexts.matching(NSPredicate(format: "label CONTAINS '3 von 3 Anfragen'")).firstMatch; see(all, 30)
    try await ask("stopp"); try await Task.sleep(for: .seconds(10)); button("Neu laden").tap(); let again = button("Nochmal laden"); see(again, 40); shot("web-app-ohne-netz"); XCTAssertTrue(all.waitForNonExistence(timeout: 5), "die alte Seite ist hinter dem Hinweis noch vorzulesen")
    try await ask("start"); see(all, 90); shot("web-app-wieder-da"); XCTAssertFalse(again.exists)
    // Bleibt der Tunnel offen, geht auch die nächste Anfrage
    button("Neu laden").tap(); try await Task.sleep(for: .seconds(2)); see(all, 30)
  }
  /// Der PC nimmt das Projekt weg und gibt es zurück, während man im Terminal schreibt: Die App sagt es, nichts geht still verloren, und danach geht es ohne Zutun weiter
  func test24ShareTakenAndGivenBack() async throws {
    try await begin(); row("Rechnungen als PDF").tap(); if button("Terminal").waitForExistence(timeout: 5) { button("Terminal").tap() }
    let keys = some("Tastatur zeigen"); see(keys, 25); keys.tap(); see(app.keyboards.firstMatch); app.typeText("vorher\n"); try await until("vorher getippt") { try await typed("t1").contains("vorher\r") }
    try await ask("entziehen"); let told = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'nicht für dich freigegeben'")).firstMatch
    see(told, 20); XCTAssertFalse(app.keyboards.firstMatch.exists, "die Tastatur steht da und tut nichts"); shot("freigabe-weg")
    try await ask("freigeben"); XCTAssertTrue(told.waitForNonExistence(timeout: 30), "sagt noch, es sei weg"); see(keys, 20); keys.tap(); see(app.keyboards.firstMatch); try await free(); app.typeText("nachher\n")
    try await until("nachher getippt") { try await typed("t1").contains("nachher\r") }; shot("freigabe-wieder-da")
    if !wide { app.buttons["Zurück"].firstMatch.tap() }; open("Apps"); see(row("Kassenprobe"), 25); try await ask("entziehen")
    see(some("zeigt dir dieses Projekt nicht mehr"), 20); see(some("nicht für dich freigegeben")); shot("projekt-entzogen"); try await ask("freigeben"); see(row("Kassenprobe"), 30)
  }
  /// Zwei Freigaben hintereinander, und das Netz braucht hin und zurück dreieinhalb Sekunden: Am PC steht die zweite Frage schon da, hier noch die erste. Der PC schreibt mit, welche Taste welche Frage traf.
  func test26NoAnswerToAnUnseenQuestion() async throws {
    try await begin(); try await openStock("zwei-fragen", says: "Freigabe"); see(some("Frage 1 von 2"), 25); let one = answer("1"); see(one)
    some("Tastatur zeigen").tap(); see(app.keyboards.firstMatch); try await ask("verzoegern/1700"); try await Task.sleep(for: .seconds(1))
    let at = one.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)); at.tap(); at.tap(); at.tap(); XCTAssertFalse(one.isEnabled); app.typeText("1 weiter so\n")
    shot("antwort-unterwegs"); see(some("Das Getippte ging nicht hinaus. Warte kurz und tipp es dann noch einmal."), 5)
    let hits = { try await self.ask("antworten") }; try await until("die erste Antwort kommt an") { try await hits() != "noch keine" }
    try await until("wieder frei", 40) { one.isEnabled }; XCTAssertTrue(some("Frage 2 von 2").exists, "frei, bevor die neue Frage zu sehen ist"); shot("antwort-naechste-frage")
    let first = try await hits(); XCTAssertEqual(first, "Frage 1: \"1\"", "gesperrt Getipptes kam doch an")
    answer("2").tapWhenRead(); try await until("die zweite Antwort kommt an") { try await hits() == "Frage 1: \"1\", Frage 2: \"2\"" }; try await until("nichts mehr offen", 40) { !one.exists }; try await ask("verzoegern/0")
  }
  /// Die Leitung reißt nur ganz kurz, gerade als der PC die Antwort schon hat. Sie steht gleich wieder, hier ist aber noch die erste Frage zu sehen und am PC schon die zweite. Wer weitertippt, darf sie nicht treffen.
  func test28AShortBreakUnderAnAnswer() async throws {
    try await begin(); try await openStock("zwei-fragen", says: "Freigabe"); see(some("Frage 1 von 2"), 25); let one = answer("1"); see(one); try await ask("verzoegern/600"); one.tapWhenRead()
    let hits = { try await self.ask("antworten") }; try await until("die erste Antwort kommt an") { try await hits() != "noch keine" }; try await ask("kappen")
    let at = place(one), second = some("Frage 2 von 2"), end = Date.now.addingTimeInterval(60); var taps = 0
    while !second.exists, Date.now < end { if one.exists { at.tap(); taps += 1 } }
    see(second); let first = try await hits(); XCTAssertGreaterThan(taps, 2); XCTAssertEqual(first, "Frage 1: \"1\"", "ein Tipp auf das alte Bild hat die zweite Frage getroffen"); shot("antwort-kurzer-abriss")
    answer("2").tapWhenRead(); try await until("die zweite Antwort kommt an") { try await hits() == "Frage 1: \"1\", Frage 2: \"2\"" }; try await ask("verzoegern/0")
  }
  /// Dasselbe, ohne dass vorher jemand geantwortet hat: Während es abriss, ging es am PC weiter. Was hier noch dasteht, lässt sich nicht mehr beantworten.
  func test29AShortBreakBeforeAnAnswer() async throws {
    try await begin(); row("Rechnungen als PDF").tap(); if button("Terminal").waitForExistence(timeout: 5) { button("Terminal").tap() }
    let one = answer("1"); see(one); try await free(); try await ask("verzoegern/600"); let before = try await typed("t1"); try await ask("kappen"); try await ask("schreib/Inzwischen etwas anderes")
    let at = place(one), new = some("Inzwischen etwas anderes"), end = Date.now.addingTimeInterval(60); while !new.exists, Date.now < end { if one.exists { at.tap() } }
    see(new); let after = try await typed("t1"); XCTAssertEqual(after, before, "ein Tipp auf das alte Bild ging hinaus"); try await ask("verzoegern/0"); try await free(); one.tap(); try await until("danach geht es wieder") { try await typed("t1") == before + "1" }
  }
  /// Die Leitung reißt zwischen Tipp und Quittung. Von selbst geht nichts noch einmal hinaus, die App sagt es, und sobald das Bild wieder stimmt, lässt sich antworten.
  func test27TheLineBreaksUnderAnAnswer() async throws {
    try await begin(); try await openStock("zwei-fragen", says: "Freigabe"); see(some("Frage 1 von 2"), 25); let one = answer("1"); see(one)
    try await ask("verzoegern/3000"); one.tapWhenRead(); try await ask("stopp"); let away = some("Sobald der PC wieder da ist"); see(away, 20); XCTAssertFalse(one.exists, "bietet an, was gerade nicht geht"); shot("antwort-abgerissen")
    let told = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'dabei abgerissen' OR label CONTAINS 'ging nicht hinaus'")).firstMatch; see(told); XCTAssertFalse(button("Noch einmal senden").exists)
    try await ask("verzoegern/0"); let then = try await ask("antworten")
    try await ask("start"); try await until("wieder frei", 60) { one.exists && one.isEnabled }; XCTAssertFalse(away.exists); try await Task.sleep(for: .seconds(4))
    let still = try await ask("antworten"); XCTAssertEqual(still, then, "von selbst noch einmal geschickt"); XCTAssertTrue(told.exists, "der Hinweis ist weg, bevor ihn jemand lesen konnte"); shot("antwort-wieder-frei")
    XCTAssertTrue(some(then == "noch keine" ? "Frage 1 von 2" : "Frage 2 von 2").exists)
    // Die nächste Antwort kommt an und räumt den Hinweis weg
    one.tapWhenRead(); try await until("die Antwort kommt an") { try await self.ask("antworten") != then }; XCTAssertTrue(told.waitForNonExistence(timeout: 20))
  }
  /// In dieser Sitzung bleibt die Frage immer offen. Das nächste Enter zählt erst, wenn die vorige Antwort quittiert ist und die Frage lange genug dastand.
  private func free() async throws { let one = answer("1"); try await until("wieder frei", 40) { one.exists && one.isEnabled }; try await Task.sleep(for: .seconds(1)) }
  /// Die Stelle am Schirm, unabhängig von der Taste: Reißt die Leitung, ist sie zwischen Nachsehen und Tippen manchmal weg, und das zählte sonst als Fehler
  private func place(_ e: XCUIElement) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: e.frame.midX, dy: e.frame.midY)) }
  private func answer(_ n: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: "answer.\(n)").firstMatch }
  /// Mit der Meldung rückt die Zeile an eine andere Stelle. Getippt wird erst, wenn sie dort liegt
  private func openStock(_ wish: String, says: String) async throws {
    try await ask(wish); let r = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Bestand zählen' AND label CONTAINS %@", says)).firstMatch; see(r, 25); try await Task.sleep(for: .seconds(1)); r.tap()
    see(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Bestand zählen,'")).firstMatch, 15)
  }
  private func history() async throws -> XCUIElement {
    try await begin(); try await openStock("fertig", says: "fertig"); see(button("Verlauf"), 25); button("Verlauf").tap()
    let f = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Nachricht an'")).firstMatch; see(f); f.tap(); return f
  }
  /// Mehrere Zeilen in einer Eingabezeile, die jede sofort ausführt, wie die PowerShell: Erst fragt die App, dann kommen sie in der richtigen Reihenfolge an. Verlangt sie Einfügeklammern, wartet dort alles auf Enter, und niemand wird gefragt.
  func test30SeveralLinesAskFirstAndArriveInOrder() async throws {
    try await begin(); row("Rechnungen als PDF").tap(); see(some("Darf ich die Datei anlegen?"), 25); let keys = some("Tastatur zeigen"); see(keys); keys.tap(); see(app.keyboards.firstMatch); try await free()
    let before = try await typed("t1"), asked = text("3 Zeilen einfügen?")
    // Die Tastatur für ⌘V steckt der Simulator dafür erst an, und die ersten Millisekunden gehört sie manchmal noch dem Startbildschirm. Kam in der App gar nichts an, noch einmal.
    func paste(_ came: () async throws -> Bool) async throws {
      UIPasteboard.general.string = "echo eins\necho zwei\necho drei"; let may = NSPredicate(format: "label IN {'Einsetzen erlauben', 'Allow Paste'}")
      for _ in 0..<4 {
        app.typeKey("v", modifierFlags: .command); for a in [board, app] { let b = a.buttons.matching(may).firstMatch; if b.waitForExistence(timeout: 1) { b.tap(); break } }
        for _ in 0..<10 { if try await came() { return }; try await Task.sleep(for: .milliseconds(300)) }
      }
    }
    try await ask("schreib/\u{1B}[?2004l"); try await paste { asked.exists }; see(asked); XCTAssertTrue(some("Nur die letzte wartet auf Enter").exists); shot("einfuegen-fragt"); button("Abbrechen").tap(); XCTAssertTrue(asked.waitForNonExistence(timeout: 5)); try await still("t1", before)
    try await paste { asked.exists }; see(asked); button("Einfügen").tap(); try await until("drei Zeilen der Reihe nach") { try await typed("t1") == before + "echo eins\recho zwei\recho drei" }; see(app.keyboards.firstMatch); shot("eingefuegt")
    try await ask("schreib/\u{1B}[?2004h"); let so = try await typed("t1"); try await paste { try await typed("t1") != so }; try await until("mit Klammern, ohne Frage") { try await typed("t1") == before + "echo eins\recho zwei\recho drei\u{1B}[200~echo eins\recho zwei\recho drei\u{1B}[201~" }; XCTAssertFalse(asked.exists)
  }
  /// Zwei Terminals nebeneinander, in beiden ist eine Freigabe offen. Am PC lässt sich ablesen, wo jede Taste ankam.
  func test19TwoHalvesNeverMixUp() async throws {
    try XCTSkipUnless(wide, "nebeneinander gibt es nur am iPad")
    try await begin(); try await openStock("frage", says: "Freigabe"); see(some("Darf ich den Bestand überschreiben?"), 25)
    row("Rechnungen als PDF").tap(); see(some("Darf ich die Datei anlegen?"), 25); app.typeKey("e", modifierFlags: [.command, .shift]); try await until("zwei offene Freigaben") { answers().count == 2 }; shot("zwei-freigaben")
    let mid = app.windows.firstMatch.frame.midX, one = try await typed("t1"), two = try await typed("t2")
    // Rechts fragt „Rechnungen als PDF“ (t1), links „Bestand zählen“ (t2)
    answers().first { $0.frame.midX < mid }!.tapWhenRead(); try await until("links kommt an") { try await typed("t2") != two }; let left = try await typed("t2"); try await still("t1", one)
    answers().first { $0.frame.midX > mid }!.tapWhenRead(); try await until("rechts kommt an") { try await typed("t1") != one }; let right = try await typed("t1"); try await still("t2", left)
    let keys = { self.app.buttons.matching(NSPredicate(format: "label == 'Tastatur zeigen'")).allElementsBoundByIndex }
    keys().first { $0.frame.midX > mid }?.tap(); try await Task.sleep(for: .seconds(1)); app.typeKey("z", modifierFlags: []); try await until("rechts getippt") { try await typed("t1") == right + "z" }; try await still("t2", left)
    app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Bestand zählen,'")).firstMatch.tap(); try await Task.sleep(for: .seconds(1)); app.typeKey("y", modifierFlags: []); try await still("t1", right + "z"); try await still("t2", left)
  }
  private func answers() -> [XCUIElement] { app.descendants(matching: .any).matching(identifier: "answer.1").allElementsBoundByIndex.filter(\.isHittable) }
  private func still(_ pty: String, _ was: String, line: UInt = #line) async throws { try await Task.sleep(for: .seconds(2)); let now = try await typed(pty); XCTAssertEqual(now, was, "in \(pty) kam etwas an, das dort nicht hingehört", line: line) }
  /// Wie `qrImage` am Desktop: Fehlerkorrektur M, vier helle Module Rand, ein Modul 4 px. Dazu leicht verdreht, verkleinert und weich, wie ein Foto aus der Hand
  static func code(_ s: String) -> CIImage {
    let f = CIFilter.qrCodeGenerator(); f.message = Data(s.utf8); f.correctionLevel = "M"
    let i = f.outputImage!, room = i.extent.insetBy(dx: -4, dy: -4), page = CIImage(color: .white).cropped(to: room.insetBy(dx: -30, dy: -30))
    return i.composited(over: page).samplingNearest().transformed(by: .init(scaleX: 4, y: 4)).transformed(by: .init(rotationAngle: 0.12)).transformed(by: .init(scaleX: 0.8, y: 0.8)).clampedToExtent()
      .applyingGaussianBlur(sigma: 0.7).cropped(to: page.extent.applying(.init(scaleX: 3.2, y: 3.2)))
  }
  static func read(_ i: CIImage) -> String? {
    let d = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
    return d?.features(in: i).compactMap { ($0 as? CIQRCodeFeature)?.messageString }.first
  }
  /// Werkbank am PC geht aus und kommt mit neuen Terminals wieder, während man tippt: Was nicht ankam, sagt die App, und von selbst geht es nirgends hinein
  /// Kommt als Letztes: Danach hat jede Sitzung ein anderes Terminal, und keine fragt mehr etwas
  func test31TypingWhileThePCRestarts() async throws {
    try await begin(); try await openStock("fertig", says: "fertig"); see(button("Terminal"), 25); button("Terminal").tap(); let keys = some("Tastatur zeigen"); see(keys); keys.tap(); see(app.keyboards.firstMatch)
    // Mitten im Satz geht der PC aus: Der Anfang kommt noch an, der Rest nicht
    let dir = dir, back = Task.detached { try await Task.sleep(for: .seconds(1)); return try await RealCase.ask(dir, "neustart/8") }; app.typeText(String(repeating: "verirrt ", count: 12)); shot("neustart-getippt")
    let told = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'ging nicht hinaus' OR label CONTAINS 'dabei abgerissen'")).firstMatch; see(told, 30)
    let done = try await back.value; XCTAssertTrue(done.contains("t2-1"), done); see(button("Terminal"), 60); try await Task.sleep(for: .seconds(5))
    // Die Sitzung hat jetzt ein anderes Terminal. Was für das alte gedacht war, ist noch zu lesen, aber nicht mehr zu schicken
    XCTAssertTrue(told.exists, "mit dem alten Terminal ist auch die Meldung weg"); XCTAssertFalse(button("Noch einmal senden").exists); button("Text zeigen").tap(); see(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'verirrt'")).firstMatch); shot("neustart-danach")
    let new = try await typed("t2-1"); XCTAssertEqual(new, "", "Getipptes ging ungefragt in das neue Terminal")
    // Mit dem neuen Terminal geht es weiter
    if button("Terminal").waitForExistence(timeout: 20) { button("Terminal").tap() }; see(some("Neu gestartet"), 30); see(keys, 20); keys.tap(); see(app.keyboards.firstMatch); app.typeText("weiter\n"); try await until("im neuen Terminal getippt") { try await typed("t2-1").contains("weiter\r") }
  }
}
