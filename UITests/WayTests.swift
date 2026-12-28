import XCTest

extension XCUIElement {
  /// Eine Antwort zählt erst, wenn die Frage 0,6 s zu sehen war. Ein Mensch liest in dieser Zeit, die Prüfung wartet sie ab.
  @MainActor func tapWhenRead() { XCTAssertTrue(waitForExistence(timeout: 12)); Thread.sleep(forTimeInterval: 1); tap() }
}

@MainActor class AppCase: XCTestCase {
  let app = XCUIApplication()
  override func setUp() async throws { continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait }
  /// Jeder Fehlschlag bringt sein Bild mit
  nonisolated override func record(_ issue: XCTIssue) { nonisolated(unsafe) let me = self; MainActor.assumeIsolated { me.shot("fehler") }; super.record(issue) }
  /// `open` nennt die Ansicht wie in Launch.swift, hinter einem + steht ein Knopf, der dort noch gedrückt wird
  func start(_ scene: String, _ open: String? = nil, _ more: [String] = [], lang: String = "de") {
    let to = open?.split(separator: "+").map(String.init) ?? []
    app.launchArguments = ["-demo", scene, "-lang", lang] + (to.first.map { ["-open", $0] } ?? []) + more; app.launch()
    if to.count > 1 { let b = button(to[1]); see(b); b.tap() }
  }
  var wide: Bool { app.windows.firstMatch.frame.width >= 700 }
  func text(_ s: String) -> XCUIElement { app.staticTexts[s].firstMatch }
  func button(_ s: String) -> XCUIElement { app.buttons[s].firstMatch }
  func row(_ part: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch }
  func some(_ part: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch }
  /// Breiter als das Fenster darf nur sein, was mit Absicht zur Seite rollt
  static func sticksOut(_ x: any XCUIElementSnapshot, _ width: CGFloat) -> Bool {
    // Bilder ohne Namen sind Schatten und Schmuck des Systems, etwa hinter einem Blatt am iPad
    if x.elementType == .image, x.label.isEmpty { return false }
    return x.frame.width > 0 && [.staticText, .button, .textField, .secureTextField, .textView, .image, .switch].contains(x.elementType) && (x.frame.minX < -1 || x.frame.maxX > width + 1)
  }
  func fits(_ place: String, file: StaticString = #filePath, line: UInt = #line) throws {
    let width = app.windows.firstMatch.frame.width
    func walk(_ x: any XCUIElementSnapshot) {
      if x.identifier == "quer" || x.elementType == .keyboard || x.elementType == .webView { return }
      // Überschriften einer Liste reichen von Rand zu Rand und tragen ihren Einzug in sich; rutscht ein Inhalt, bleibt rechts Platz
      if x.elementType == .staticText, !x.label.isEmpty, x.frame.width > 0, x.frame.width < width - 1, (0..<5).contains(x.frame.minX) { XCTFail("\(place): klebt am linken Rand: \(x.label.prefix(60)) \(x.frame)", file: file, line: line) }
      if Self.sticksOut(x, width) { XCTFail("\(place): breiter als das Fenster: \(x.label.prefix(60)) \(x.frame)", file: file, line: line) }
      x.children.forEach(walk)
    }
    walk(try app.snapshot())
  }
  func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
  /// Rollt in kleinen Schritten, bis man es antippen kann. Ein Wisch über den ganzen Schirm spränge am kleinen Handy darüber hinweg. sideways: eine Zeile, die zur Seite rollt
  func bring(_ e: XCUIElement, sideways row: XCUIElement? = nil, file: StaticString = #filePath, line: UInt = #line) {
    let all = app.windows.firstMatch, w = all.frame, tabs = button("Verlauf")
    // Eine Zeile, die noch halb unter den Reitern einer Sitzung steckt, rollt XCTest vor dem Antippen selbst ins Bild. Dann sähe es aus, als wäre sie weggerückt
    let top = tabs.exists && tabs.isHittable ? tabs.frame.maxY : w.minY
    func there() -> Bool { let f = e.frame; return row == nil ? f.midY > w.minY + 110 && f.minY >= top && f.midY < w.maxY - 60 : f.minX > w.minX && f.maxX < w.maxX }
    for _ in 0..<14 where !there() {
      let from = row?.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) ?? all.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
      from.press(forDuration: 0.05, thenDragTo: from.withOffset(row != nil ? CGVector(dx: -120, dy: 0) : CGVector(dx: 0, dy: e.frame.midY > w.midY ? -160 : 160)))
    }
    XCTAssertTrue(there(), "nicht zu erreichen: \(e)", file: file, line: line)
  }
  func see(_ e: XCUIElement, _ s: TimeInterval = 12, file: StaticString = #filePath, line: UInt = #line) { XCTAssertTrue(e.waitForExistence(timeout: s), "fehlt: \(e)", file: file, line: line) }
}

/// Die wichtigsten Wege gegen die Beispieldaten des Kerns. Gesucht wird nach dem, was am Schirm steht oder VoiceOver sagt.
@MainActor final class WayTests: AppCase {
  /// Eine Meldung liegt über der Liste. Wer sie antippt, meint sie und nicht die Sitzung darunter.
  func testATapOnTheNoticeStaysThere() {
    start("voll"); let r = row("Störmeldungen nach Stütze"); see(r); r.press(forDuration: 1.2); let gone = button("Aus der Liste nehmen"); see(gone); gone.tap()
    let note = app.staticTexts["Sitzung ausgeblendet"].firstMatch; see(note); for x in [0.1, 0.5, 0.95] { note.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap() }
    XCTAssertTrue(note.exists); XCTAssertFalse(button("Zurück").exists, "der Tipp fiel durch"); XCTAssertTrue(row("Schichtübergabe als PDF").exists); button("Rückgängig").tap(); see(r)
  }
  func testBoardToSessionAndReply() {
    start("voll"); see(row("Schichtübergabe als PDF")); row("Störmeldungen nach Stütze").tap()
    let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Nachricht an'")).firstMatch
    see(field); field.tap(); field.typeText("nimm die zweite Kennlinie")
    see(button("Abschicken")); button("Abschicken").tap()
    see(some("nimm die zweite Kennlinie"))
  }
  func testWaitingSessionOpensTheTerminal() { start("voll", "session:demo-2"); see(some("Antwort 1")); XCTAssertTrue(button("Terminal").isSelected) }
  func testTakingOverTheSize() {
    start("voll", "session:demo-2"); let take = button("Hier übernehmen"); see(take); XCTAssertTrue(text("Größe bestimmt gerade ein anderes Gerät").exists); XCTAssertGreaterThanOrEqual(take.frame.height, 44); XCTAssertGreaterThanOrEqual(take.frame.width, 44)
    take.tap(); let gone = take.waitForNonExistence(timeout: 5); shot("uebernommen"); XCTAssertTrue(gone)
  }
  /// Mit sehr großer Schrift weicht die Leiste der Frage. Über das Menü der Sitzung geht es dann immer noch.
  func testTakingOverTheSizeFromTheMenu() {
    start("voll", "session:demo-2"); let take = button("Hier übernehmen"); see(take); button("Mehr zu dieser Sitzung").tap(); let here = button("Größe des Terminals hier übernehmen"); see(here); here.tap()
    XCTAssertTrue(take.waitForNonExistence(timeout: 5)); button("Mehr zu dieser Sitzung").tap(); see(button("Eingabezeile im selben Ordner")); XCTAssertFalse(here.exists, "bietet an, was schon gilt")
  }
  /// Ist geantwortet, bleibt man im Terminal. Wer den Verlauf gewählt hat, bekommt den Weg zurück gezeigt und wird nicht umgeschaltet.
  func testTheViewChangesOnlyByHand() {
    start("voll", "session:demo-2"); let yes = some("Antwort 1"); see(yes); button("Verlauf").tap()
    see(button("Zum Terminal")); shot("verlauf-gelber-hinweis"); XCTAssertTrue(button("Verlauf").isSelected); button("Zum Terminal").tap(); see(yes)
    let take = button("Hier übernehmen"); see(take); XCTAssertLessThan(take.frame.minY - button("Terminal").frame.maxY, 60, "die Leiste nimmt dem Terminal den Platz")
    yes.tapWhenRead()
    let done = yes.waitForNonExistence(timeout: 15); shot("beantwortet"); XCTAssertTrue(done, "die Antwort ändert den Zustand nicht"); Thread.sleep(forTimeInterval: 2); XCTAssertTrue(button("Terminal").isSelected)
  }
  /// Am iPad steht das Terminal rechts, der Blick lag links: Die erste Berührung wirkt trotzdem gleich.
  func testKeysWorkInTheOtherPane() throws {
    start("voll", "project:postkorb,beside,session:demo-2"); try XCTSkipUnless(wide, "nebeneinander gibt es nur am iPad")
    let yes = some("Antwort 1"); see(yes); XCTAssertGreaterThan(yes.frame.minX, app.windows.firstMatch.frame.midX - 60, "das Terminal steht nicht in seiner Hälfte")
    XCTAssertLessThan(button("Hier übernehmen").frame.maxX, app.windows.firstMatch.frame.maxX - 12, "die rechte Hälfte ragt über den Rand"); shot("nebeneinander"); app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.9)).tap(); yes.tapWhenRead()
    XCTAssertTrue(yes.waitForNonExistence(timeout: 15), "die Antwort kommt nicht an")
  }
  /// Was man im Verlauf schreibt, während im Terminal eine Freigabe offen ist, geht nicht hinaus: Das Enter dahinter wäre sonst das Ja
  func testHistoryNeverAnswersTheQuestion() {
    start("voll", "session:demo-2+Verlauf"); let field = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Nachricht an'")).firstMatch
    see(field); field.tap(); field.typeText("nein, warte"); see(some("sobald die Frage im Terminal beantwortet ist")); shot("gesperrt bei offener Frage"); XCTAssertFalse(button("Abschicken").isEnabled)
    app.typeKey(.return, modifierFlags: []); Thread.sleep(forTimeInterval: 2); button("Terminal").tap(); let yes = some("Antwort 1"); see(yes); yes.tapWhenRead(); XCTAssertTrue(yes.waitForNonExistence(timeout: 12))
    button("Verlauf").tap(); see(field); XCTAssertEqual((field.value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), "nein, warte", "der Entwurf ist weg"); XCTAssertTrue(button("Abschicken").isEnabled)
  }
  /// Nach dem Ja kommt gleich die nächste Frage, und an der Sitzung ändert sich dazwischen nichts. Der zweite Tipp gälte ihr, bevor sie jemand gelesen hat.
  func testTheSecondTapWaitsForTheNewQuestion() {
    start("voll", "session:demo-1+Verlauf"); let f = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Nachricht an'")).firstMatch
    see(f); f.tap(); f.typeText("Zwei Erlaubnisse, bitte"); button("Abschicken").tap(); see(button("Terminal")); button("Terminal").tap()
    let yes = app.descendants(matching: .any).matching(identifier: "answer.1").firstMatch; see(yes, 60); see(some("npm run bericht")); let at = yes.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    Thread.sleep(forTimeInterval: 1); at.tap(); at.tap(); XCTAssertFalse(yes.isEnabled); shot("antwort-unterwegs")
    see(some("npm run versand")); XCTAssertTrue(yes.waitForExistence(timeout: 2), "die zweite Frage ist schon beantwortet")
    let free = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: yes); XCTAssertEqual(XCTWaiter.wait(for: [free], timeout: 10), .completed, "bleibt gesperrt"); shot("naechste-frage"); Thread.sleep(forTimeInterval: 1)
    at.tap(); XCTAssertTrue(yes.waitForNonExistence(timeout: 15), "die zweite Antwort kommt nicht an")
  }
  /// Beim Drehen baut iOS die Seite neu auf. Das Terminal muss danach noch annehmen, was man schreibt.
  func testTurningKeepsTheTerminalAlive() {
    start("voll", "session:demo-2"); let yes = some("Antwort 1"); see(yes)
    for o in [UIDeviceOrientation.landscapeLeft, .portrait] { XCUIDevice.shared.orientation = o; Thread.sleep(forTimeInterval: 2); see(yes) }
    yes.tapWhenRead(); XCTAssertTrue(yes.waitForNonExistence(timeout: 15), "nach dem Drehen kommt nichts mehr an")
  }
  /// Quer und mit der größten Schrift ist der Platz am knappsten. Zu lesen sein muss, was man beantwortet.
  func testTheQuestionFitsInLandscapeWithTheLargestType() {
    XCUIDevice.shared.orientation = .landscapeLeft; start("voll", "session:demo-2", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    let yes = some("Antwort 1"); see(yes); Thread.sleep(forTimeInterval: 2); shot("frage-quer-gross"); let page = app.windows.firstMatch.frame, top = button("Terminal").frame.maxY - 1, high = some("1. ").frame.height - 1
    for what in ["npm run bericht", "1. "] { let line = some(what); XCTAssertTrue(line.exists, what); XCTAssertTrue(page.contains(line.frame) && line.frame.minY >= top && line.frame.height >= high && line.frame.maxY <= yes.frame.minY + 1, "„\(what)“ ist nicht ganz zu sehen: \(line.frame), Terminal ab \(top), Tasten ab \(yes.frame.minY)") }
  }
  /// Kommt ein Blatt, während im Terminal die Tastatur offen ist, sieht es aus wie ohne sie: Kopf oben, alle Knöpfe da, ganz unten. Am iPad hielt es ihren Platz weiter frei,
  /// wenn die App vorher gedreht wurde. Die Knöpfe standen dann mitten im Blatt, und die Rückfrage vor dem Einfügen hatte gar keine.
  func testASheetOverTheOpenKeyboardKeepsItsButtons() {
    for side in [UIDeviceOrientation.landscapeLeft, .portrait] {
      let way = side == .portrait ? "hoch" : "quer", asked = text("3 Zeilen einfügen?"), ask = ["Abbrechen", "Einfügen"], agent = ["Starten", "Schließen"]
      func turned(_ open: String) {
        XCUIDevice.shared.orientation = side == .portrait ? .landscapeLeft : .portrait; start("voll", open); see(button("Terminal")); XCUIDevice.shared.orientation = side; Thread.sleep(forTimeInterval: 1.5)
        button("Terminal").tap(); let keys = some("Tastatur zeigen"); see(keys); keys.tap()
      }
      func newAgent() {
        if wide { app.typeKey("n", modifierFlags: [.command, .shift]) } else {
          if button("Fertig").exists { button("Fertig").tap() }; let more = button("Mehr zu dieser Sitzung"); see(more); more.tap(); let b = button("Neuer Agent im selben Ordner"); see(b); b.tap()
        }
        see(text("Neuer Agent"))
      }
      func places(_ names: [String], _ what: String) -> [CGRect] {
        for n in names { XCTAssertTrue(button(n).waitForExistence(timeout: 5), "\(what) \(way): „\(n)“ fehlt") }
        Thread.sleep(forTimeInterval: 1.2); shot("blatt-\(what)-\(way)"); XCTAssertFalse(app.keyboards.firstMatch.exists, "\(what) \(way): die Tastatur steht noch da")
        let head = [asked, text("Neuer Agent")].first { $0.exists }; XCTAssertTrue(head?.isHittable == true, "\(what) \(way): die Überschrift ist nicht zu sehen")
        return [head?.frame ?? .zero] + names.map { n in XCTAssertTrue(button(n).isHittable, "\(what) \(way): „\(n)“ lässt sich nicht antippen"); return button(n).frame }
      }
      // Nach dem Drehen macht iPadOS ein Blatt mal bis zu 25 Punkte niedriger, auch ohne Tastatur
      func same(_ a: [CGRect], _ b: [CGRect], _ what: String) { for (x, y) in zip(a, b) { XCTAssertEqual(x.minY, y.minY, accuracy: 30, "\(what) \(way): sitzt nicht, wo es ohne Tastatur sitzt"); XCTAssertEqual(x.height, y.height, accuracy: 2) } }
      XCUIDevice.shared.orientation = side; start("voll", "session:demo-1,paste"); see(asked); let calm = places(ask, "rueckfrage-ohne"); button("Abbrechen").tap(); XCTAssertTrue(asked.waitForNonExistence(timeout: 5)); newAgent(); let still = places(agent, "agent-ohne")
      for n in ask { turned("session:demo-1,paste:keys"); see(asked); same(places(ask, "rueckfrage"), calm, "rueckfrage"); button(n).tap(); XCTAssertTrue(asked.waitForNonExistence(timeout: 5)) }
      turned("session:demo-1"); see(app.keyboards.firstMatch); newAgent(); same(places(agent, "agent"), still, "agent")
      // Wer im Blatt schreibt, bekommt danach wieder alles
      let field = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Erster Auftrag' AND elementType IN {49, 52}")).firstMatch
      see(field); field.tap(); see(app.keyboards.firstMatch); field.typeText("Zähl die Schrauben"); shot("blatt-agent-tippen-\(way)")
      if button("Fertig").exists { button("Fertig").tap(); XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5)); same(places(agent, "agent-danach"), still, "agent danach") }
    }
  }
  /// Quer ist ein Handy breit genug für die Aufteilung des Desktops. Das offene Blatt und was darin steht, muss den Wechsel überstehen.
  func testTurningKeepsTheSheet() {
    start("voll", "agent:postkorb"); let f = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Erster Auftrag' AND (elementType == 49 OR elementType == 52)")).firstMatch
    see(f); f.tap(); f.typeText("räum den Eingang auf")
    for o in [UIDeviceOrientation.landscapeLeft, .portrait] { XCUIDevice.shared.orientation = o; Thread.sleep(forTimeInterval: 2); see(f); XCTAssertEqual(f.value as? String, "räum den Eingang auf", "das Eingetippte ist weg") }
  }
  /// „Ins Querformat drehen“ im Menü einer Web-App: Sie bleibt quer, bis man zurückdreht oder die Seite verlässt
  func testTheWebAppStaysFlat() throws {
    start("voll", "app:a1"); try XCTSkipIf(wide, "das gibt es nur am Handy")
    func flat() -> Bool { app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height }
    func pick(_ s: String) { let m = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mehr zu'")).firstMatch; see(m); m.tap(); see(button(s)); button(s).tap(); Thread.sleep(forTimeInterval: 4) }
    pick("Ins Querformat drehen"); XCTAssertTrue(flat(), "dreht gleich wieder zurück"); shot("web-app-quer"); pick("Ins Hochformat drehen"); XCTAssertFalse(flat())
    pick("Ins Querformat drehen"); XCTAssertTrue(flat()); let close = button(wide ? "Tab schließen" : "Zurück"); see(close); close.tap(); Thread.sleep(forTimeInterval: 4); XCTAssertFalse(flat(), "bleibt quer, obwohl die Seite zu ist")
  }
  /// Wen Claude beauftragt hat, steht zugeklappt über der Antwort, die Dateien stehen darunter. Aufgeklappt wächst der Verlauf nach unten, und die Zeile bleibt unter dem Finger: auch ganz am Ende, wo er sonst nachzieht
  func testAgentsAndFilesInTheHistory() {
    func agent(_ title: String) -> XCUIElement { some("Subagent, \(title)") }
    func turn(_ e: XCUIElement, _ what: String, wait: TimeInterval = 1.5) {
      XCTAssertGreaterThanOrEqual(e.frame.height, 44, what); let was = e.frame.minY; e.tap(); Thread.sleep(forTimeInterval: wait); XCTAssertEqual(e.frame.minY, was, accuracy: 2, "\(what): Die Zeile rückt weg")
    }
    start("voll", "session:demo-1+Verlauf"); let runs = agent("Anzeige im Browser prüfen"); see(runs); XCTAssertTrue(some("Claude arbeitet, 3 Arbeitsschritte").exists); for x in ["Sonnet 5.6", "3 min", "läuft"] { XCTAssertTrue(runs.label.contains(x), runs.label) }
    // So lange, dass inzwischen noch einmal gefragt wurde
    Thread.sleep(forTimeInterval: 1); shot("subagents-zu"); turn(runs, "der laufende geht auf", wait: 5); XCTAssertTrue(runs.isSelected); shot("subagent-laufend"); XCTAssertTrue(button("Auftrag").exists)
    turn(runs, "der laufende geht zu"); XCTAssertFalse(runs.isSelected); XCTAssertFalse(button("Auftrag").exists)
    let done = agent("Meldungen vom 14. auswerten"), brief = some("Ändere nichts, berichte nur"), inner = agent("Quittierte Meldungen zählen"); bring(done); for x in ["Sonnet 5.6", "5 min", "fertig"] { XCTAssertTrue(done.label.contains(x), done.label) }
    XCTAssertFalse(inner.exists); turn(done, "der fertige geht auf"); let ask = button("Auftrag"); see(ask); XCTAssertFalse(brief.exists, "der Auftrag steht gleich offen da"); bring(ask); turn(ask, "der Auftrag geht auf"); see(brief)
    bring(inner); turn(inner, "der darin geht auf"); XCTAssertTrue(inner.label.contains("1 min, fertig"), inner.label); shot("subagent-im-subagent")
    let stopped = agent("Tests für die Gruppierung"); bring(stopped); XCTAssertTrue(stopped.label.contains("41 s, abgebrochen"), stopped.label)
    // Dateien öffnen sich wie auf der Seite Assets
    bring(row("Anbindung Windmesser.md")); let picture = row("Leitstand Entwurf 3.png"); bring(picture); shot("dateien-im-verlauf"); picture.tap(); see(button("Einem Agent geben"))
  }
  /// Wächst das Schreibfeld oder kommt die Tastatur, bleibt das Ende des Verlaufs zu sehen
  /// Zwei Knöpfe führen von einer deiner Nachrichten zur nächsten, auch über nachgeladene Seiten, und hinter der letzten kommt das Ende
  func testFromYourMessageToYourMessage() {
    start("viele", "session:demo-1+Verlauf"); let up = button("Zu deiner vorigen Nachricht"), down = button("Zu deiner nächsten Nachricht"); see(up); Thread.sleep(forTimeInterval: 1); XCTAssertFalse(down.isEnabled, "am Ende gibt es keine nächste")
    let mine = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Du:'")), top = app.scrollViews.allElementsBoundByIndex.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }?.frame.minY ?? 0
    func first() -> String? { mine.allElementsBoundByIndex.filter { $0.exists && $0.frame.minY > top - 6 && $0.frame.minY < top + 200 }.min { $0.frame.minY < $1.frame.minY }?.label }
    var seen: [String] = []
    for n in 1...5 {
      up.tap(); var now: String?; for _ in 0..<20 { Thread.sleep(forTimeInterval: 0.25); now = first(); if let now, !seen.contains(now) { break } }
      let there = mine.allElementsBoundByIndex.filter(\.exists).map { "\($0.label.prefix(28)) bei \(Int($0.frame.minY))" }
      XCTAssertNotNil(now, "Sprung \(n) zurück führt zu keiner Nachricht von dir; oben ist \(top), da sind \(there)"); XCTAssertFalse(seen.contains(now ?? ""), "Sprung \(n) bleibt stehen; oben ist \(top), da sind \(there)"); seen.append(now ?? "")
    }
    shot("sprung-zurueck"); down.tap(); Thread.sleep(forTimeInterval: 1); XCTAssertEqual(first(), seen[3]); XCTAssertTrue(button("Zum Ende").exists)
    for _ in 0..<8 where down.isEnabled { down.tap(); Thread.sleep(forTimeInterval: 1) }; XCTAssertFalse(down.isEnabled, "das Ende kommt nicht"); XCTAssertFalse(button("Zum Ende").exists)
    // Schnell hintereinander zählt jeder Tipp: Dreimal führt an dieselbe Stelle wie vorhin in Ruhe
    up.tap(withNumberOfTaps: 3, numberOfTouches: 1); var now: String?; for _ in 0..<16 { Thread.sleep(forTimeInterval: 0.25); now = first(); if now == seen[2] { break } }; XCTAssertEqual(now, seen[2], "schnelles Tippen verliert Sprünge")
  }
  func testTheEndStaysInSight() {
    start("voll", "session:demo-1"); let f = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Nachricht an'")).firstMatch
    see(f); Thread.sleep(forTimeInterval: 1); XCTAssertFalse(button("Zum Ende").exists); f.tap(); f.typeText("eins\nzwei\ndrei\nvier\nfünf"); Thread.sleep(forTimeInterval: 1)
    XCTAssertFalse(button("Zum Ende").exists, "das Ende ist hinter dem Schreibfeld verschwunden"); shot("schreibfeld-hoch")
  }
  /// Quer am Handy nimmt die Tastatur den halben Schirm. Das Feld, in das man gerade schreibt, muss trotzdem ganz darüber stehen, überall und in jeder Schriftgröße.
  func testWhatYouTypeStaysInSight() { typing([]) }
  func testWhatYouTypeStaysInSightWithTheLargestType() { typing(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]) }
  private func field(_ label: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ AND (elementType == 49 OR elementType == 50 OR elementType == 52 OR elementType == 45)", label)).firstMatch }
  private func typing(_ more: [String]) {
    continueAfterFailure = true
    let spots = [("session:demo-1", "Nachricht an"), ("session:demo-2", "Terminal"), ("search", "Suchen"), ("agent:postkorb", "Erster Auftrag"), ("contact:seilbahn-leitstand", "Notiz"), ("settings", "Name, den andere sehen"), ("pair", "Einladungslink")]
    for o in [UIDeviceOrientation.portrait, .landscapeLeft] { for (open, label) in spots {
      let place = "\(open) \(o == .portrait ? "hoch" : "quer")\(more.isEmpty ? "" : " groß")", done = button("Fertig")
      // Nur am Handy wird es quer so eng, dass Kopf und Tabs weichen. Am iPad bleibt über der Tastatur für beides Platz.
      let flat = o != .portrait && UIDevice.current.userInterfaceIdiom == .phone
      XCUIDevice.shared.orientation = o; start("voll", open, more); let paste = button("Link einfügen"); if open == "pair", paste.waitForExistence(timeout: 4) { paste.tap() }
      let terminal = label == "Terminal", f = terminal ? some("Tastatur zeigen") : open == "search" ? app.textFields.firstMatch : field(label)
      guard f.waitForExistence(timeout: 12) else { XCTFail("\(place): fehlt"); continue }
      // Quer mit größter Schrift ist ein Feld so hoch wie das, was man vom Blatt sieht. Ein Wisch spränge darüber hinweg.
      let from = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
      for _ in 0..<30 where !f.isHittable { from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -110))) }
      f.tap(); guard app.keyboards.firstMatch.waitForExistence(timeout: 8) else { XCTFail("\(place): keine Tastatur"); continue }
      if !terminal { f.typeText("ab") }; Thread.sleep(forTimeInterval: 1); shot("tippen \(place)")
      let keys = app.keyboards.firstMatch.frame.minY
      if terminal {
        let low = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Esc' OR label == 'Escape'")).firstMatch.frame, top = (flat ? done : button("Terminal")).frame.maxY
        XCTAssertLessThanOrEqual(low.maxY, keys + 1, "\(place): Tasten hinter der Tastatur"); XCTAssertGreaterThan(low.minY - top, 50, "\(place): vom Terminal ist nichts zu sehen")
      } else {
        // Angeschnitten meldet das System nur die Höhe, die zu sehen ist. Das Suchfeld steht im Kopf, und der wächst nur bis zur ersten großen Stufe.
        XCTAssertLessThanOrEqual(f.frame.maxY, keys - 8, "\(place): hinter der Tastatur"); XCTAssertGreaterThanOrEqual(f.frame.height, more.isEmpty ? 21 : open == "search" ? 33 : 50, "\(place): angeschnitten"); XCTAssertGreaterThanOrEqual(f.frame.minY, 0, "\(place): oben hinaus")
      }
      guard flat, open.hasPrefix("session:") else { continue }
      XCTAssertFalse(button("Mehr zu dieser Sitzung").exists, "\(place): der Kopf nimmt den Platz weg")
      done.tap(); XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "\(place): die Tastatur bleibt"); see(button("Mehr zu dieser Sitzung")); if !terminal { XCTAssertEqual(f.value as? String, "ab", "\(place): das Eingetippte ist weg") }
    } }
  }
  /// Stehen zwei Sitzungen nebeneinander, sagt die Zeile über jeder Hälfte, wohin man schreibt
  func testTwoHalvesSayWhereYouType() throws {
    XCUIDevice.shared.orientation = .landscapeLeft; start("voll", "session:demo-8,session:demo-1"); let split = button("Nach rechts teilen"); try XCTSkipUnless(split.waitForExistence(timeout: 8), "nur mit breitem Fenster"); split.tap()
    let f = field("Nachricht an"); see(f); f.tap(); try XCTSkipUnless(app.keyboards.firstMatch.waitForExistence(timeout: 8) && button("Fertig").waitForExistence(timeout: 3), "hier bleibt Platz für die Tabs")
    f.typeText("ab"); Thread.sleep(forTimeInterval: 1); shot("tippen zwei Hälften"); let heads = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'PC'")).allElementsBoundByIndex.filter { $0.exists && $0.frame.maxY < 60 }
    XCTAssertEqual(Set(heads.map { $0.frame.minX < app.windows.firstMatch.frame.midX }).count, 2, "nicht über jeder Hälfte steht der PC: \(heads.map(\.label))")
  }
  /// Die Tasten für Esc, Strg und Pfeile sitzen auf der Tastatur und nicht dahinter
  func testKeysSitOnTheKeyboard() throws {
    start("voll", "session:demo-2"); see(some("Antwort 1")); let show = some("Tastatur zeigen"); see(show); show.tap()
    // Am iPad mit angeschlossener Tastatur geht keine am Schirm auf
    if wide, !app.keyboards.firstMatch.waitForExistence(timeout: 5) { throw XCTSkip("Hardware-Tastatur") }
    see(app.keyboards.firstMatch); Thread.sleep(forTimeInterval: 1)
    let esc = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Esc' OR label == 'Escape'")).firstMatch; see(esc)
    XCTAssertLessThanOrEqual(esc.frame.maxY, app.keyboards.firstMatch.frame.minY + 1, "Tasten hinter der Tastatur"); XCTAssertLessThanOrEqual(some("Antwort 1").frame.maxY, esc.frame.minY + 1)
  }
  func testSearchTab() throws {
    start("voll"); try XCTSkipIf(wide, "am iPad ist es das Sprungfeld"); see(button("Suchen")); button("Suchen").tap()
    let f = app.textFields.firstMatch; see(f); f.typeText("windm"); see(row("Windmesser anbinden")); row("Windmesser anbinden").tap(); see(button("Hierher holen"))
  }
  func testPairingWithTheLink() throws { try pair([]) }
  /// Dieselben Schritte mit der größten Schrift: Kein Blatt darf breiter werden als das Fenster
  func testPairingWithTheLargestType() throws { try pair(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]) }
  private func pair(_ more: [String]) throws {
    start("leer", nil, more); see(button("PC verbinden")); try fits("Start"); button("PC verbinden").tap()
    let paste = button("Link einfügen"); if paste.waitForExistence(timeout: 4) { paste.tap() }
    let f = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Einladungslink'")).firstMatch
    see(f); try fits("Link"); f.tap(); f.typeText("https://proxy.example.org/koppeln#" + String(repeating: "abcdefghij", count: 4)); button("Verbinden").tap()
    // Der Proxy verlangt einen Zugangscode: einmal falsch, einmal richtig
    let code = app.secureTextFields.firstMatch; see(code); try fits("Zugangscode"); code.tap(); code.typeText("falschcode"); button("Zugangscode eintragen").tap()
    see(some("nimmt den Zugangscode nicht an")); try fits("Falscher Zugangscode"); let again = app.secureTextFields.firstMatch; again.tap(); again.typeText("richtigcode"); button("Zugangscode eintragen").tap()
    see(some("3 1 8"), 20); try fits("Ziffern"); see(button("Stimmt überein")); button("Stimmt überein").tap()
    if some("Warte auf Bestätigung").waitForExistence(timeout: 2) { try fits("Warten") }
    see(row("Seilbahn Leitstand"), 20)
  }
  func testForeignCodeIsRefused() {
    start("leer", "pair"); let paste = button("Link einfügen"); if paste.waitForExistence(timeout: 4) { paste.tap() }
    let f = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Einladungslink'")).firstMatch; see(f); f.tap(); f.typeText("https://example.org/speisekarte"); button("Verbinden").tap()
    see(some("keine Einladung von Werkbank"))
  }
  func testNewAgentStarts() {
    start("voll", "agent:postkorb"); let f = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Erster Auftrag' AND (elementType == 49 OR elementType == 52)")).firstMatch
    see(f); f.tap(); f.typeText("räum den Eingang auf"); button("Starten").tap(); XCTAssertTrue(button("Starten").waitForNonExistence(timeout: 12))
  }
  /// Auch ohne Agent im Projekt
  func testACommandLineInTheProject() {
    start("voll", "project:postkorb"); let m = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mehr zu'")).firstMatch; see(m); m.tap()
    see(button("Eingabezeile öffnen")); button("Eingabezeile öffnen").tap(); see(button("Eingabezeile beenden"))
    // Verlassen heißt nicht beendet: Sie steht im Projekt, und dort lässt sie sich auch beenden
    if !wide { app.buttons["Zurück"].firstMatch.tap() } else { button("Tafel").tap(); app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Postkorb'")).firstMatch.tap() }
    let row = app.buttons["PowerShell"].firstMatch; see(row); shot("eingabezeile-verlassen"); row.press(forDuration: 1); see(button("Eingabezeile beenden")); button("Eingabezeile beenden").tap()
    XCTAssertTrue(row.waitForNonExistence(timeout: 5), "läuft am PC weiter")
  }
  /// Zu Ende heißt auch hier zu Ende: Die Tastatur geht weg, ein Satz sagt es, und Schließen führt zurück
  func testAnEndedCommandLineSaysSo() {
    start("voll", "project:postkorb"); let m = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mehr zu'")).firstMatch; see(m); m.tap()
    see(button("Eingabezeile öffnen")); button("Eingabezeile öffnen").tap(); see(button("Eingabezeile beenden")); let keys = some("Tastatur zeigen"); see(keys); keys.tap(); see(app.keyboards.firstMatch); app.typeText("exit\n")
    see(some("Diese Eingabezeile ist beendet."), 10); XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "die Tastatur steht da und tut nichts"); XCTAssertFalse(some("Tastatur zeigen").exists)
    XCTAssertFalse(button("Eingabezeile beenden").exists, "beendet, was schon zu Ende ist"); shot("eingabezeile-beendet"); button("Schließen").tap()
    XCTAssertTrue(some("Diese Eingabezeile ist beendet.").waitForNonExistence(timeout: 5)); XCTAssertFalse(app.buttons["PowerShell"].firstMatch.exists)
  }
  func testPrivacyAndHelpWithoutAPC() {
    // Auf dem ersten Bildschirm, denn in die Einstellungen kommt man erst mit einem PC
    start("leer"); see(button("Erst umsehen")); for s in ["Datenschutz", "Hilfe"] { let l = app.links[s].firstMatch; see(l); XCTAssertGreaterThanOrEqual(l.frame.height, 44) }; shot("erster-start")
    start("voll", "settings"); for s in ["Datenschutz", "Hilfe"] { let l = app.links[s].firstMatch; for _ in 0..<6 where !l.isHittable { app.swipeUp() }; XCTAssertTrue(l.isHittable, s) }
    // Im Browser des Geräts, nicht in der App
    let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari"); app.links["Hilfe"].firstMatch.tap()
    XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 30), "öffnet keinen Browser"); _ = safari.webViews.staticTexts.firstMatch.waitForExistence(timeout: 20); shot("hilfe-im-browser"); safari.terminate()
  }
  func testCuttingAsksFirst() {
    start("voll", "connections"); let cut = button("Trennen …"); see(cut); bring(cut); cut.tap()
    see(app.alerts.firstMatch); app.alerts.buttons["Verbunden lassen"].tap(); see(cut)
  }
  /// Oben auf der Tafel steht das Konto, das seinem Limit am nächsten ist. Von dort geht es zu den Zahlen, und jede Aufteilung führt weiter.
  func testTheLimitOnTheBoardLeadsToTheNumbers() throws {
    start("voll"); let line = row("Atelier Nora, "); see(line); XCTAssertTrue(line.label.contains("5 Stunden: 86 % verbraucht"), line.label); line.tap()
    see(some("Benutzt auf: ")); try fits("Verbrauch oben"); shot("verbrauch-oben")
    let month = button("30 Tage"); see(month); bring(month); bring(month, sideways: button("7 Tage")); month.tap(); XCTAssertTrue(month.isSelected); see(some("Ausgabe je Abschnitt")); XCTAssertTrue(button("Tag").isSelected, "30 Tage gehören in Tage geteilt")
    let models = button("Modelle"); see(models); bring(models); shot("verbrauch-mitte")
    // Ein Wisch, der auf dem Diagramm beginnt, rollt die Seite; quer darüber zeigt er die Werte
    let plot = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Ausgabe je Abschnitt'")).firstMatch, was = models.frame.minY, from = plot.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -110))); XCTAssertLessThan(models.frame.minY, was - 40, "das Diagramm hält die Seite fest"); bring(models)
    models.tap(); see(some("Opus 5.6")); try fits("Verbrauch Modelle"); shot("verbrauch-modelle")
    button("Sitzungen").tap(); let one = row("Störmeldungen nach Stütze"); see(one); bring(one); shot("verbrauch-sitzungen"); one.tap(); see(button("Terminal"))
  }
  /// Was man offen hatte, steht in der leeren Suche ganz oben
  func testTheEmptySearchShowsWhatWasOpen() throws {
    start("voll", "session:demo-8"); try XCTSkipIf(wide, "am Tablet liegt die Suche im Sprungfeld"); see(button("Terminal")); let name = app.staticTexts["Regeln für Absender"].firstMatch; see(name)
    button("Zurück").tap(); let tab = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Suchen'")).firstMatch; see(tab); tab.tap()
    see(text("Zuletzt geöffnet")); see(row("Regeln für Absender")); shot("suche-zuletzt")
  }
  func testSearchFindsProjectAndSession() {
    start("voll", "search"); let f = app.descendants(matching: .any).matching(NSPredicate(format: "elementType == 49 OR elementType == 45")).firstMatch; see(f); f.tap(); f.typeText("wind"); see(row("Windmesser anbinden"))
  }
  func testAssetsOpen() { start("voll", "project:seilbahn-leitstand:assets"); see(some("Störcodes.csv")); some("Störcodes.csv").tap(); see(button("Einem Agent geben")) }
  func testViewOnlyPCOffersNoWork() { start("voll", "project:filmarchiv"); see(some("darfst du nur ansehen")); XCTAssertFalse(button("Neuer Agent").exists && button("Neuer Agent").isEnabled) }
  func testKeyboardOnPad() throws {
    start("voll"); see(row("Störmeldungen nach Stütze")); try XCTSkipUnless(wide, "nur mit breitem Fenster")
    app.typeKey("k", modifierFlags: .command); see(app.textFields.firstMatch); app.typeText("windm"); see(row("Windmesser anbinden")); app.typeText("\n")
    see(button("Hierher holen")); app.typeKey("e", modifierFlags: [.command, .shift]); app.typeKey("w", modifierFlags: [.command, .shift]); app.typeKey("t", modifierFlags: [.command, .shift])
    see(button("Tab schließen"))
  }
  func testEnglish() { start("voll", lang: "en"); see(some("Needs you")); XCTAssertFalse(some("Braucht dich").exists) }
}
