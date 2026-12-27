import XCTest

/// Die Suche in Claudes Antworten bis zur Fundstelle und zurück, eine Sitzung am Limit und die Zeitpläne eines Projekts
@MainActor final class PlanTests: AppCase {
  private func field(_ label: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND (elementType == 49 OR elementType == 52)", label)).firstMatch }
  private var reply: XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Nachricht an'")).firstMatch }
  private func search(_ s: String, scene: String = "viele") { start(scene, "search"); let f = app.textFields.firstMatch; see(f); f.tap(); f.typeText(s) }
  /// Steht die Tastatur offen, wischt der Finger über ihr, über ihren Vorschlägen und über der Zeile mit den Knöpfen. Auf einem kleinen Schirm träfe er sonst eine Taste
  private func roll() {
    let k = app.keyboards.firstMatch, w = app.windows.firstMatch; guard k.exists, k.frame.minY < w.frame.maxY - 100 else { app.swipeUp(velocity: .slow); return }
    let y = (k.frame.minY - 165) / w.frame.height; w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: max(0.17, y - 0.25))), withVelocity: 400, thenHoldForDuration: 0.1)
  }
  /// Rollt, bis es sich antippen lässt. In einer langen Liste gibt es das Gesuchte erst, wenn man in seine Nähe kommt
  private func reach(_ e: XCUIElement) { for _ in 0..<6 where !e.waitForExistence(timeout: 2) { roll() }; see(e); for _ in 0..<8 where !e.isHittable { if e.exists, e.frame.midY < 160 { app.swipeDown(velocity: .slow) } else { roll() } }; XCTAssertTrue(e.isHittable, "nicht zu erreichen: \(e)") }

  /// Ein Treffer in Claudes Antworten geht genau dort auf, weit vorne im Verlauf. Von dort kommt man weiter nach oben und mit einem Tipp wieder ans Ende.
  func testAnAnswerOpensAtItsPlace() throws {
    search("Blitzableiter"); let hit = row("Blitzableiter bekommen"); see(hit); XCTAssertTrue(text("In Claudes Antworten").exists); shot("suche-antwort"); hit.tap()
    let bar = text("Du liest eine frühere Stelle."), there = some("neuen Blitzableiter"); see(bar); see(there); Thread.sleep(forTimeInterval: 1.5); shot("fundstelle"); try fits("Fundstelle")
    let head = button("Verlauf").frame.maxY; XCTAssertTrue(there.isHittable && there.frame.minY >= head && there.frame.maxY <= bar.frame.minY, "die Stelle ist nicht im Bild: \(there.frame) zwischen \(head) und \(bar.frame.minY)")
    XCTAssertFalse(reply.exists, "hier schreibt man nicht")
    // Deine Nachricht davor, dann über den Anfang des Abschnitts hinaus
    let up = button("Zu deiner vorigen Nachricht"), mine = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Du:'")); see(up)
    func seen() -> [Int] { mine.allElementsBoundByIndex.filter { $0.exists && $0.frame.minY > head - 6 && $0.frame.minY < bar.frame.minY }.compactMap { $0.label.firstMatch(of: /\((\d+)\)(,|$)/).flatMap { Int($0.1) } } }
    up.tap(); Thread.sleep(forTimeInterval: 1); XCTAssertTrue(seen().contains(151), "die Frage zu dieser Antwort steht nicht oben: \(seen())")
    for _ in 0..<12 { up.tap(); Thread.sleep(forTimeInterval: 0.8) }; let far = seen(); shot("fundstelle-weiter-oben"); XCTAssertLessThan(far.min() ?? 999, 145, "kommt nicht weiter nach oben: \(far)"); XCTAssertTrue(bar.exists)
    button("Zum Ende des Verlaufs").tap(); XCTAssertTrue(bar.waitForNonExistence(timeout: 5)); see(reply); Thread.sleep(forTimeInterval: 1); shot("fundstelle-zurueck"); XCTAssertFalse(button("Zum Ende").exists, "steht nicht am Ende")
    // Wer die Sitzung danach wie sonst öffnet, liest das Ende
    if !wide { button("Zurück").tap(); see(hit); hit.tap(); see(bar); button("Zurück").tap(); see(hit); app.textFields.firstMatch.tap(); button("Leeren").tap(); app.textFields.firstMatch.typeText("Störmeldungen nach"); let last = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Störmeldungen nach Stütze' AND label CONTAINS 'Seilbahn Leitstand'")).firstMatch; see(last); last.tap(); see(reply); XCTAssertFalse(bar.exists) }
  }
  /// Gibt es Antworten, stehen darüber höchstens sechs andere Treffer, der Rest kommt auf Wunsch
  func testSixOthersAboveTheAnswers() throws {
    search("stütze"); let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Alle ' AND label ENDSWITH ' Treffer zeigen'")).firstMatch; reach(all); shot("suche-gekuerzt"); try fits("Suche gekürzt")
    let title = text("In Claudes Antworten"); if !title.exists { all.swipeUp(velocity: .slow) }; see(title); if all.exists { XCTAssertLessThan(all.frame.maxY, title.frame.minY + 1) }; reach(all); all.tap(); XCTAssertTrue(all.waitForNonExistence(timeout: 5)); shot("suche-alle")
  }
  /// Weitergetippt: Es gilt nur, was zur letzten Frage gehört
  func testTypingOnForgetsTheOlderAnswers() {
    search("Blitz"); let hit = row("Blitzableiter bekommen"); see(hit); app.textFields.firstMatch.typeText("qqq"); see(some("Nichts gefunden.")); XCTAssertFalse(hit.exists); XCTAssertFalse(text("In Claudes Antworten").exists)
  }

  /// Der Hinweis sagt, wann es weitergeht, und der Schalter lässt sie danach von selbst weitermachen
  func testALimitThatGoesOnByItself() throws {
    start("limit", "session:demo-13"); see(some("Das 5-Stunden-Limit ist erreicht. Neu ab")); XCTAssertTrue(some("am Limit bis").exists); shot("limit"); try fits("Limit")
    let s = app.switches["Danach von selbst weitermachen"].firstMatch; see(s); XCTAssertEqual(s.value as? String, "0"); XCTAssertGreaterThanOrEqual(s.frame.height, 44, "\(s.frame)")
    // Auch die Beschriftung schaltet, nicht nur der Schalter am Rand
    s.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).tap(); let on = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Macht ab'")).firstMatch; see(on); XCTAssertEqual(on.value as? String, "1"); see(some("macht ab")); shot("limit-weiter")
    button("Mehr zu dieser Sitzung").tap(); let m = button("Nach dem Limit weitermachen"); see(m); shot("limit-menue"); m.tap(); see(s); XCTAssertEqual(s.value as? String, "0")
  }
  func testTheLimitShowsInTheList() { start("limit", "project:tischlerei-moser"); see(row("macht ab")); XCTAssertTrue(row("am Limit bis").exists); shot("limit-liste") }

  /// Vom leeren Bereich zum ersten Zeitplan, ausschalten, ändern, löschen und zurückholen
  func testAPlanFromTheFirstToTheLastTap() throws {
    start("voll", "project:wetterstation:plans"); see(text("Noch kein Zeitplan")); shot("plan-leer"); button("Neuer Zeitplan").tap(); see(text("Neuer Zeitplan für Wetterstation")); try fits("Zeitplan neu")
    let save = button("Speichern"); see(save); save.tap(); see(some("Schreib dazu, was Claude tun soll.")); shot("plan-fehlt-etwas")
    let f = field("Auftrag"); f.tap(); f.typeText("Vergleich die Messwerte der Woche"); XCTAssertFalse(some("Schreib dazu").exists, "der Hinweis bleibt stehen"); if button("Fertig").exists { button("Fertig").tap() } else { app.swipeUp(velocity: .slow) }
    let again = app.buttons["Wiederholung"].firstMatch; reach(again); again.tap(); see(button("An bestimmten Tagen")); shot("plan-wiederholung"); button("An bestimmten Tagen").tap()
    let tue = button("Dienstag"); reach(tue); XCTAssertTrue(button("Montag").isSelected); XCTAssertFalse(tue.isSelected); XCTAssertGreaterThanOrEqual(tue.frame.width, 44); tue.tap(); XCTAssertTrue(tue.isSelected); try fits("Zeitplan Tage"); shot("plan-tage"); save.tap()
    let line = row("Montag und Dienstag um 07:00"); see(line); XCTAssertTrue(line.label.hasPrefix("Vergleich die Messwerte der Woche"), line.label); XCTAssertTrue(line.label.contains("ächster Lauf"), line.label)
    // Der Bereich rückt mit dem ersten Eintrag nach vorne und bleibt im Bild
    Thread.sleep(forTimeInterval: 1); let area = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Zeitpläne'")).firstMatch; XCTAssertTrue(area.isSelected); XCTAssertTrue(area.frame.minX >= 0 && area.frame.maxX <= app.windows.firstMatch.frame.width, "nicht im Bild: \(area.frame)")
    let on = app.switches["„Vergleich die Messwerte der Woche“ läuft von selbst"].firstMatch; see(on); on.tap(); see(row("Ausgeschaltet")); shot("plan-aus"); on.tap(); XCTAssertTrue(row("Ausgeschaltet").waitForNonExistence(timeout: 6))
    line.tap(); see(text("Zeitplan bearbeiten")); XCTAssertEqual(field("Auftrag").value as? String, "Vergleich die Messwerte der Woche"); let gone = button("Löschen"); reach(gone); gone.tap()
    see(some("gelöscht")); see(text("Noch kein Zeitplan")); button("Rückgängig").tap(); see(line)
  }
  /// Einmal an einem Tag. Vorgeschlagen ist morgen, und in der Liste steht der Tag statt eines zweiten Zeitpunkts
  func testAPlanForOneDay() {
    start("voll", "project:postkorb:plans"); let new = button("Neuer Zeitplan"); see(new); new.tap(); let f = field("Auftrag"); see(f); f.tap(); f.typeText("Aufräumen"); if button("Fertig").exists { button("Fertig").tap() } else { app.swipeUp(velocity: .slow) }
    let again = app.buttons["Wiederholung"].firstMatch; reach(again); again.tap(); see(button("Einmal")); button("Einmal").tap(); let day = app.datePickers.firstMatch; reach(day); shot("plan-einmal")
    XCTAssertTrue(some("Es gilt die Uhr auf Evas PC.").exists); button("Speichern").tap(); let line = row("Einmal, "); see(line); XCTAssertFalse(line.label.contains("ächster Lauf"), line.label); shot("plan-einmal-liste")
  }
  func testARunLeadsToItsSession() {
    start("voll", "project:seilbahn-leitstand:plans"); see(row("Störmeldungen der Nacht")); button("Frühere Läufe").tap(); see(some("Der vorige Lauf war noch nicht fertig.")); shot("plan-laeufe"); row("Sitzung öffnen").tap(); see(button("Terminal")); XCTAssertTrue(some("Störmeldungen nach Stütze gruppieren").exists)
  }
  /// Wo man nur ansehen darf oder die Werkbank zu alt ist, gibt es nichts zu ändern
  func testNoButtonsWithoutTheRight() {
    start("voll", "project:filmarchiv:plans"); see(text("Noch kein Zeitplan")); XCTAssertFalse(button("Neuer Zeitplan").exists); shot("plan-nur-ansehen")
    start("alt", "project:postkorb:plans"); see(text("Evas PC kennt Zeitpläne noch nicht")); XCTAssertFalse(button("Neuer Zeitplan").exists); start("alt", "search:Stütze"); see(row("Störmeldungen nach Stütze")); XCTAssertFalse(text("In Claudes Antworten").exists)
  }
  /// Alles Neue quer und in größter Schrift, auf Deutsch und Englisch: nichts ragt hinaus, und die Bilder liegen bei
  func testFlatLargeAndInEnglish() throws {
    continueAfterFailure = true
    let all: [(String, String, String)] = [("plaene", "voll", "project:seilbahn-leitstand:plans"), ("plan", "voll", "plan:postkorb:z2"), ("limit", "limit", "session:demo-13"), ("limit-terminal", "limit", "session:demo-12+Terminal"), ("suche", "voll", "search:Stütze"), ("stelle", "viele", "spot:Blitzableiter")]
    for (how, o, lang, more) in [("quer", UIDeviceOrientation.landscapeLeft, "de", []), ("gross", .portrait, "de", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]), ("englisch", .portrait, "en", [])] as [(String, UIDeviceOrientation, String, [String])] {
      XCUIDevice.shared.orientation = o
      for (name, scene, open) in all {
        start(scene, lang == "en" ? open.replacing("Blitzableiter", with: "lightning rod").replacing("Stütze", with: "tower") : open, more, lang: lang); Thread.sleep(forTimeInterval: 2.5); shot("\(how)-\(name)"); try fits("\(how) \(name)")
      }
    }
  }
}
