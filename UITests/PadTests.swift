import XCTest

/// Was es nur mit breitem Fenster gibt: zwei Hälften, Ziehen, Drehen und Fenstergröße, Tasten auf einer angeschlossenen Tastatur
@MainActor final class PadTests: AppCase {
  override func setUp() async throws { try await super.setUp(); try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "nur am iPad") }

  /// Blieb das Fenster nach einer anderen Prüfung klein, gingen hier keine zwei Hälften auf
  override func start(_ scene: String, _ open: String? = nil, _ more: [String] = [], lang: String = "de") {
    super.start(scene, open, more, lang: lang); let full = CGRect(origin: .zero, size: XCUIScreen.main.screenshot().image.size)
    if app.windows.firstMatch.frame.width < full.width - 20 { fill(app, full); super.start(scene, open, more, lang: lang) }
  }
  private enum Half { case left, right }
  private func frame(_ h: Half) -> CGRect { let w = app.windows.firstMatch.frame; return h == .left ? w.divided(atDistance: w.width / 2, from: .minXEdge).slice : w.divided(atDistance: w.width / 2, from: .minXEdge).remainder }
  /// Eine Taste, die gerade verschwindet, weil die Antwort ankam, zählt noch mit, hat aber keine Lage mehr. Ein Abbild verrät das, ohne dass die Prüfung daran scheitert.
  private func find(_ p: String, _ h: Half) -> XCUIElement? {
    let all = app.descendants(matching: .any).matching(NSPredicate(format: p)), half = frame(h)
    return (0..<all.count).lazy.map { all.element(boundBy: $0) }.first { e in (try? e.snapshot()).map { half.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) } ?? false }
  }
  private func get(_ p: String, _ h: Half, _ s: TimeInterval = 12, line: UInt = #line) -> XCUIElement {
    let end = Date.now.addingTimeInterval(s)
    while Date.now < end { if let e = find(p, h) { return e }; Thread.sleep(forTimeInterval: 0.3) }
    XCTFail("fehlt \(h): \(p)", line: line); return app
  }
  private func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
  private func drag(_ e: XCUIElement, to: XCUICoordinate, after s: TimeInterval = 1.1) { e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: s, thenDragTo: to, withVelocity: 500, thenHoldForDuration: 1) }
  private let answer = "identifier == 'answer.1'"
  private func asks(_ h: Half) -> Bool { find(answer, h) != nil }
  private func settled(_ h: Half, line: UInt = #line) { for _ in 0..<40 where asks(h) { Thread.sleep(forTimeInterval: 0.3) }; XCTAssertFalse(asks(h), "\(h): die Antwort kommt nicht an", line: line) }

  /// Links und rechts je eine Sitzung, in beiden ist eine Freigabe offen, beide zeigen ihr Terminal
  private func bothAsk() {
    start("voll", "session:demo-8,session:demo-2,beside")
    let field = get("label BEGINSWITH 'Nachricht an'", .left); field.tap(); field.typeText("hol dir die Erlaubnis dafür"); get("label == 'Abschicken'", .left).tap()
    get("label == 'Zum Terminal'", .left, 20).tap(); _ = get(answer, .left); _ = get(answer, .right)
  }
  func testATapBesideAFormKeepsWhatIsTyped() {
    start("voll", "project:wetterstation:plans"); let add = app.buttons["Neuer Zeitplan"].firstMatch; XCTAssertTrue(add.waitForExistence(timeout: 12), "kein Knopf für einen Zeitplan"); add.tap()
    let field = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Auftrag' AND (elementType == %d OR elementType == %d)", XCUIElement.ElementType.textView.rawValue, XCUIElement.ElementType.textField.rawValue)).firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 8), "kein Feld für den Auftrag"); field.tap(); field.typeText("Bleib da")
    for (x, y) in [(0.03, 0.5), (0.97, 0.3)] { at(x, y).tap(); Thread.sleep(forTimeInterval: 0.8) }
    shot("nach dem Tipp daneben"); XCTAssertTrue(field.exists && (field.value as? String)?.contains("Bleib da") == true, "Der Tipp daneben hat das Formular mit dem Getippten geschlossen")
  }
  func testAnswersStayInTheirHalf() {
    bothAsk(); shot("zwei Freigaben")
    get(answer, .left).tapWhenRead(); settled(.left); Thread.sleep(forTimeInterval: 2); XCTAssertTrue(asks(.right), "links geantwortet, rechts angekommen"); shot("links beantwortet")
    get(answer, .right).tapWhenRead(); settled(.right)
    bothAsk()
    get(answer, .right).tapWhenRead(); settled(.right); Thread.sleep(forTimeInterval: 2); XCTAssertTrue(asks(.left), "rechts geantwortet, links angekommen")
  }
  /// Mit angeschlossener Tastatur: Wer die andere Hälfte antippt, darf mit der nächsten Taste nicht mehr in der ersten antworten
  func testTheKeyboardFollowsTheHalf() {
    bothAsk(); get("label == 'Tastatur zeigen'", .left).tap(); Thread.sleep(forTimeInterval: 1)
    get("label BEGINSWITH 'Schichtübergabe als PDF,'", .right).tap(); Thread.sleep(forTimeInterval: 1)
    app.typeKey("1", modifierFlags: []); Thread.sleep(forTimeInterval: 2); XCTAssertTrue(asks(.left), "getippt, ohne hinzusehen: links beantwortet"); XCTAssertTrue(asks(.right), "nur der Kopf war angetippt")
    get("label == 'Tastatur zeigen'", .right).tap(); Thread.sleep(forTimeInterval: 1); app.typeKey("1", modifierFlags: [])
    settled(.right); XCTAssertTrue(asks(.left), "rechts getippt, links angekommen")
  }
  func testTurningWithTwoHalves() {
    bothAsk()
    for o in [UIDeviceOrientation.landscapeLeft, .portrait, .landscapeRight] { XCUIDevice.shared.orientation = o; Thread.sleep(forTimeInterval: 2.5); XCTAssertTrue(some("Antwort 1").exists) }
    shot("quer, zwei Freigaben"); app.buttons["Projektliste ausblenden"].firstMatch.tapIfThere(); Thread.sleep(forTimeInterval: 1)
    get(answer, .right).tapWhenRead(); settled(.right); XCTAssertTrue(asks(.left)); get(answer, .left).tapWhenRead(); settled(.left)
  }
  /// Zwei Hälften hochkant: Der offene Tab steht ganz da, samt Kreuz, und wer einen braucht, steht in der oberen Hälfte
  func testNarrowHalvesShowWhatMatters() {
    XCUIDevice.shared.orientation = .portrait; start("voll", "beside,session:demo-2,session:demo-3"); let end = get("label == 'Nach rechts teilen'", .right); Thread.sleep(forTimeInterval: 1); shot("schmale Hälften")
    let close = get("label == 'Tab schließen'", .right); XCTAssertTrue(close.isHittable, "das Kreuz ist abgeschnitten"); XCTAssertGreaterThanOrEqual(min(close.frame.width, close.frame.height), 44); XCTAssertLessThanOrEqual(close.frame.maxX, end.frame.minX + 1, "der offene Tab steht nicht ganz da")
    let w = app.windows.firstMatch.frame, needs = get("label BEGINSWITH 'Braucht dich'", .left); XCTAssertLessThan(needs.frame.minY, w.minY + w.height * 0.4, "„Braucht dich“ steht zu tief")
  }
  /// Zieht am Griff unten rechts. Länger gehalten nimmt iPadOS das Ziehen nicht an.
  private func corner(_ a: XCUIApplication, _ from: CGFloat, to: XCUICoordinate) {
    a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: from, dy: from)).press(forDuration: 0.05, thenDragTo: to, withVelocity: 600, thenHoldForDuration: 0.3); Thread.sleep(forTimeInterval: 2)
  }
  /// Fasst das Fenster oben an und legt seine linke obere Ecke dorthin
  private func move(_ a: XCUIApplication, to p: CGPoint) {
    let w = a.windows.firstMatch.frame, top = a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 12))
    top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: p.x - w.minX, dy: p.y - w.minY)), withVelocity: 600, thenHoldForDuration: 0.3); Thread.sleep(forTimeInterval: 1)
  }
  /// Ein Doppeltipp auf den oberen Rand macht das Fenster groß, wie am Mac. Nimmt iPadOS ihn nicht an, wird gezogen.
  private func fill(_ a: XCUIApplication, _ full: CGRect) {
    func small() -> Bool { a.windows.firstMatch.frame.width < full.width - 20 }
    for _ in 0..<3 where small() {
      a.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 12)).doubleTap(); Thread.sleep(forTimeInterval: 2)
      if small() { move(a, to: full.origin); corner(a, -6, to: a.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: full.maxX - 2 - a.windows.firstMatch.frame.minX, dy: full.maxY - 2 - a.windows.firstMatch.frame.minY))) }
    }
    XCTAssertFalse(small(), "das Fenster bleibt klein: \(a.windows.firstMatch.frame)")
  }
  /// Das Fenster wird schmal wie ein Handy und wieder breit, während die Freigabe offen ist. Gezogen wird am Griff unten rechts.
  func testResizingTheWindow() throws {
    start("voll", "session:demo-8,session:demo-2,beside"); _ = get(answer, .right)
    let field = get("label BEGINSWITH 'Nachricht an'", .left); field.tap(); field.typeText("halb getippt"); let full = app.windows.firstMatch.frame
    // Beim ersten Mal liegt an der Ecke noch die Tastatur, mit der Taste, die sie wegnimmt
    for _ in 0..<3 where app.windows.firstMatch.frame.width >= 700 { corner(app, -4, to: at(0.5, 0.9)) }
    shot("schmal")
    let small = app.windows.firstMatch.frame; XCTAssertLessThan(small.width, 700, "das Fenster ist nicht kleiner geworden"); XCTAssertFalse(app.buttons["Nach rechts teilen"].exists, "zwei Hälften in einem schmalen Fenster")
    let yes = some("Antwort 1"); if !yes.exists { button("Zurück").tap(); row("Schichtübergabe als PDF").tap() }; see(yes); shot("schmal mit Freigabe")
    // Die Knöpfe des Systems oben links dürfen auf nichts sitzen
    let top = app.buttons.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.minX < small.minX + 90 }.map(\.frame.minY).min() ?? 0; XCTAssertGreaterThan(top, small.minY + 20, "etwas liegt unter den Fensterknöpfen")
    fill(app, full)
    shot("wieder breit"); XCTAssertGreaterThan(app.windows.firstMatch.frame.width, 700, "das Fenster ist nicht wieder breit")
    let again = some("Antwort 1"); see(again); again.tapWhenRead(); XCTAssertTrue(again.waitForNonExistence(timeout: 12), "nach dem Ziehen am Fenster kommt nichts mehr an")
    row("Regeln für Absender").tap(); see(app.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS 'halb getippt'")).firstMatch)
  }

  // MARK: Ziehen

  func testDraggingToTheEdgeOpensBeside() {
    let far = "label BEGINSWITH 'Nachricht an „Konfigurator' OR label BEGINSWITH 'Nachricht an Konfigurator'"
    for h in [Half.right, .left] {
      start("voll"); let r = row("Konfigurator für Küchenfronten"); see(r); bring(r)
      let x = h == .right ? 0.97 : button("Projektliste ausblenden").exists ? 0.4 : 0.05; drag(r, to: at(x, 0.5), after: 0.65); _ = get(far, h); XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Nach rechts teilen'")).count, 2, "keine zwei Hälften"); shot("gezogen an den Rand \(h)")
    }
  }
  func testDraggingOntoAnAgent() {
    start("voll", "project:seilbahn-leitstand:assets,session:demo-1,beside"); let photo = get("label CONTAINS 'Foto Stütze 4' AND elementType == 9", .left)
    drag(photo, to: at(0.75, 0.4)); _ = get("value CONTAINS 'Foto Stütze 4.jpg'", .right); shot("Hinweis im Schreibfeld")
    get("label == 'Terminal' AND elementType == 9", .right).tap(); Thread.sleep(forTimeInterval: 1); drag(get("label CONTAINS 'Foto Stütze 4' AND elementType == 9", .left), to: at(0.75, 0.4))
    _ = get("label CONTAINS 'leitstand\\\\Foto Stütze'", .right); shot("Hinweis im Terminal")
    // Als Tab geht es über die Leiste
    drag(get("label CONTAINS 'Foto Stütze 4' AND elementType == 9", .left), to: at(0.9, 0.083)); _ = get("label == 'Einem Agent geben'", .right)
  }
  /// Wartet das Terminal auf eine Antwort, bekommt es keinen Text
  func testDraggingWhileAskingAnswersNothing() {
    start("voll", "project:seilbahn-leitstand:assets,session:demo-2,beside"); _ = get(answer, .right)
    drag(get("label CONTAINS 'Foto Stütze 4' AND elementType == 9", .left), to: at(0.75, 0.4)); see(some("Im Terminal ist gerade eine Frage offen")); shot("Hinweis bei offener Frage")
    XCTAssertTrue(asks(.right)); get("label == 'Verlauf' AND elementType == 9", .right).tap(); _ = get("value CONTAINS 'Foto Stütze 4.jpg'", .right)
  }

  /// Was aus einer anderen App kommt, geht durch die Auflage hindurch, die unsere eigenen Zeilen fängt: Ein Foto landet als Datei am PC und sein Pfad im Schreibfeld
  func testDroppingAPhotoFromAnotherApp() {
    let photos = XCUIApplication(bundleIdentifier: "com.apple.mobileslideshow")
    start("voll", "session:demo-1"); see(some("Nachricht an")); let full = app.windows.firstMatch.frame
    // Das kleine Fenster bliebe sonst für alle Prüfungen danach. Erst neu gestartet lässt es sich nach dem Ziehen wieder fassen.
    addTeardownBlock { @MainActor in photos.terminate(); self.start("voll") }
    corner(app, -4, to: at(0.47, 0.9)); XCTAssertLessThan(app.windows.firstMatch.frame.width, 700, "das Fenster ist nicht kleiner geworden")
    photos.launch(); for n in ["Fortfahren", "Continue", "Weiter", "Jetzt nicht", "Not Now"] where photos.buttons[n].waitForExistence(timeout: 1.5) { photos.buttons[n].tap() }
    corner(photos, -4, to: photos.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.47, dy: 0.88))); shot("Fotos klein"); move(photos, to: CGPoint(x: full.midX + 10, y: full.minY + 40)); shot("Fotos daneben")
    let one = photos.images.matching(identifier: "PXGGridLayout-Info").allElementsBoundByIndex.first { let f = $0.frame, w = photos.windows.firstMatch.frame; return f.minY > w.minY + 60 && f.maxY < w.maxY - 90 && w.contains(CGPoint(x: f.midX, y: f.midY)) }; XCTAssertNotNil(one, "Fotos zeigt keine Bilder")
    one?.press(forDuration: 1.1, thenDragTo: some("Nachricht an"), withVelocity: 500, thenHoldForDuration: 1)
    let there = app.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS 'seilbahn-leitstand'")).firstMatch; see(there, 15); shot("Foto im Schreibfeld")
  }

  // MARK: Tasten

  /// Kürzel der App gehen auch, während man im Terminal schreibt, und nichts davon steht danach in der Zeile
  /// (⌘. ist am iPad dasselbe wie Esc. Esc selbst kommt aus XCUITest nirgends an, auch im Terminal nicht.)
  func testShortcutsWhileTypingInTheTerminal() {
    start("voll", "session:demo-1"); get("label == 'Terminal' AND elementType == 9", .right).tap(); some("Tastatur zeigen").tap(); Thread.sleep(forTimeInterval: 1); app.typeText("vor")
    app.typeKey("k", modifierFlags: .command); let jump = app.textFields.firstMatch; see(jump); app.typeText("windm"); see(row("Windmesser anbinden")); app.typeKey(".", modifierFlags: .command); XCTAssertTrue(jump.waitForNonExistence(timeout: 5), "das Sprungfeld geht nicht zu")
    app.typeKey(.tab, modifierFlags: .control); XCTAssertTrue(button("Terminal").waitForNonExistence(timeout: 5), "Strg+Tab bleibt im Terminal hängen"); app.typeKey("2", modifierFlags: .command); see(some("Tastatur zeigen"))
    app.typeKey("e", modifierFlags: [.command, .shift]); XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Nach rechts teilen'")).count, 2)
    some("Tastatur zeigen").tap(); Thread.sleep(forTimeInterval: 1); app.typeText("her"); see(some("vorher")); shot("Kürzel im Terminal")
    app.typeKey("w", modifierFlags: [.command, .shift]); XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Nach rechts teilen'")).count, 1); app.typeKey("t", modifierFlags: [.command, .shift]); see(button("Terminal"))
    app.typeKey("b", modifierFlags: [.command, .shift]); see(button("Projektliste ausblenden")); app.typeKey("b", modifierFlags: [.command, .shift]); see(button("Projektliste einblenden"))
    app.typeKey("h", modifierFlags: [.command, .shift]); see(row("Regeln für Absender")); app.typeKey(",", modifierFlags: .command); see(some("Einstellungen"))
    app.typeKey("n", modifierFlags: [.command, .shift]); see(button("Starten")); app.typeKey(".", modifierFlags: .command); XCTAssertTrue(button("Starten").waitForNonExistence(timeout: 5), "das Blatt geht nicht zu")
    // ⌘/ legt iPadOS auf die Taste, die dafür erreichbar ist: auf einer deutschen Tastatur ß
    app.typeKey("ß", modifierFlags: .command); see(some("Tabs und Ansichten")); shot("Tasten")
  }
  /// Springt man mit einem Kürzel zur nächsten wartenden Sitzung in der anderen Hälfte, darf die Antwort nicht in der alten landen
  func testTheKeyboardFollowsAShortcut() {
    bothAsk(); get("label == 'Tastatur zeigen'", .left).tap(); Thread.sleep(forTimeInterval: 1)
    app.typeKey("j", modifierFlags: [.command, .shift]); Thread.sleep(forTimeInterval: 1); app.typeKey("1", modifierFlags: []); Thread.sleep(forTimeInterval: 2); XCTAssertTrue(asks(.left), "nach dem Sprung noch links geantwortet")
    XCTAssertFalse(some("Tastatur weg").exists, "das Kürzel kam nicht an")
  }
}
private extension XCUIElement { @MainActor func tapIfThere() { if exists { tap() } } }
