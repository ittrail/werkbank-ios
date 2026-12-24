import XCTest
@testable import TerminalKern

final class KernTests: XCTestCase {
  private let e = "\u{1B}"
  private func terminal(_ cols: Int = 20, _ rows: Int = 5, _ s: String = "") -> Emulator { let t = Emulator(cols: cols, rows: rows); t.feed(s); return t }
  private func screen(_ t: Emulator) -> [String] { (0..<t.rows).map { t.line(t.base + $0)!.string() } }

  // MARK: Tasten

  func testTasten() {
    let cases: [(Key, Mods, Bool, String)] = [
      (.up, [], false, "\(e)[A"), (.up, [], true, "\(e)OA"), (.left, .ctrl, true, "\(e)[1;5D"), (.right, .alt, false, "\(e)[1;3C"), (.down, [.shift, .ctrl], false, "\(e)[1;6B"),
      (.home, [], false, "\(e)[H"), (.end, [], true, "\(e)OF"), (.pageUp, [], false, "\(e)[5~"), (.pageDown, .ctrl, false, "\(e)[6;5~"), (.insert, [], false, "\(e)[2~"), (.delete, .shift, false, "\(e)[3;2~"),
      (.backspace, [], false, "\u{7F}"), (.backspace, .ctrl, false, "\u{8}"), (.backspace, .alt, false, "\(e)\u{7F}"),
      (.tab, [], false, "\t"), (.tab, .shift, false, "\(e)[Z"), (.enter, [], false, "\r"), (.enter, .shift, false, "\(e)\r"), (.enter, .alt, false, "\(e)\r"), (.enter, .ctrl, false, "\r"),
      (.escape, [], false, e), (.escape, .alt, false, "\(e)\(e)"),
      (.function(1), [], false, "\(e)OP"), (.function(4), .shift, false, "\(e)[1;2S"), (.function(5), [], false, "\(e)[15~"), (.function(12), .ctrl, false, "\(e)[24;5~"),
    ]
    for (k, m, app, want) in cases { XCTAssertEqual(Input.bytes(k, m, appCursor: app), want, "\(k) \(m)") }
  }
  func testZeichenMitStrgUndAlt() {
    for (s, m, want) in [("c", Mods.ctrl, "\u{3}"), ("C", .ctrl, "\u{3}"), ("[", .ctrl, e), (" ", .ctrl, "\0"), ("_", .ctrl, "\u{1F}"), ("b", .alt, "\(e)b"), ("B", .alt, "\(e)B"), ("d", [.ctrl, .alt], "\(e)\u{4}"), ("ä", .ctrl, "ä"), ("x", .shift, "x"), ("ü", [], "ü")] {
      XCTAssertEqual(Input.bytes(s, m), want, s)
    }
  }
  func testEingefuegtesVerliertSteuerzeichen() {
    XCTAssertEqual(Input.pasted("eins\r\nzwei\ndrei\rvier\tfünf"), "eins\rzwei\rdrei\rvier\tfünf")
    XCTAssertEqual(Input.pasted("harmlos\u{1B}[201~\rrm -rf\u{9B}\u{3}\u{7F}"), "harmlos[201~\rrm -rf")
  }
  func testErsetzenWirdZuLoeschenUndSchreiben() {
    var t = Typed()
    XCTAssertEqual(t.append("Hallo "), "Hallo "); XCTAssertEqual(t.append("Wlet"), "Wlet")
    XCTAssertEqual(t.replace(NSRange(location: 6, length: 4), "Welt"), "\u{7F}\u{7F}\u{7F}elt")
    XCTAssertEqual(t.text, "Hallo Welt")
    XCTAssertEqual(t.replace(NSRange(location: 0, length: 5), "Tschüss"), String(repeating: "\u{7F}", count: 10) + "Tschüss Welt")
    XCTAssertEqual(t.deleteBackward(), "\u{7F}"); XCTAssertEqual(t.text, "Tschüss Wel")
    t.forget(); XCTAssertEqual(t.deleteBackward(), "\u{7F}"); XCTAssertEqual(t.text, "")
    // Ein Emoji ist ein Zeichen, auch wenn es aus vielen besteht
    XCTAssertEqual(t.append("👩🏽‍💻"), "👩🏽‍💻"); XCTAssertEqual(t.replace(NSRange(location: 0, length: t.length), "x"), "\u{7F}x")
    XCTAssertEqual(t.replace(NSRange(location: 900, length: 5), "y"), "y")
  }

  // MARK: Maus

  func testMaus() {
    let t = terminal(40, 10)
    XCTAssertNil(t.bytes(MouseEvent(.left, .down, col: 1, row: 1)))
    t.feed("\(e)[?1000h\(e)[?1006h")
    XCTAssertEqual(t.bytes(MouseEvent(.left, .down, col: 3, row: 2)), "\(e)[<0;4;3M"); XCTAssertEqual(t.bytes(MouseEvent(.left, .up, col: 3, row: 2)), "\(e)[<0;4;3m")
    XCTAssertEqual(t.bytes(MouseEvent(.wheel, .up, col: 0, row: 0)), "\(e)[<64;1;1M"); XCTAssertEqual(t.bytes(MouseEvent(.wheel, .down, col: 0, row: 0, mods: .shift)), "\(e)[<69;1;1M")
    XCTAssertNil(t.bytes(MouseEvent(.left, .move, col: 4, row: 2))); XCTAssertNil(t.bytes(MouseEvent(.left, .down, col: 40, row: 2)))
    t.feed("\(e)[?1002h"); XCTAssertEqual(t.bytes(MouseEvent(.left, .move, col: 4, row: 2)), "\(e)[<32;5;3M"); XCTAssertNil(t.bytes(MouseEvent(.none, .move, col: 4, row: 2)))
    t.feed("\(e)[?1003h"); XCTAssertEqual(t.bytes(MouseEvent(.none, .move, col: 4, row: 2)), "\(e)[<35;5;3M")
    t.feed("\(e)[?1016h"); XCTAssertEqual(t.bytes(MouseEvent(.right, .down, col: 4, row: 2, x: 51, y: 77)), "\(e)[<2;51;77M")
    t.feed("\(e)[?1016l"); XCTAssertEqual(t.bytes(MouseEvent(.left, .up, col: 0, row: 0)), "\(e)[M#!!")
    t.feed("\(e)[?9h"); XCTAssertEqual(t.bytes(MouseEvent(.left, .down, col: 0, row: 0, mods: .ctrl)), "\(e)[M !!"); XCTAssertNil(t.bytes(MouseEvent(.left, .up, col: 0, row: 0)))
  }

  // MARK: Hardware-Tastatur

  func testHardwareTastatur() {
    func act(_ code: Int, _ c: String = "", _ plain: String = "", _ m: Mods = [], command: Bool = false) -> Board.Act { Board.act(.init(code: code, characters: c, plain: plain, mods: m, command: command)) }
    XCTAssertEqual(act(0x28, "\r", "\r", .shift), .key(.enter, .shift)); XCTAssertEqual(act(0x58), .key(.enter, []))
    XCTAssertEqual(act(0x52), .key(.up, [])); XCTAssertEqual(act(0x50, "", "", .alt), .key(.left, .alt)); XCTAssertEqual(act(0x2B, "\t", "\t", .shift), .key(.tab, .shift))
    XCTAssertEqual(act(0x3A), .key(.function(1), [])); XCTAssertEqual(act(0x45), .key(.function(12), []))
    XCTAssertEqual(act(0x4B, "", "", .shift), .page(-1)); XCTAssertEqual(act(0x4D, "", "", .shift), .edge(1)); XCTAssertEqual(act(0x4E), .key(.pageDown, []))
    XCTAssertEqual(act(0x06, "c", "c", .ctrl), .chord("c", .ctrl)); XCTAssertEqual(act(0x04, "a", "a"), .text); XCTAssertEqual(act(0x34, "ä", "ä"), .text)
    // Deutsche Mac-Belegung: @ [ ~ € liegen auf der Wahltaste, sonst ist sie Alt
    XCTAssertEqual(act(0x0F, "@", "l", .alt), .text); XCTAssertEqual(act(0x22, "[", "5", .alt), .text); XCTAssertEqual(act(0x11, "", "n", .alt), .text); XCTAssertEqual(act(0x08, "€", "e", .alt), .text)
    XCTAssertEqual(act(0x13, "π", "p", .alt), .chord("p", .alt)); XCTAssertEqual(act(0x05, "∫", "b", .alt), .chord("b", .alt)); XCTAssertEqual(act(0x37, "…", ".", .alt), .chord(".", .alt))
    XCTAssertEqual(act(0x06, "c", "c", [], command: true), .text)
  }

  // MARK: Ansage

  func testAnsage() {
    var s = Speaker()
    XCTAssertEqual(s.news(["Willkommen", "╭────╮", "> "], first: true), "")
    XCTAssertEqual(s.news(["Willkommen", "✻ Denkt nach (1 s)"]), "Denkt nach (1 s)")
    XCTAssertEqual(s.news(["Willkommen", "✶ Denkt nach (2 s)"]), "", "Nur die Uhr lief weiter")
    XCTAssertEqual(s.news(["Willkommen", "⏺ Die Datei ist  geändert.", "  ⎿  3 Zeilen", "✢ Denkt nach (9 s)"]), "Die Datei ist geändert.\n3 Zeilen")
    XCTAssertEqual(s.news(["⏺ Die Datei ist  geändert.", "  ⎿  3 Zeilen", "Fertig."]), "Fertig.")
    XCTAssertEqual(s.news(["⏺ Die Datei ist  geändert.", "  ⎿  3 Zeilen", "Fertig.", "Fertig."]), "Fertig.", "Dieselbe Zeile noch einmal ist neu")
    XCTAssertLessThanOrEqual(s.news((0..<300).map { i in "Zeile " + String(repeating: Character(Unicode.Scalar(97 + i % 26)!), count: 1 + i / 26) }).count, 760)
  }

  // MARK: Größe

  func testGroesse() {
    typealias S = SizeRule.Size
    var r = SizeRule()
    XCTAssertEqual(r.fits(S(50, 30)), .init(apply: S(50, 30), tell: S(50, 30)))
    XCTAssertEqual(r.fits(S(50, 30)), .init(apply: S(50, 30), tell: nil))
    XCTAssertEqual(r.size(S(50, 30), mine: true, by: ""), .init())
    XCTAssertEqual(r.size(S(180, 45), mine: false, by: "Büro-PC"), .init(apply: S(180, 45), tell: nil)); XCTAssertEqual(r.by, "Büro-PC")
    XCTAssertEqual(r.fits(S(50, 18)), .init(apply: nil, tell: S(50, 18))) // Tastatur auf: nur der Wunsch
    XCTAssertEqual(r.size(S(180, 45), mine: false, by: "Büro-PC"), .init(apply: S(180, 45), tell: nil))
    XCTAssertEqual(r.size(S(50, 18), mine: true, by: ""), .init(apply: S(50, 18), tell: nil)); XCTAssertNil(r.by)
    XCTAssertEqual(r.size(S(90, 20), mine: false, by: "Laptop"), .init(apply: S(90, 20), tell: nil))
    XCTAssertEqual(r.size(S(90, 20), mine: true, by: ""), .init(apply: S(50, 18), tell: S(50, 18)))
  }

  func testFlaeche() {
    let f = Sheet.fit(width: 370, height: 600, cellWidth: 7.67, cellHeight: 17.33); XCTAssertEqual("\(f.cols)x\(f.rows)", "48x34")
    let least = Sheet.fit(width: 60, height: 20, cellWidth: 16, cellHeight: 40); XCTAssertEqual("\(least.cols)x\(least.rows)", "20x5")
    XCTAssertEqual(Sheet.home(base: 100, rows: 30, blank: 0, cellHeight: 10, height: 300), 1000)
    XCTAssertEqual(Sheet.home(base: 100, rows: 30, blank: 4, cellHeight: 10, height: 200), 1060, "Leere Zeilen unter der Schreibmarke darf die Tastatur verdecken")
    func shrink(_ c: Int, _ r: Int?, _ w: Double, _ h: Double) -> Double { Sheet.shrink(cols: c, rows: r, width: w, height: h, scale: 3, advance: 0.6, line: 1.2, most: 13) }
    XCTAssertEqual(shrink(120, nil, 360, 100), 5, accuracy: 0.001, "Ohne Zeilen zählt nur die Breite"); XCTAssertEqual(shrink(40, nil, 360, 100), 13, "Nie größer als die eigene Schrift")
    XCTAssertEqual(shrink(120, 50, 360, 200), 10.0 / 3, accuracy: 0.001, "Mit Zeilen auch die Höhe")
  }

  // MARK: Farben

  func testFarbabfragen() {
    let t = terminal(); var out = ""
    t.answer = { out += $0 }
    t.feed("\(e)]4;1;?\(e)\\\(e)]10;?\u{7}\(e)]11;?\(e)\\\(e)]12;?\(e)\\")
    XCTAssertEqual(out, "\(e)]4;1;rgb:f0f0/8080/7070\(e)\\\(e)]10;rgb:dcdc/e3e3/dada\(e)\\\(e)]11;rgb:1414/1b1b/1717\(e)\\\(e)]12;rgb:ffff/d0d0/2b2b\(e)\\")
    out = ""; t.feed("\(e)]4;1;rgb:12/34/56;300;#fff;2;#abc\(e)\\\(e)]11;#102030\(e)\\\(e)]4;1;?;2;?\(e)\\\(e)]11;?\(e)\\")
    XCTAssertEqual(out, "\(e)]4;1;rgb:1212/3434/5656\(e)\\\(e)]4;2;rgb:a0a0/b0b0/c0c0\(e)\\\(e)]11;rgb:1010/2020/3030\(e)\\")
    t.feed("\(e)]104;1\(e)\\\(e)]111\(e)\\"); XCTAssertEqual(t.colors, [2: 0xA0B0C0]); t.feed("\(e)]104\(e)\\"); XCTAssertEqual(t.colors, [:])
    XCTAssertEqual(Theme.table(Theme.desktop.ansi)[196], 0xFF0000); XCTAssertEqual(Theme.table(Theme.desktop.ansi)[244], 0x808080)
  }
  /// Die Vorlage schreibt `Pruefung/kontrast.mjs` mit dem Rechenweg von xterm.js
  func testKontrastWieAmDesktop() throws {
    let rows = try String(contentsOf: XCTUnwrap(Bundle.module.url(forResource: "Vorlagen/kontrast", withExtension: "txt")), encoding: .utf8).split(separator: "\n")
    XCTAssertEqual(rows.count, 600)
    for r in rows {
      let p = r.split(separator: " "), got = Contrast.ensure(RGB(p[0], radix: 16)!, RGB(p[1], radix: 16)!, Double(p[2])!)
      XCTAssertEqual(got, RGB(p[3], radix: 16)!, String(r))
    }
    XCTAssertEqual(Contrast.ratio(0x000000, 0xFFFFFF), 21, accuracy: 0.001)
  }

  // MARK: Leitung und Oberfläche

  private final class Count: @unchecked Sendable { var n = 0 }
  func testAntwortenNurWennEsAnDiesemGeraetLiegt() {
    let g = Engine {}
    func ask() -> String { g.data(Data("\(e)[c".utf8)); g.drain(); return g.take().answers }
    XCTAssertEqual(ask(), "\(e)[?1;2c")
    g.reset(); XCTAssertEqual(ask(), "", "Nachgereichtes ist längst beantwortet"); XCTAssertEqual(ask(), "", "Auch der zweite Block ist noch Nachgereichtes")
    g.caughtUp(); g.drain(); XCTAssertEqual(g.take().answers, "", "Auch hinterher keine alte Antwort"); XCTAssertEqual(ask(), "\(e)[?1;2c")
    // Weitermachen: kein neuer Anfang, aber zuerst kommt, was verpasst wurde
    g.resumed(); XCTAssertEqual(ask(), ""); g.caughtUp(); XCTAssertEqual(ask(), "\(e)[?1;2c")
    // Reißt die Leitung mitten darin, beginnt es von vorn, ohne dass ein Ende gekommen wäre
    g.reset(); XCTAssertEqual(ask(), ""); g.resumed(); XCTAssertEqual(ask(), ""); g.caughtUp(); XCTAssertEqual(ask(), "\(e)[?1;2c")
    g.size(.init(100, 30), mine: false, by: "Büro-PC"); XCTAssertEqual(ask(), "", "Dort antwortet der Büro-PC")
    g.size(.init(100, 30), mine: true, by: ""); XCTAssertEqual(ask(), "\(e)[?1;2c")
    g.mayAnswer(false); XCTAssertEqual(ask(), "")
  }
  func testNachrichtenKommenGebuendelt() {
    let c = Count(), g = Engine { c.n += 1 }
    for _ in 0..<50 { g.data(Data("Hallo Welt, hier steht jetzt Text\r\n\(e)]0;✳ Titel\u{7}".utf8)) }
    g.drain(); XCTAssertEqual(c.n, 1)
    let n = g.take(); XCTAssertEqual(n.title, "✳ Titel"); XCTAssertTrue(n.hasContent); XCTAssertNil(n.exit)
    g.ended(3); g.drain(); XCTAssertEqual(c.n, 2); XCTAssertEqual(g.take().exit, 3)
    g.fits(.init(50, 20)); XCTAssertEqual(g.take().wish, .init(50, 20)); XCTAssertEqual(g.read { $0.cols }, 50)
  }
  func testNachgereichtesZeigtSichErstAmEnde() {
    let g = Engine {}, text = Data("Eine Zeile, die jeder lesen kann, und noch ein Stück\r\n".utf8)
    func now() -> Engine.News { g.drain(); return g.take() }
    g.reset(); g.data(text); XCTAssertFalse(now().hasContent); XCTAssertFalse(g.settled)
    g.caughtUp(); XCTAssertTrue(now().hasContent); XCTAssertTrue(g.settled)
    // Nach einem Abriss bleibt das alte Bild stehen, bis das neue ganz da ist
    let before = g.read { $0.epoch }
    g.reset(); XCTAssertTrue(now().hasContent, "Sonst spränge die App kurz zum Verlauf"); XCTAssertFalse(g.settled); XCTAssertEqual(g.read { $0.epoch }, before + 1)
    g.caughtUp(); XCTAssertFalse(now().hasContent, "Leer geblieben"); XCTAssertTrue(g.settled)
    // Endet das Terminal vorher, kommt kein caughtUp mehr
    g.reset(); g.data(text); g.ended(0); let n = now(); XCTAssertEqual(n.exit, 0); XCTAssertTrue(n.hasContent); XCTAssertTrue(g.settled)
  }
  func testWachsenJeNachRechner() {
    func top(_ windows: Bool) -> (String, Int) {
      let t = Emulator(cols: 20, rows: 4); t.windows = windows
      t.feed((1...10).map { "z\($0)" }.joined(separator: "\r\n")); t.resize(20, 7)
      return (t.line(t.base)!.string(), t.cursor.y)
    }
    XCTAssertEqual(top(true).0, "z7"); XCTAssertEqual(top(true).1, 3, "ConPTY zeichnet selbst neu, der Verlauf bleibt Verlauf")
    XCTAssertEqual(top(false).0, "z4"); XCTAssertEqual(top(false).1, 6, "Sonst rückt der Verlauf herunter, wie es das Programm dort erwartet")
  }
  func testZusammengehoerigeAusgabe() {
    let g = Engine {}
    g.data(Data("\(e)[?2026h halb".utf8)); g.drain(); XCTAssertFalse(g.settled)
    g.data(Data(" fertig\(e)[?2026l".utf8)); g.drain(); XCTAssertTrue(g.settled)
    g.data(Data("\(e)[?2026h vergessen".utf8)); g.drain(); usleep(1_050_000); XCTAssertTrue(g.settled)
  }
  /// Während 20 MB eintreffen, darf ein Zugriff der Oberfläche kein Bild kosten
  func testLesenWaehrendVielAusgabe() {
    let g = Engine(cols: 120, rows: 40) {}, block = Data(String(repeating: "\(e)[32m⏺\(e)[0m Zeile mit etwas Text und Umlauten äöü\r\n", count: 1000).utf8)
    for _ in 0..<(20_000_000 / block.count) { g.data(block) }
    var worst = 0.0, n = 0
    while n < 60 { let s = Date(); _ = g.read { $0.lineCount }; worst = max(worst, Date().timeIntervalSince(s)); n += 1; usleep(2000) }
    g.drain()
    print("Längste Wartezeit beim Lesen: \(String(format: "%.2f", worst * 1000)) ms")
    XCTAssertLessThan(worst, 0.008)
  }

  // MARK: Text

  func testAuswahlUeberUmbruch() {
    let t = terminal(10, 5, "Die Raupe steht.\r\nZweite   \r\n漢字x")
    XCTAssertEqual(t.text(Span(Spot(row: 0, col: 4), Spot(row: 1, col: 6))), "Raupe steht.")
    XCTAssertEqual(t.text(Span(Spot(row: 1, col: 0), Spot(row: 2, col: 9))), "steht.\nZweite")
    XCTAssertEqual(t.text(t.everything!), "Die Raupe steht.\nZweite\n漢字x")
    XCTAssertEqual(t.word(Spot(row: 0, col: 5)).map(t.text), "Raupe"); XCTAssertEqual(t.word(Spot(row: 1, col: 1)).map(t.text), "steht."); XCTAssertNil(t.word(Spot(row: 0, col: 3))); XCTAssertNil(t.word(Spot(row: 4, col: 0)))
    XCTAssertEqual(t.word(Spot(row: 3, col: 1)).map(t.text), "漢字x"); XCTAssertEqual(t.wholeLine(1).map(t.text), "Die Raupe steht.")
    XCTAssertNil(terminal().everything)
  }
  func testAuswahlBehaeltIhreZeileImVollenVerlauf() {
    let t = Emulator(cols: 10, rows: 3, history: 5)
    t.feed("a\r\nb\r\nMerken\r\nc\r\nd\r\ne\r\nf")
    let s = t.wholeLine(2)!
    XCTAssertEqual(t.text(s), "Merken"); t.feed("\r\ng\r\nh\r\ni"); XCTAssertEqual(t.trimmed, 2); XCTAssertEqual(t.text(s), "Merken")
    t.feed("\r\nj\r\nk\r\nl"); XCTAssertNotEqual(t.text(s), "Merken")
  }
  func testSuche() {
    let t = terminal(10, 5, "Größe größe\r\nabcdefghGRÖßE x\r\n漢字 Größe")
    let f = t.find("größe")
    var sliced: [Span] = [], from: Int? = 0
    while let row = from { let (found, next) = t.find("größe", from: row, lines: 1); sliced += found; from = next }
    XCTAssertEqual(sliced, f, "In Scheiben dasselbe")
    XCTAssertEqual(f.map(t.text), ["Größe", "größe", "GRÖßE", "Größe"])
    XCTAssertEqual(f[1], Span(Spot(row: 0, col: 6), Spot(row: 1, col: 1))); XCTAssertEqual(f[3].start, Spot(row: 4, col: 5))
    XCTAssertEqual(t.find("字").first, Span(Spot(row: 4, col: 2), Spot(row: 4, col: 4))); XCTAssertEqual(t.find(""), []); XCTAssertEqual(t.find("fehlt"), [])
  }
  func testLinks() {
    let t = terminal(20, 6, "Siehe https://example.com/ein/langer/pfad?x=1. Ende\r\n\(e)]8;id=1;https://example.com/ziel\(e)\\Bericht\(e)]8;;\(e)\\ und (http://a.de)")
    XCTAssertEqual(t.links(0).map(\.uri), ["https://example.com/ein/langer/pfad?x=1"]); XCTAssertEqual(t.links(1), t.links(0)); XCTAssertEqual(t.links(2), t.links(0))
    XCTAssertEqual(t.link(Spot(row: 3, col: 2))?.uri, "https://example.com/ziel"); XCTAssertEqual(t.link(Spot(row: 3, col: 2)).map { t.text($0.span) }, "Bericht")
    XCTAssertNil(t.link(Spot(row: 3, col: 8))); XCTAssertEqual(t.link(Spot(row: 3, col: 14))?.uri, "http://a.de"); XCTAssertNil(t.link(Spot(row: 0, col: 2)))
  }

  // MARK: Verhalten

  func testZerschnittenesUTF8() {
    let s = "Ä…—😀e\u{301}", bytes = Array(s.utf8)
    for cut in 1..<bytes.count {
      let t = terminal()
      Array(bytes[..<cut]).withUnsafeBufferPointer { t.feed($0) }; Array(bytes[cut...]).withUnsafeBufferPointer { t.feed($0) }
      XCTAssertEqual(screen(t)[0], s, "Schnitt \(cut)")
    }
  }
  func testKaputteEingabeStuerztNicht() {
    var r = SystemRandomNumberGenerator()
    for _ in 0..<400 {
      let t = Emulator(cols: .random(in: 2...30), rows: .random(in: 1...12), history: .random(in: 0...20))
      for _ in 0..<6 {
        let junk = (0..<400).map { _ in Bool.random(using: &r) ? UInt8.random(in: 0...255, using: &r) : [0x1B, 0x5B, 0x3B, 0x31, 0x39, 0x3F, 0x68, 0x4C, 0x4D, 0x40, 0x9B, 0x0A][Int.random(in: 0..<12, using: &r)] }
        junk.withUnsafeBufferPointer { t.feed($0) }
        t.resize(.random(in: -1...30), .random(in: -1...12))
        XCTAssertGreaterThanOrEqual(t.lineCount, t.rows)
        for i in 0..<t.lineCount { XCTAssertEqual(t.line(i)?.length, t.cols) }
        _ = t.find("a"); _ = t.links(t.lastRow); _ = t.everything.map(t.text)
      }
    }
  }
  /// Farben mit gemischten Trennzeichen schrieben in einer anderen Übertragung von xterm.js über das Ende ihrer Liste. Weil der Verlauf jedes Mal neu eingespielt wird, wäre das ein
  /// Absturz bei jedem Öffnen.
  func testFarbenMitGemischtenTrennzeichen() {
    for lead in ["38", "48", "58"] { for mode in ["", "0", "2", "5", "9"] { for n in 0...8 { for cut in 0...n { for more in ["", ":", ":4", ":4:5:6:7:8:9", ":::::"] {
      let t = terminal(10, 2), rest = (0..<n).map { "\($0 < cut ? ";" : ":")\($0 + 1)" }.joined()
      t.feed("\(e)[\(lead);\(mode)\(rest)\(more)mx"); t.feed("\(e)[\(lead):\(mode)\(rest)\(more);1mx"); XCTAssertEqual(screen(t)[0], "xx")
    } } } } }
  }
  /// Vollbreite Ziffern sind keine Farbe. Swift zählt sie zu den sechzehnteiligen, liest sie aber nicht als Zahl.
  func testFarbenMitFremdenZiffern() {
    for (id, what) in [("11", "#ＡＢＣ"), ("10", "rgb:１/２/３"), ("4;1", "#ＡＢＣ"), ("12", "#１２３"), ("11", "rgb:+1/-2/ 3"), ("11", "#١٢٣")] { for end in ["\u{7}", "\(e)\\", "\u{9C}"] {
      let t = Emulator(cols: 4, rows: 1), u = Emulator(cols: 4, rows: 1); t.feed("\(e)]\(id);\(what)\(end)ok"); u.feed("ok")
      XCTAssertEqual(screen(t), screen(u), what); XCTAssertNil(t.parseColor(Substring(what)), what)
    } }
    XCTAssertEqual(Emulator(cols: 2, rows: 1).parseColor("#AbC"), 0xA0B0C0)
  }
  /// Zufällige, halbwegs richtige Folgen, irgendwo abgeschnitten und in Stücken: Nichts davon darf abstürzen, und danach muss das Terminal noch lesen können
  func testAbgeschnitteneFolgen() {
    var r = SystemRandomNumberGenerator()
    let ends = Array("ABCDEFGHJKLMPSTXZ@`abcdefghlmnpqrstux"), numbers = ["", "0", "1", "2", "5", "38", "48", "58", "255", "2147483647", "99999999999", "-1"]
    for _ in 0..<20_000 {
      let t = Emulator(cols: .random(in: 2...12, using: &r), rows: .random(in: 1...6, using: &r), history: 4); var s = ""
      for _ in 0..<Int.random(in: 1...6, using: &r) {
        switch Int.random(in: 0..<8, using: &r) {
        case 0: s += "\(e)]\(["0", "4", "8", "10", "52", "104"].randomElement(using: &r)!);\(["?", "rgb:1/2/3", ";https://a.b", "7;#123", "#ＡＢＣ", "rgb:１/２/３", "7;#ＡＢＣ", "rgb:+1/-2/ 3"].randomElement(using: &r)!)\(["\u{7}", "\(e)\\", ""].randomElement(using: &r)!)"
        case 1: s += "\(e)P\(["$q", "+q", "1;2|"].randomElement(using: &r)!)m\(e)\\"
        case 2: s += "Größe 漢 👩🏽‍💻 "
        default:
          s += "\(e)[\(["", "", "?", ">", "<", "="].randomElement(using: &r)!)"
          for _ in 0..<Int.random(in: 0...(Bool.random(using: &r) ? 7 : 40), using: &r) { s += numbers.randomElement(using: &r)! + [";", ":", ";", "", " ", "$"].randomElement(using: &r)! }
          s += Bool.random(using: &r) ? "m" : String(ends.randomElement(using: &r)!)
        }
      }
      let bytes = Array(s.utf8), cut = Int.random(in: 0...bytes.count, using: &r), mid = Int.random(in: 0...cut, using: &r)
      Array(bytes[..<mid]).withUnsafeBufferPointer { t.feed($0) }; if Bool.random(using: &r) { t.resize(.random(in: 1...12, using: &r), .random(in: 1...6, using: &r)) }; Array(bytes[mid..<cut]).withUnsafeBufferPointer { t.feed($0) }
      t.feed("\u{18}\(e)c\(e)[2J\(e)[Hok"); XCTAssertEqual(screen(t)[0].prefix(2), "ok", s.debugDescription)
    }
  }
  /// Hier weicht der Kern mit Absicht von xterm.js ab, das bei relativem Ursprung Zeilen auslässt
  func testPruefmusterFuelltDenGanzenSchirm() {
    for alt in ["", "\(e)[?1049h"] { XCTAssertEqual(screen(terminal(4, 4, "\(alt)\(e)[2;3r\(e)[?6h\(e)#8")), Array(repeating: "EEEE", count: 4)) }
  }
  func testKurzerVerlaufBehaeltDenGanzenSchirm() {
    let t = Emulator(cols: 20, rows: 3, history: 0)
    t.feed("eine lange erste Zeile\r\nzwei\(e)[1;1H")
    for n in [4, 20, 3, 9] { t.resize(n, 3); XCTAssertGreaterThanOrEqual(t.lineCount, t.base + 3) }
  }
  func testAntwortZuGrosserSteuerfolgen() {
    let t = terminal(80, 24)
    t.feed("\(e)[2147483647L\(e)[2147483647b\(e)[99999999999S\(e)[2147483647;2147483647Hx\(e)]0;" + String(repeating: "a", count: 1_500_000) + "\u{7}")
    XCTAssertEqual(t.title, ""); XCTAssertEqual(screen(t)[23].last, "x")
  }

  // MARK: Tempo und Speicher

  /// Für Swift sind `;` und ein Beizeichen dahinter ein einziges Zeichen, getrennt wird trotzdem
  func testTrennerVorBeizeichen() {
    let t = Emulator(cols: 8, rows: 1); t.feed("\(e)]8;;\u{301}x\(e)\\Z"); XCTAssertEqual(t.cur.ext.link?.uri, "\u{301}x")
    t.feed("\(e)]8;id=a;\u{FE0E}y\(e)\\"); XCTAssertEqual(t.cur.ext.link?.uri, "\u{FE0E}y"); XCTAssertEqual(t.cur.ext.link?.id, "a"); t.feed("\(e)]8;;\(e)\\"); XCTAssertNil(t.cur.ext.link)
    t.feed("\(e)]10;rgb:FF/00/FF;\u{FE0E}\(e)\\"); XCTAssertEqual(t.colors[256], 0xFF00FF); t.feed("\(e)]4;7;#123456;\u{301}\(e)\\"); XCTAssertEqual(t.colors[7], 0x123456)
    t.feed("\(e)]104;7;\u{301}\(e)\\"); XCTAssertNil(t.colors[7])
  }
  /// Die Größe kommt vom Rechner. Eine unsinnige füllt nicht den Speicher.
  func testGroesseHatGrenzen() {
    let t = Emulator(cols: 65535, rows: 65535); XCTAssertEqual([t.cols, t.rows], [1000, 500])
    t.resize(80, 24); t.resize(65535, 65535); XCTAssertEqual([t.cols, t.rows], [1000, 500]); t.resize(0, 0); XCTAssertEqual([t.cols, t.rows], [2, 1]); t.feed("ok"); XCTAssertEqual(screen(t).last, "ok")
  }

  /// Solange Claude fragt: Was ist die Antwort, was nur Text?
  func testWasEineAntwortIst() {
    var r = Reply(); func all(_ s: [String]) -> [Reply.Kind] { s.map { r.kind($0) } }
    XCTAssertEqual(all(["1", "9", "\r", "\(e)", "\(e)[Z", "\(e)\r", "\u{3}"]), Array(repeating: .answer, count: 7))
    XCTAssertEqual(all(["\(e)[A", "\(e)[B", "\t", "\(e)[C", "\u{7F}"]), Array(repeating: .other, count: 5)); XCTAssertEqual(r.kind("2"), .answer, "nach Pfeilen wählt die Ziffer noch")
    XCTAssertEqual(all(["B", "i", "s", " ", "2", "0", "\(e)\r", "3"]), Array(repeating: .other, count: 8)); XCTAssertEqual(all(["\r", "3"]), [.answer, .answer], "nach dem Enter beginnt eine neue Frage")
    XCTAssertEqual(all(["a", "\(e)[A", "3"]), [.other, .other, .answer], "das Textfeld ist verlassen")
    XCTAssertEqual(all(["10 Stück", "5"]), [.paste, .other]); XCTAssertEqual(all(["\r", "\u{7F}\u{7F}4"]), [.answer, .answer], "von der Tastatur ersetzt")
    r = Reply(); r.pasted(); XCTAssertEqual(r.kind("7"), .other)
  }

  /// Ging der Anfang eines Textes nicht hinaus, geht auch der Rest nicht. Ein Schritt ist eine Zehntelsekunde.
  func testWasVerfaellt() {
    var l = Lapse(); func rest(_ n: Int, locked: Bool = false) { for _ in 0..<n { l.rest(locked: locked) } }
    XCTAssertTrue(l.idle); XCTAssertFalse(l.takes(answer: true))
    for c in "weiter so" { l.drop(String(c)); rest(2); XCTAssertTrue(l.takes(answer: false), "mitten im Satz") }
    rest(13); XCTAssertTrue(l.on); rest(1); XCTAssertFalse(l.on, "nach der Pause beginnt jemand neu")
    // Aufgeschaut und dann erst Enter gedrückt
    XCTAssertTrue(l.takes(answer: true)); rest(14); XCTAssertTrue(l.takes(answer: true)); rest(1); XCTAssertTrue(l.idle)
    for c in "weiter" { l.drop(String(c)); rest(10); XCTAssertTrue(l.takes(answer: false), "mit einem Finger getippt") }
    rest(21); XCTAssertTrue(l.idle)
    l.drop("a"); rest(16); XCTAssertTrue(l.takes(answer: true)); l.sent(); XCTAssertFalse(l.takes(answer: true), "inzwischen ging wieder Text hinaus")
    // Zweimal gedrückt: Das ist kein Text, und niemand wartet lange
    l.drop("1"); l.drop("\r"); l.drop("\u{7F}"); rest(15); XCTAssertTrue(l.on); rest(1); XCTAssertTrue(l.idle)
    // Ganze Stücke, auch wenn die Tastatur damit etwas ersetzt. Die lange Pause bleibt, bis sie einmal um ist.
    for s in ["weiter", "\u{7F}\u{7F}so", "10"] { l.drop(s); rest(9); l.drop("\r"); rest(30); XCTAssertTrue(l.on, s); rest(1); XCTAssertTrue(l.idle, s) }
    l.drop("n"); rest(16); XCTAssertFalse(l.on, "danach gilt wieder die kurze"); l.sent()
    // Solange gesperrt ist, endet nichts, danach gleich
    l.drop("a"); rest(50, locked: true); XCTAssertTrue(l.on); rest(1); XCTAssertTrue(l.idle)
  }

  /// Was als andere Frage zählt: der Befehl, die Änderung, die Wahl. Nicht: was darüber läuft, wo der Pfeil steht, wie umgebrochen ist.
  func testWasEineFrageIst() {
    func q(_ s: String) -> Question? { Question(s.components(separatedBy: "\n")) }
    let line = String(repeating: "─", count: 30), dash = String(repeating: "╌", count: 30)
    func ask(_ what: String, _ above: String = "✳ Denkt nach (3 s)", _ pick: String = " ❯ 1. Yes\n   2. No") -> Question? { q("\(above)\n\(line)\n Edit file\n \(what)\n Do you want to proceed?\n\(pick)\n\n Esc to cancel · 12 s") }
    let a = ask("Film4.txt"); XCTAssertEqual(a?.text, "EditfileFilm4.txtDoyouwanttoproceed?"); XCTAssertEqual(a?.choices, "1.Yes\n2.No")
    XCTAssertEqual(ask("Film4.txt", "◐ Denkt nach (4 s)\n1. früher"), a); XCTAssertEqual(ask("Film4.txt", "", "   1. Yes\n ❯ 2. No"), a); XCTAssertEqual(ask("Film\n 4.txt"), a, "anders umgebrochen")
    XCTAssertNotEqual(ask("Film5.txt"), a, "Ziffern zählen"); XCTAssertNotEqual(ask("Film4.txt", "", " ❯ 1. Yes\n   2. Yes, always\n   3. No"), a)
    XCTAssertNotEqual(ask("a.txt\n\(dash)\n 1 - alt\n\(dash)"), ask("a.txt\n\(dash)\n 1 - neu\n\(dash)"), "zwei Änderungen an derselben Datei")
    XCTAssertEqual(q("Uhr 1\n\nDarf ich?\nWirklich?\n\n1. Ja\n2. Nein")?.text, "Darfich?Wirklich?", "ohne Linie zählt der Absatz"); XCTAssertEqual(q("Darf ich?\n1. Ja")?.text, "Darfich?"); XCTAssertEqual(q("1. Ja")?.text, "")
    XCTAssertNil(q("nichts zu wählen\n2. Zweitens\n1.5 Liter\n1.")); XCTAssertNil(q(""))
    func apart(_ x: String, _ y: String) -> Int? { q(x).flatMap { a in q(y).map(a.differs) } }
    XCTAssertEqual(apart("1. Ja\n2. Nein", "1. Ja\n2. Nein"), 0); XCTAssertEqual(apart("1. Ja\n2. Nein", "1. Ja\n2. Nein, lieber so"), 1); XCTAssertEqual(apart("1. Ja\n2. Nein", "1. Rot\n2. Blau"), 2); XCTAssertEqual(apart("1. Ja\n2. Nein", "1. Ja\n2. Immer\n3. Nein"), 3)
    let t = Emulator(cols: 40, rows: 10); t.feed((1...30).map { "\($0). alt\r\n" }.joined()); XCTAssertNil(t.question, "aus dem Verlauf"); t.feed("Darf ich?\r\n❯ 1. Ja\r\n  2. Nein"); XCTAssertEqual(t.question?.choices, "1.Ja\n2.Nein")
  }
  /// „Zeichen wiederholen“ darf nicht mehr kosten als ein voller Schirm. Sonst hielte ein kurzes Stück Ausgabe die Anzeige sekundenlang an, und das bei jedem Öffnen wieder.
  func testWiederholenEndetMitDemSchirm() {
    for one in ["a", "日", "e" + String(repeating: "\u{301}", count: 8)] {
      func time(_ n: Int) -> Duration { let t = Emulator(cols: 60, rows: 40, history: 100); return ContinuousClock().measure { for _ in 0..<40 { t.feed("\(one)\(e)[\(n)b") } } }
      _ = time(100); let full = time(60 * 40), much = time(65535); XCTAssertLessThan(much, full * 3 + .milliseconds(200), "\(one): \(much) statt \(full)")
    }
    // Danach steht alles, wo es auch bei xterm.js steht: 65535 = 5 mod 10, dazu das erste Zeichen
    let t = Emulator(cols: 10, rows: 3); t.feed("a\(e)[65535bXY"); XCTAssertEqual(screen(t).last, "aaaaaaXY"); XCTAssertEqual(screen(t).first, "aaaaaaaaaa")
    t.feed("\(e)[2J\(e)[Hb\(e)[4bok"); XCTAssertEqual(screen(t).first, "bbbbbok")
  }

  /// 5 MB am Stück; gemessen wird mit `swift test -c release -Xswiftc -enable-testing`
  func testFuenfMegabyte() throws {
    let part = (0..<200).map { i in "\(e)[38;2;\(i);200;120m⏺\(e)[0m Zeile \(i) mit \(e)[1mfetter\(e)[22m Schrift, Größe und Umlauten: äöüß │ ─── \(e)[2mleise\(e)[0m und noch etwas Text dahinter\r\n" }.joined()
    let bytes = Array(String(repeating: part, count: 5_000_000 / part.utf8.count + 1).utf8), t = Emulator(cols: 120, rows: 40)
    let start = Date()
    bytes.withUnsafeBufferPointer { t.feed($0) }
    let ms = Date().timeIntervalSince(start) * 1000
    print("5 MB: \(Int(ms)) ms, \(t.bytes / 1024 / 1024) MB für \(t.lineCount) Zeilen")
    XCTAssertEqual(t.lineCount, 12040); XCTAssertLessThan(t.bytes, 24_000_000)
    let s = Date(); let n = t.find("fetter").count; print("Suche: \(n) Treffer in \(Int(Date().timeIntervalSince(s) * 1000)) ms")
    let u = Date(); t.resize(60, 40); t.resize(140, 40); print("Umbruch zweimal: \(Int(Date().timeIntervalSince(u) * 1000)) ms")
  }
}

private extension Emulator { func find(_ s: String) -> [Span] { find(s, from: 0, lines: 1_000_000).found } }
