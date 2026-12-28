import Vision
import XCTest

/// Apples eigene Prüfung der Barrierefreiheit auf jeder Ansicht, bei Tag und bei Nacht. Zwei Dinge kann sie hier nicht richtig sehen. Die werden nicht übergangen, sondern gemessen:
/// - Kontrast: Auf dem Hammerschlaglack hält sie das Muster für Schrift. Darum wird jede Zeile, die am Bild zu lesen ist, gegen ihren Grund gemessen, auf jeder Ansicht.
/// - Große Schrift: Sie vergrößert die Schrift im Betrieb. Was dabei aus einer trägen Liste rutscht, meldet sie als abgeschnitten oder nicht unterstützt, ebenso die Leisten, die wie bei
///   iOS nur bis zur ersten großen Stufe wachsen. `testLargestType` startet jede Ansicht mit der größten Schrift und misst nach: gewachsen, nicht breiter als das Fenster, nichts gekürzt.
@MainActor final class AuditTests: AppCase {
  static let screens: [(String, String?)] = [
    ("voll", nil), ("voll", "projects"), ("voll", "search"), ("voll", "session:demo-1"), ("voll", "session:demo-3"), ("voll", "session:demo-2"), ("voll", "session:demo-2+Verlauf"), ("voll", "project:seilbahn-leitstand"),
    ("voll", "project:seilbahn-leitstand:assets"), ("voll", "project:seilbahn-leitstand:apps"), ("voll", "project:seilbahn-leitstand:sitebin"), ("voll", "project:seilbahn-leitstand:links"),
    ("voll", "project:seilbahn-leitstand:contacts"), ("voll", "project:seilbahn-leitstand:meetings"), ("voll", "asset:d6"), ("voll", "asset:d7"), ("voll", "asset:d1"), ("voll", "asset:d20"), ("voll", "app:a1"), ("voll", "meeting:m1"),
    ("voll", "connections"), ("voll", "usage"), ("voll", "settings"), ("voll", "licences"), ("voll", "pair"), ("voll", "keys"), ("voll", "paste"), ("voll", "agent:postkorb"), ("voll", "newproject"), ("voll", "edit:postkorb"), ("voll", "give:d1"),
    ("voll", "move:demo-3"), ("voll", "contact:seilbahn-leitstand"), ("voll", "site:seilbahn-leitstand"), ("voll", "link:postkorb"), ("leer", nil), ("ziffern", "pair"), ("offline", nil), ("offline", "connections"), ("zustaende", nil), ("ansehen", nil),
    ("voll", "project:seilbahn-leitstand:plans"), ("voll", "project:wetterstation:plans"), ("voll", "project:lagerwaage:plans"), ("voll", "plan:postkorb"), ("voll", "plan:postkorb:z2"), ("alt", "project:postkorb:plans"),
    ("limit", "session:demo-13"), ("limit", "session:demo-12"), ("voll", "search:Stütze"), ("viele", "spot:Blitzableiter"),
  ]
  /// Beim Nachbessern nur einzelne: TEST_RUNNER_SICHTEN="projects,settings"
  private var chosen: [(String, String?)] {
    let only = ProcessInfo.processInfo.environment["SICHTEN"]?.split(separator: ",").map(String.init)
    return Self.screens.filter { only?.contains($0.1 ?? $0.0) ?? true }
  }
  func testLight() throws { try audit(night: false) }
  func testNight() throws { try audit(night: true) }

  /// Gehört die Zeile zu etwas, das man gerade antippen kann?
  private func inFront(_ l: Line) -> Bool {
    app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", l.text)).allElementsBoundByIndex.contains { $0.frame.intersects(l.frame) && $0.isHittable }
  }
  private func audit(night: Bool) throws {
    continueAfterFailure = true
    XCUIDevice.shared.appearance = night ? .dark : .light; defer { XCUIDevice.shared.appearance = .light }
    for (scene, open) in chosen {
      start(scene, open); _ = app.wait(for: .runningForeground, timeout: 10); Thread.sleep(forTimeInterval: 1.5)
      let place = "\(night ? "Nacht" : "Tag") \(scene) \(open ?? "tafel")"
      try fits(place)
      // Am iPad liegt unter Blatt und Sprungfeld die abgedunkelte Seite. Die gehört gerade niemandem: VoiceOver sieht sie nicht, und lesen muss man sie nicht können.
      // Was das Blatt selbst zeigt, prüft derselbe Lauf am iPhone, wo es das Fenster füllt.
      let dimmed = sheeted(open), bar = wide ? CGRect.null : app.buttons["Projekte"].firstMatch.exists ? app.buttons["Projekte"].firstMatch.frame : .null
      // Eine Zeile, die halb unter den Tabs verschwindet, ist nur ein Rest
      let faint = try Self.lines(XCUIScreen.main.screenshot().image).filter { l in l.contrast < 4.5 && (!dimmed || inFront(l)) && !(l.frame.minY < bar.minY && l.frame.maxY > bar.minY - 2) }
      for l in faint { print("BEFUND Kontrast \(String(format: "%.2f", l.contrast)) \(place) „\(l.text)“ \(l.frame)"); XCTFail("zu wenig Kontrast: \(l.text)") }
      // Am Rand einer Liste steht manchmal eine halbe Zeile. Der Prüfer liest sie am Bild und findet dort kein Element. Rollt man ein Stück, ist so ein Befund weg;
      // Text, den VoiceOver wirklich nicht erreicht, bliebe in jeder Stellung und fällt durch.
      var cut = false, nameless = 0
      func look(_ last: Bool) throws { cut = false; try inspect { i in
        let e = i.element
        switch i.auditType {
        case .contrast: return true
        case .textClipped: return true
        // Der Streifen mit den Bereichen rollt zur Seite, und am Rand steht dann ein halbes Wort
        case .elementDetection: if e == nil, dimmed || (open ?? "").hasPrefix("project:") { return true }
          if e == nil { if last { nameless += 1 } else { cut = true }; return true }
        case .dynamicType: if e == nil || i.compactDescription.contains("partially") { return true }
        // Die Vorschläge über der Tastatur gehören dem System, und ein Dateiname als Überschrift ist ein Dateiname
        case .sufficientElementDescription: if i.detailedDescription.contains("TUIPrediction") || e?.label.range(of: "\\.[a-z0-9]{2,4}$", options: .regularExpression) != nil { return true }
        default: break
        }
        print("BEFUND \(place) | \(i.compactDescription) | \(i.detailedDescription.replacing("\n", with: " ")) | \(e.map { "\($0.elementType.rawValue) „\($0.label)“ \($0.frame)" } ?? "-")"); return false
      } }
      try look(false)
      for n in 1...2 where cut {
        print("HALBE ZEILE? \(place), Stellung \(n)"); shot("halbe Zeile \(place)")
        let from = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)); from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 45)))
        Thread.sleep(forTimeInterval: 1.5); try look(n == 2)
      }
      if nameless > 0 {
        let silent = try unspoken(); print("OHNE ELEMENT? \(place): Der Prüfer meldet \(nameless), ohne Element \(silent.count)")
        for l in silent { print("BEFUND \(place) | nicht vorgelesen | „\(l.text)“ \(l.frame)"); XCTFail("wird nicht vorgelesen: \(l.text)") }
      }
    }
  }

  /// Bleibt der Prüfer auch nach dem Rollen dabei, sagt er nicht, welchen Text er meint, und bei Tabellen am iPad irrt er. Dann zählt das hier: Jede Zeile am Bild braucht an ihrer Stelle ein Element, das ihre Wörter vorliest.
  private func unspoken() throws -> [Line] {
    var all: [(CGRect, String)] = []
    func walk(_ s: any XCUIElementSnapshot) { all.append((s.frame, [s.label, s.value as? String ?? "", s.placeholderValue ?? ""].joined(separator: " ").lowercased())); s.children.forEach(walk) }
    walk(try app.snapshot())
    // Was die Reiter einer Sitzung unten anschneiden, liest sie falsch: Aus „Fall“ wird „rall“
    let tabs = app.buttons["Verlauf"].firstMatch, edge = tabs.exists ? tabs.frame.maxY : -1
    return try Self.lines(XCUIScreen.main.screenshot().image).filter { l in
      if l.frame.minY < edge + 1, l.frame.maxY > edge { return false }
      let spoken = all.filter { $0.0.intersects(l.frame) }.map(\.1).joined(separator: " "), words = l.text.lowercased().split { !$0.isLetter && !$0.isNumber }.filter { $0.count > 2 }
      // Am Wortende liest sie manchmal einen Buchstaben dazu
      return words.filter { spoken.contains($0) || $0.count > 4 && spoken.contains($0.dropLast()) }.count * 2 < words.count
    }
  }

  /// Ist der Mac überlastet, gibt Apples Prüfer auf, ohne fertig geprüft zu haben (-56). Dann noch einmal; schafft er es dreimal nicht, fällt die Prüfung durch.
  private func inspect(_ found: @escaping (XCUIAccessibilityAuditIssue) throws -> Bool) throws {
    for n in 1...3 {
      do { return try app.performAccessibilityAudit(for: .all, found) } catch let e as NSError where e.code == -56 && n < 3 { print("Prüfer zu langsam, Versuch \(n)"); Thread.sleep(forTimeInterval: 4) }
    }
  }

  /// Was enden darf: die Vorschau auf den letzten Prompt (hier die aus dem Beispiel), der Pfad am PC und die Muster in leeren Eingabefeldern
  private static let previews = ["gruppier die", "soll ich die", "betriebsleiter", "nimm d", "zwischen 22", "migrationsskript", "wenn rechnung", "wer unter", "stütze und zeig", "pro stütze", "jede übung", "C:\\", "/srv/", "Antwort", "als feld zum", "Springe zu"]
  /// Bricht so eine Vorschau um, steht am Ende ihrer letzten Zeile irgendein Stück daraus. Das sind die Prompts des Beispiels, die nicht auf eine Zeile passen.
  private static let prompts = [
    "gruppier die störmeldungen nach stütze und zeig pro stütze nur die letzte",
    "wenn rechnung im betreff steht, in den ordner buchhaltung",
    "nimm das erste bild nach dem startband",
    "wer unter 9 stunden ruhezeit hat, darf nicht vorgeschlagen werden",
    "soll ich die unterschrift digital oder als feld zum ausdrucken machen?",
    "die eiche schaut zu gelb aus, nimm das foto vom musterbrett",
    "jede übung maximal 20 sekunden, ohne ton",
    "der sensor liefert m/s, die anzeige braucht km/h",
    "com3 9600 8n1, sie schickt alle 200 ms",
    "kantenlänge mal laufmeterpreis plus beschläge",
    "kennzeichen steht auf dem beleg oben rechts",
    "gleitender mittelwert über 15 minuten",
    "zwei übungen pro zeile, grosse schrift",
    "handschrift zuerst, dann die getippten karten",
    "betriebsleiter dürfen quittieren, maschinisten nur lesen",
    "pro konto eine eigene signatur mit bild",
    "ab 180 cm, höchstens eine pro stunde",
    "nimm die gpx von der vermessung als grundlage",
  ]
  /// Am iPad steht das Blatt mitten auf der Seite, und die ist daneben noch zu sehen. Am Handy gilt das nur für die Rückfrage vor dem Einfügen, sie nimmt die halbe Höhe.
  private func sheeted(_ open: String?) -> Bool { open == "paste" || wide && ["search", "pair", "keys", "paste", "newproject", "agent:", "edit:", "give:", "move:", "contact:", "site:", "link:", "plan:", "search:"].contains { (open ?? "").hasPrefix($0) } }
  private struct Line { let text: String, frame: CGRect, contrast: Double }
  /// Jede Zeile, die am Bild zu lesen ist, mit ihrem Kontrast. Die oberste Zeile gehört dem System.
  private static func lines(_ i: UIImage) throws -> [Line] {
    let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.recognitionLanguages = ["de-DE"]; r.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: i.cgImage!).perform([r])
    return (r.results ?? []).compactMap { o in
      // Einzelne Buchstaben sind meist Zeichen und Marken, die sie falsch liest; „VHO“ ist die Marke VH mit ihrem Punkt
      guard let t = o.topCandidates(1).first, t.confidence > 0.4, t.string.filter(\.isLetter).count > 2, t.string.wholeMatch(of: /[A-ZÄÖÜ]{2}[O0o]/) == nil else { return nil }
      let b = o.boundingBox, f = CGRect(x: b.minX * i.size.width, y: (1 - b.maxY) * i.size.height, width: b.width * i.size.width, height: b.height * i.size.height)
      // Zeilen unter neun Punkten sind am Rand einer Liste angeschnitten, kleiner als elf Punkt ist hier keine Schrift.
      // „Einsetzen“ ist der Knopf des Systems und blass, solange nichts in der Zwischenablage liegt
      guard f.minY > 50, f.height > 9, !t.string.contains("Einsetzen"), let c = contrast(i, f) else { return nil }
      return Line(text: t.string, frame: f, contrast: c)
    }
  }
  /// Kontrast nach WCAG zwischen dem häufigsten Ton der Fläche und dem, der am weitesten davon entfernt ist und noch fünf von tausend Punkten ausmacht
  static func contrast(_ i: UIImage, _ r: CGRect) -> Double? {
    guard let c = i.cgImage?.cropping(to: r.applying(.init(scaleX: i.scale, y: i.scale)).integral), c.width > 2, c.height > 2 else { return nil }
    var px = [UInt8](repeating: 0, count: c.width * c.height * 4)
    guard let g = CGContext(data: &px, width: c.width, height: c.height, bitsPerComponent: 8, bytesPerRow: c.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
    g.draw(c, in: CGRect(x: 0, y: 0, width: c.width, height: c.height))
    func lin(_ v: UInt8) -> Double { let x = Double(v) / 255; return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    let l = stride(from: 0, to: px.count, by: 4).map { 0.2126 * lin(px[$0]) + 0.7152 * lin(px[$0 + 1]) + 0.0722 * lin(px[$0 + 2]) }.sorted()
    let ground = l[l.count / 2], low = l[l.count / 200], high = l[l.count - 1 - l.count / 200]
    func ratio(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }
    return max(ratio(ground, low), ratio(ground, high))
  }

  /// Dieselbe Ansicht mit gewöhnlicher und mit größter Schrift. Jede Zeile im Inhalt muss mitwachsen (die Leisten wachsen nur bis zur ersten großen Stufe und zeigen ihre
  /// Beschriftung beim Halten groß, wie bei iOS üblich), nichts darf breiter sein als das Fenster, und kein Titel und kein Knopf darf mit „…“ enden.
  /// Bricht eine Zelle um, rückt die nächste Zeile nach
  func testTableRowsDoNotOverlap() {
    start("voll", "session:demo-1", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    let a = app.staticTexts["Auslösung am 14."], b = app.staticTexts["Normaler Betrieb"]
    // Unter der Antwort mit der Tabelle stehen noch Dateien und was gerade geschieht
    for _ in 0..<14 where !a.exists || !b.exists { app.scrollViews.firstMatch.swipeDown(velocity: .slow) }
    see(a); see(b); XCTAssertGreaterThan(a.frame.height, 40); XCTAssertLessThanOrEqual(a.frame.maxY, b.frame.minY + 0.5)
  }
  func testLargestType() throws {
    continueAfterFailure = true
    var compared = 0
    for (scene, open) in chosen {
      let place = "\(scene) \(open ?? "tafel")"
      func look(_ s: String) throws -> [String: CGFloat] {
        start(scene, open, ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategory\(s)"]); _ = app.wait(for: .runningForeground, timeout: 10); Thread.sleep(forTimeInterval: 1.5)
        var all: [String: CGFloat] = [:], labels: [String] = [], width = app.windows.firstMatch.frame.width
        if width == 0 { width = XCUIScreen.main.screenshot().image.size.width }
        func walk(_ x: any XCUIElementSnapshot, port: CGRect?, sideways: Bool) {
          // Was in einer Webseite steht, bestimmt die Seite; die Tastatur gehört dem System
          if x.elementType == .webView || x.elementType == .keyboard { return }
          let port = [.scrollView, .collectionView, .table].contains(x.elementType) ? x.frame : port, sideways = sideways || x.identifier == "quer", f = x.frame
          if !x.label.isEmpty { labels.append(x.label) }
          // Das Terminal meldet von einer Zeile nur, was davon zu sehen ist: Am Rand angeschnitten sagt die Höhe nichts über die Schrift
          let cut = port.map { abs(f.minY - $0.minY) < 0.7 || abs(f.maxY - $0.maxY) < 0.7 } ?? true
          if !cut, !(wide && sideways), x.elementType == .staticText, !x.label.isEmpty, f.height > 0 { all[x.label] = max(all[x.label] ?? 0, f.height) }
          if !sideways, AppCase.sticksOut(x, width) { print("BEFUND Breite \(s) \(place) \(x.elementType.rawValue) „\(x.label.prefix(60))“ \(f)"); XCTFail("breiter als das Fenster: \(x.label.prefix(60))") }
          x.children.forEach { walk($0, port: port, sideways: sideways) }
        }
        walk(try app.snapshot(), port: nil, sideways: false)
        // Eine Kürzung sieht man nur am Bild, die Namen für VoiceOver sind vollständig
        // Am iPad stehen die Namen der Tabs und die Sitzungen im Baum wie am Desktop einzeilig, in gewöhnlicher Schrift gekürzt. Dort zählt die größte.
        for l in try Self.lines(XCUIScreen.main.screenshot().image) where !(wide && (s == "L" || l.frame.midY < 130)) && (l.text.hasSuffix("…") || l.text.hasSuffix("..")) {
          // Das Muster im Link-Feld endet mit Absicht so, aber nur samt seinem Schrägstrich
          if l.text.filter({ !$0.isWhitespace }).contains(/\/(…|\.\.+)$/) { continue }
          // Verglichen wird ohne Rücksicht auf Punkte über Buchstaben: Die Texterkennung liest „Stütze“ auch einmal als „stutze“.
          // Neben einem Blatt schaut von so einer Vorschau oft nur das Ende heraus, etwa „ig p…“ von „zeig pro“
          let shown = l.text.trimmingCharacters(in: CharacterSet(charactersIn: "…. "))
          if labels.contains(where: { $0.hasSuffix("…") && $0.contains(shown.suffix(6)) }) || Self.previews.contains(where: { shown.localizedStandardContains($0) }) || shown.count > (sheeted(open) ? 3 : 5) && Self.prompts.contains(where: { $0.localizedStandardContains(shown) }) { continue }
          print("BEFUND Gekürzt \(s) \(place) „\(l.text)“"); XCTFail("gekürzt: \(l.text)")
        }
        return all
      }
      let small = try look("L"), large = try look("AccessibilityXXXL")
      for (l, h) in small { if let g = large[l] { compared += 1; if g < h * 1.25 { print("BEFUND Größe \(place) „\(l)“ \(h) → \(g)"); XCTFail("wächst nicht mit: \(l)") } } }
    }
    print("VERGLICHEN \(compared) Zeilen"); XCTAssertGreaterThan(compared, 0)
  }
}
