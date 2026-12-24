import XCTest

/// Bedienung mit dem Finger in der Probe-App. Bildschirmfotos landen als Anhänge im Ergebnis.
@MainActor final class BedienungTests: XCTestCase {
  private var app: XCUIApplication!
  override func setUp() async throws { continueAfterFailure = false }
  override func tearDown() async throws { if XCUIDevice.shared.orientation != .portrait { XCUIDevice.shared.orientation = .portrait; sleep(1) } }

  private func start(_ scene: String, _ more: [String] = []) {
    app = XCUIApplication(); app.launchArguments = ["-szene", scene, "-sprache", "de", "-AppleLanguages", "(de)", "-AppleLocale", "de_AT"] + more; app.launch()
    XCTAssertTrue(app.staticTexts["probe.size"].waitForExistence(timeout: 20))
    // Einmalige Einführung der Tastatur auf einem frischen Simulator
    sleep(1)
  }
  private var log: String { app.staticTexts["probe.log"].label }
  private var sizes: [String] { app.staticTexts["probe.size"].label.split(separator: " ").map(String.init) }
  private func wait(_ what: @autoclosure () -> String, _ ok: () -> Bool) { for _ in 0..<50 { if ok() { return }; usleep(100_000) }; XCTFail("\(what()); Log: \(log)") }
  private func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
  private func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
  private func tapText(_ s: String) { let t = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch; XCTAssertTrue(t.waitForExistence(timeout: 5), s); t.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap() }

  func testTippenUndLeiste() {
    start("claude")
    let before = sizes.count
    at(0.5, 0.3).tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8)); sleep(1)
    XCTAssertEqual(sizes.count, before + 1, "Tastatur auf: genau eine neue Größe, \(sizes)")
    shot("tastatur")
    app.typeText("Hallo äöü"); wait("Text kommt an") { log.contains("Hallo äöü") }
    app.buttonOrKey("key.ctrl").tap(); app.typeText("c"); wait("Strg+C") { log.hasSuffix("^C") }
    app.buttonOrKey("key.escape").tap(); wait("Esc") { log.hasSuffix("^[") }
    app.buttonOrKey("key.backTab").tap(); wait("Umschalt+Tab") { log.hasSuffix("^[[Z") }
    app.buttonOrKey("key.up").press(forDuration: 1.2); wait("Pfeil wiederholt sich") { log.components(separatedBy: "^[[A").count > 5 }
    app.buttonOrKey("key.keyboardOff").tap(); wait("Tastatur weg") { !app.keyboards.firstMatch.exists }
    XCTAssertTrue(app.buttonOrKey("key.keyboard").exists)
  }
  /// Die Tastenleiste sitzt auf der Tastatur, nicht dahinter und nicht mit Lücke, auch tief im Aufbau der App und nach ihrem Sperrfenster
  func testLeisteSitztAufDerTastatur() {
    continueAfterFailure = true
    for more in [[], ["-geruest", "app"], ["-geruest", "app", "-sperre", "1"], ["-sperre", "1"]] {
      start("freigabe", more); sleep(2); app.buttonOrKey("key.keyboard").tap()
      let keys = app.keyboards.firstMatch, esc = app.buttonOrKey("key.ctrl"); XCTAssertTrue(keys.waitForExistence(timeout: 8)); sleep(2)
      shot("tastatur-" + (more.isEmpty ? "ohne" : more.joined()))
      // Die Fläche der Tastatur beginnt etwas über ihren Tasten, und nur die Tasten kennt XCUITest
      XCTAssertTrue((4...30).contains(keys.frame.minY - esc.frame.maxY), "\(more): Taste bis \(esc.frame.maxY), Tastatur ab \(keys.frame.minY)")
      XCTAssertLessThanOrEqual(app.buttonOrKey("answer.1").frame.maxY, esc.frame.minY, "\(more)")
      app.buttonOrKey("key.keyboardOff").tap(); sleep(2)
      XCTAssertTrue((0...60).contains(app.windows.firstMatch.frame.maxY - app.buttonOrKey("key.ctrl").frame.maxY), "\(more): ohne Tastatur wieder unten")
    }
  }
  func testFreigabeOhneTastatur() {
    start("freigabe"); shot("freigabe")
    XCTAssertFalse(app.keyboards.firstMatch.exists)
    app.buttonOrKey("answer.2").tap(); wait("2") { log.hasSuffix("2") }
    sleep(1); app.buttonOrKey("answer.enter").tap(); wait("Enter") { log.hasSuffix("^M") } // die nächste Frage will erst gelesen sein
    XCTAssertFalse(app.keyboards.firstMatch.exists)
  }
  /// Das Netz braucht drei Sekunden, die nächste Frage steht am PC schon da: Der zweite Tipp geht nicht hinaus, und man sieht, warum
  func testZweiterTippWartet() {
    start("freigabe", ["-verzug", "3"]); let one = app.buttonOrKey("answer.1"); one.tap(); usleep(1_200_000)
    shot("antwort-unterwegs"); XCTAssertTrue(app.staticTexts["Deine Antwort ist unterwegs."].exists); XCTAssertFalse(one.isEnabled); one.tap(); app.buttonOrKey("answer.enter").tap()
    for _ in 0..<60 where !one.isEnabled { usleep(100_000) }
    sleep(1); shot("antwort-naechste-frage"); XCTAssertTrue(one.isEnabled); XCTAssertEqual(log.filter { $0 == "1" }.count, 1, log); XCTAssertFalse(log.contains("^M"), log)
    one.tap(); usleep(2_500_000); XCTAssertEqual(log.filter { $0 == "1" }.count, 2, log)
  }
  /// Der Finger liegt schon auf der Taste, während die nächste Frage erst kommt, und lässt los, wenn sie längst gälte: Gemeint war die alte
  func testLiegenderFingerZaehltNicht() {
    start("freigabe", ["-verzug", "2"]); let one = app.buttonOrKey("answer.1"); one.tap(); one.press(forDuration: 4); sleep(1)
    XCTAssertEqual(log.filter { $0 == "1" }.count, 1, log); XCTAssertTrue(one.isEnabled); one.tap(); usleep(1_700_000); XCTAssertEqual(log.filter { $0 == "1" }.count, 2, log)
  }
  func testFremdeGroesseUebernehmen() {
    start("fremd"); shot("fremd")
    let b = app.buttons["terminal.takeSize"]; XCTAssertEqual(b.label, "Hier übernehmen"); XCTAssertGreaterThanOrEqual(b.frame.height, 44); XCTAssertTrue(app.staticTexts["Größe bestimmt gerade ein anderes Gerät"].exists)
    b.tap(); wait("übernommen") { log.contains("<nimmt>") && !b.exists }; sleep(1); shot("uebernommen")
  }
  func testNurAnsehen() {
    start("ansehen"); at(0.5, 0.4).tap(); sleep(1)
    XCTAssertFalse(app.keyboards.firstMatch.exists); XCTAssertFalse(app.buttonOrKey("key.escape").exists); XCTAssertEqual(log, "")
    shot("ansehen")
  }
  func testAuswaehlenUndKopieren() {
    start("claude")
    let t = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Rechne nach'")).firstMatch
    XCTAssertTrue(t.waitForExistence(timeout: 5))
    // Auf schmalen Geräten bricht die Zeile um, und die Mitte läge zwischen den beiden, neben dem Text
    let word = t.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 40, dy: 8))
    word.press(forDuration: 0.8); let copy = app.menuItems["Kopieren"].firstMatch
    XCTAssertTrue(copy.waitForExistence(timeout: 5)); shot("auswahl")
    copy.tap(); wait("Auswahl weg") { !app.menuItems["Kopieren"].exists }
    sleep(1) // Solange das Menü des Systems ausblendet, nimmt es Tipps noch an
    word.doubleTap(); XCTAssertTrue(copy.waitForExistence(timeout: 5), "Doppeltipp wählt ein Wort")
    XCTAssertFalse(app.keyboards.firstMatch.exists, "Die Tastatur käme dem zweiten Tipp in die Quere"); XCTAssertEqual(log, "", "Auswählen schickt nichts")
  }
  func testEinfuegen() {
    start("claude"); XCUIDevice.shared.orientation = .landscapeLeft; sleep(2) // quer passt die ganze Leiste hinein
    UIPasteboard.general.string = "erste Zeile\nzweite Zeile"
    app.buttonOrKey("key.paste").tap()
    // Ohne Rückfrage des Systems, in Klammern: Sonst schickte die erste Zeile sich selbst ab
    wait("eingefügt") { log.contains("^[[200~erste Zeile") && log.hasSuffix("zweite Zeile^[[201~") }
    XCUIDevice.shared.orientation = .portrait
  }
  func testLinkAntippen() {
    start("links"); shot("links")
    let t = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Adresse im Text'")).firstMatch
    XCTAssertTrue(t.waitForExistence(timeout: 5))
    app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 200, dy: t.frame.minY + 8)).tap()
    wait("Link") { log.contains("<link https://example.com/werkbank/anleitung>") }
  }
  func testSuchen() {
    start("suche")
    let count = app.staticTexts["find.count"], before = sizes
    // Nur 12992 und 12999. Was weiter vorne steht, ist auf schmalen Geräten schon aus dem Verlauf, weil die Zeilen dort umbrechen.
    app.typeText("Schritt 1299"); wait("Treffer: \(count.label)") { count.label == "2 von 2" }; shot("suche")
    app.buttonOrKey("find.earlier").tap(); wait("früher: \(count.label)") { count.label == "1 von 2" }
    app.typeText("x"); wait("nichts: \(count.label)") { count.label == "Kein Treffer" }
    app.buttonOrKey("find.close").tap(); wait("zu") { !count.exists }
    XCTAssertEqual(Set(sizes.suffix(1)), Set(before.prefix(1)), "Suchen lässt die Größe am Ende, wie sie war: \(sizes)")
  }
  func testSuchenMitGroessterSchrift() {
    start("suche", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    let count = app.staticTexts["find.count"], field = app.textFields["find.field"], close = app.buttonOrKey("find.close"), all = app.windows.firstMatch.frame
    app.typeText("Schritt 1299"); wait("Treffer: \(count.label)") { count.label == "2 von 2" }; shot("suche-riesig")
    XCTAssertGreaterThan(field.frame.width, all.width * 0.5, "Vom Feld bleibt genug, um zu lesen, was man sucht")
    XCTAssertEqual(app.buttonOrKey("find.earlier").frame.width, app.buttonOrKey("find.later").frame.width, accuracy: 1, "Freier Platz gehört dem Zähler")
    for e in [count, field, close, app.buttonOrKey("find.later")] { XCTAssertTrue(all.contains(e.frame) && e.isHittable, "\(e) steht im Bild") }
  }
  /// Nur Tasten, die XCUITest auf iOS wirklich schickt: Esc, Pos1, Ende, Bild, Entf und Return kommen nicht einmal bei UIApplication
  /// an, statt F5 kommt F4 (nachgemessen mit iOS 27.2). Diese prüft AnsichtTests.testHardwareTasten ab dem Tastendruck.
  func testHardwareTastatur() {
    start("claude"); at(0.5, 0.3).tap(); sleep(2)
    func key(_ k: XCUIKeyboardKey, _ m: XCUIElement.KeyModifierFlags = [], _ expected: String) { app.typeKey(k, modifierFlags: m); wait("\(expected)") { log.hasSuffix(expected) } }
    key(.upArrow, [], "^[[A"); key(.leftArrow, .option, "^[[1;3D"); key(.tab, .shift, "^[[Z")
    app.typeKey("c", modifierFlags: .control); wait("Strg+C") { log.hasSuffix("^C") }
    app.typeKey("p", modifierFlags: .option); wait("Alt+P") { log.hasSuffix("^[p") }
    app.typeKey("+", modifierFlags: .command); wait("Cmd+Plus") { log.contains("<schrift 14.0>") }
    app.typeKey("f", modifierFlags: .command); XCTAssertTrue(app.textFields["find.field"].waitForExistence(timeout: 5), "Cmd+F öffnet die Suche")
  }
  func testVerlaufUndZurueck() {
    start("lang")
    app.swipeDown(velocity: .fast); app.swipeDown(velocity: .fast)
    let end = app.buttonOrKey("terminal.toEnd"); XCTAssertTrue(end.waitForExistence(timeout: 5)); shot("verlauf")
    end.tap(); wait("unten") { !end.isHittable }
  }
  /// Was schon einmal zu sehen war, steht nach dem Wegrollen, dem Drehen und einem Ausflug in eine andere App wieder da
  func testZeilenKommenWieder() {
    // Unter Windows beschriebe ConPTY den Schirm nach dem Drehen selbst neu, das spielt die Probe nicht nach
    start("lang", ["-rechner", "linux"]); let end = app.buttonOrKey("terminal.toEnd"), before = seen()
    XCTAssertLessThan(before.hole, 24, "Schon am Anfang fehlt etwas")
    func same(_ when: String) { sleep(2); let now = seen(); if now.data != before.data { shot("fehlt") }; XCTAssertEqual(now.data, before.data, "\(when) steht etwas anderes da") }
    for speed in [XCUIGestureVelocity.fast, .slow, 4000, .default] { app.swipeDown(velocity: speed); sleep(2); XCTAssertLessThan(seen().hole, 24, "Beim Hochrollen fehlt eine Zeile") }
    shot("hochgerollt")
    for _ in 0..<12 where end.exists && end.isHittable { app.swipeUp(velocity: .fast) }
    XCTAssertFalse(end.exists && end.isHittable); same("Nach dem Zurückrollen mit dem Finger")
    for _ in 0..<3 { app.swipeDown(velocity: 5000) }
    end.tap(); same("Nach „Zum Ende“")
    app.swipeDown(velocity: .fast); sleep(2); let up = seen()
    XCUIDevice.shared.press(.home); sleep(3); app.activate(); sleep(2)
    XCTAssertEqual(seen().data, up.data, "Nach der Rückkehr in die App steht oben im Verlauf etwas anderes da")
    end.tap(); same("Nach der Rückkehr und „Zum Ende“")
    XCUIDevice.shared.orientation = .landscapeLeft; sleep(2); XCUIDevice.shared.orientation = .portrait; same("Nach dem Drehen")
    at(0.3, 0.3).tap(); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5)); sleep(1)
    app.buttonOrKey("key.keyboardOff").tap(); same("Nach dem Tippen")
  }
  /// Das echte Schirmbild zwischen Uhr und Tastenleiste; `hole`: höchste Stelle ohne Schrift am Zeilenanfang, in Punkten
  private func seen() -> (data: Data, hole: Double) {
    let image = XCUIScreen.main.screenshot().image, all = app.windows.firstMatch.frame, s = image.scale
    let top = all.height * 0.08, bottom = app.buttonOrKey("quer").frame.minY - 6
    let cut = image.cgImage!.cropping(to: CGRect(x: 0, y: top * s, width: all.width * s, height: (bottom - top) * s))!, w = cut.width, h = cut.height
    var d = Data(count: w * h * 4)
    d.withUnsafeMutableBytes { p in
      CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(cut, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    var run = 0, most = 0
    for y in 0..<h { run = (0..<min(w, Int(70 * s))).contains { x in max(d[(y * w + x) * 4], d[(y * w + x) * 4 + 1], d[(y * w + x) * 4 + 2]) > 110 } ? 0 : run + 1; most = max(most, run) }
    return (d, Double(most) / s)
  }
  func testMausImVollbild() {
    start("schirm"); at(0.5, 0.3).tap(); wait("Klick") { log.contains("^[[<0;") }
    at(0.5, 0.4).press(forDuration: 0.05, thenDragTo: at(0.5, 0.12)); wait("Rad") { log.contains("^[[<65;") }
    shot("vollbild")
  }
  func testZweiFinger() {
    start("claude"); let before = sizes.count
    app.windows.firstMatch.pinch(withScale: 1.6, velocity: 1); wait("Schrift") { log.contains("<schrift") }
    sleep(1); XCTAssertEqual(sizes.count, before + 1, "Während der Geste keine neue Größe: \(sizes)"); shot("grosse-schrift")
  }
  func testDrehen() {
    start("claude"); let before = sizes.count
    XCUIDevice.shared.orientation = .landscapeLeft; sleep(2); shot("quer")
    XCTAssertEqual(sizes.count, before + 1, "\(sizes)")
    XCUIDevice.shared.orientation = .portrait; sleep(2); XCTAssertEqual(sizes.last, sizes[before - 1])
    // Mit offener Tastatur auch nur eine neue Größe je Drehung, und die Tasten sitzen quer genauso auf ihr
    app.buttonOrKey("key.keyboard").tap(); XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 8)); sleep(2); let typing = sizes
    XCUIDevice.shared.orientation = .landscapeLeft; sleep(3); shot("quer-tastatur")
    XCTAssertTrue((4...30).contains(app.keyboards.firstMatch.frame.minY - app.buttonOrKey("key.ctrl").frame.maxY), "\(app.keyboards.firstMatch.frame) \(app.buttonOrKey("key.ctrl").frame)")
    XCTAssertEqual(sizes.count, typing.count + 1, "\(sizes)")
    XCUIDevice.shared.orientation = .portrait; sleep(3); XCTAssertEqual(sizes.last, typing.last)
  }
}
private extension XCUIApplication {
  /// Tasten der Leiste heißen je nach Rolle Taste oder Knopf
  func buttonOrKey(_ id: String) -> XCUIElement { descendants(matching: .any).matching(identifier: id).firstMatch }
}
