import UIKit
import TerminalKern
import XCTest
@testable import WerkbankTerminal

/// Die Ansicht ohne Finger: was aus Eingaben an Bytes wird, wann welche Größe hinausgeht, wohin gerollt wird
@MainActor final class AnsichtTests: XCTestCase {
  final class Out: TerminalOutput {
    var sent = "", pasted: [String] = [], sizes: [String] = [], took = 0, links: [String] = [], fonts: [Double] = [], files = 0
    func write(_ t: String) { sent += t }
    /// Der PC am anderen Ende: Er antwortet, wann die Prüfung es will
    var answers: [String] = [], back: CheckedContinuation<Bool, Never>?
    func answer(_ t: String) async -> Bool { sent += t; answers.append(t); return await withCheckedContinuation { back = $0 } }
    func arrived(_ ok: Bool = true) async { while back == nil { await Task.yield() }; back?.resume(returning: ok); back = nil; try? await Task.sleep(for: .milliseconds(30)) }
    func paste(_ t: String, bracketed: Bool) { pasted.append((bracketed ? "[" : "") + t) }
    func resize(cols: Int, rows: Int) { sizes.append("\(cols)x\(rows)") }
    func takeSize() { took += 1 }
    func open(link: String) { links.append(link) }
    func attach(_ i: [NSItemProvider]) { files += i.count }
    func fontSizeChanged(_ p: Double) { fonts.append(p) }
    func taken() -> String { defer { sent = "" }; return sent }
  }
  private var window: UIWindow!, out: Out!, model: TerminalModel!, pane: Pane!
  private let e = "\u{1b}"

  override func setUp() async throws {
    out = Out(); model = TerminalModel(output: out, fontSize: 13); model.language = "de"
    pane = Pane(model: model)
    window = UIWindow(windowScene: UIApplication.shared.connectedScenes.first as! UIWindowScene)
    let c = UIViewController(); window.rootViewController = c; window.frame = CGRect(x: 0, y: 0, width: 370, height: 640)
    pane.frame = c.view.bounds; pane.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    c.view.addSubview(pane); window.isHidden = false; window.layoutIfNeeded()
    await settle()
  }
  override func tearDown() async throws { window.isHidden = true; window = nil; pane = nil }
  private func settle(_ ms: Int = 150) async { model.engine.drain(); try? await Task.sleep(for: .milliseconds(ms)); window.layoutIfNeeded() }
  private func feed(_ s: String) async { model.data(Data(s.utf8)); await settle() }
  /// Eingefügtes geht erst nach einer Rückfrage beim PC hinaus. Unter Last dauert das länger als `settle`.
  private func pasted(_ n: Int) async { for _ in 0..<100 where out.pasted.count < n { await settle(30) } }
  private var typing: Typing { pane.subviews.compactMap { $0 as? Typing }.first! }
  private func screen(_ row: Int) -> String { model.engine.read { t in t.line(t.base + row)?.string() ?? "" } }

  // MARK: Eingabe

  func testTippenWischenUndErsetzen() {
    let t = typing
    t.insertText("h"); t.insertText("a"); XCTAssertEqual(out.taken(), "ha")
    t.insertText("llo "); t.insertText("Wlet"); XCTAssertEqual(out.taken(), "llo Wlet")
    // Die Tastatur nimmt einen anderen Vorschlag: Ersetzung am Ende
    let end = t.endOfDocument, from = t.position(from: end, offset: -4)!
    XCTAssertEqual(t.text(in: t.textRange(from: from, to: end)!), "Wlet")
    t.replace(t.textRange(from: from, to: end)!, withText: "Welt")
    XCTAssertEqual(out.taken(), "\u{7F}\u{7F}\u{7F}elt")
    XCTAssertEqual(t.text(in: t.textRange(from: t.beginningOfDocument, to: t.endOfDocument)!), "hallo Welt")
    t.insertText("äöüß€"); XCTAssertEqual(out.taken(), "äöüß€")
    t.deleteBackward(); XCTAssertEqual(out.taken(), "\u{7F}")
    t.insertText("\n"); XCTAssertEqual(out.taken(), "\r"); XCTAssertEqual(t.offset(from: t.beginningOfDocument, to: t.endOfDocument), 0)
    t.deleteBackward(); XCTAssertEqual(out.taken(), "\u{7F}", "Auch ohne Gedächtnis löschen")
  }
  /// Riss die Leitung ab, kam das Getippte nicht an. Eine Ersetzung löschte sonst Zeichen, die von jemand anderem stammen.
  func testVerlorenesWirdNichtErsetzt() async {
    let t = typing, start = t.beginningOfDocument
    t.insertText("Wlet"); _ = out.taken(); let all = t.textRange(from: start, to: t.endOfDocument)!
    model.lost(); XCTAssertEqual(t.offset(from: start, to: t.endOfDocument), 0)
    t.replace(all, withText: "Welt"); XCTAssertEqual(out.taken(), "Welt", "löscht, was nie ankam")
    // Ohne Recht zu arbeiten nimmt niemand etwas an. Die Tastatur darf dann auch nicht glauben, es stünde da.
    model.canWork = false; t.insertText("weg"); XCTAssertEqual(out.taken(), ""); XCTAssertEqual(t.offset(from: start, to: t.endOfDocument), 0)
    model.canWork = true; t.insertText("da"); XCTAssertEqual(out.taken(), "da"); t.deleteBackward(); XCTAssertEqual(out.taken(), "\u{7F}")
  }
  func testEingabemethode() {
    let t = typing
    t.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0)); t.setMarkedText("にほん", selectedRange: NSRange(location: 3, length: 0))
    XCTAssertEqual(out.taken(), "", "Vorschläge gehören noch nicht dem Programm"); XCTAssertNotNil(t.markedTextRange)
    t.insertText("日本"); XCTAssertEqual(out.taken(), "日本"); XCTAssertNil(t.markedTextRange)
    t.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0)); t.insertText("é"); XCTAssertEqual(out.taken(), "é")
    t.setMarkedText("abc", selectedRange: NSRange(location: 3, length: 0)); t.unmarkText(); XCTAssertEqual(out.taken(), "abc")
    t.setMarkedText("x", selectedRange: NSRange(location: 1, length: 0)); t.deleteBackward(); XCTAssertEqual(out.taken(), ""); XCTAssertNil(t.markedTextRange)
  }
  func testDiktatMitAbsatzSchicktNichtAb() async {
    // Mehrere Zeilen warten, bis klar ist, ob das Programm sie sofort ausführte
    typing.insertText("Erster Absatz.\nZweiter."); await pasted(1); XCTAssertEqual(out.sent, ""); XCTAssertEqual(out.pasted, ["Erster Absatz.\rZweiter."])
    await feed("\(e)[?2004h"); typing.insertText("a\nb"); await pasted(2); XCTAssertEqual(out.pasted.last, "[a\rb")
  }
  /// So kommt ein Tastendruck von UIKit an; selbst herstellen lässt sich einer nur, indem man ihn nachbildet
  private final class FakeKey: UIKey {
    var code = UIKeyboardHIDUsage.keyboardA, flags = UIKeyModifierFlags(), typed = "", plain = ""
    override var keyCode: UIKeyboardHIDUsage { code }
    override var modifierFlags: UIKeyModifierFlags { flags }
    override var characters: String { typed }
    override var charactersIgnoringModifiers: String { plain }
  }
  private final class FakePress: UIPress {
    var k: FakeKey!
    override var key: UIKey? { k }
  }
  private func press(_ code: UIKeyboardHIDUsage) -> FakePress { let p = FakePress(); p.k = FakeKey(); p.k.code = code; return p }
  func testHardwareTasten() async {
    func hit(_ code: UIKeyboardHIDUsage, _ flags: UIKeyModifierFlags = [], _ typed: String = "", _ plain: String = "") -> String {
      let p = press(code); p.k.flags = flags; p.k.typed = typed; p.k.plain = plain
      typing.pressesBegan([p], with: nil); typing.pressesEnded([p], with: nil)
      return out.taken()
    }
    XCTAssertEqual(hit(.keyboardHome), "\(e)[H"); XCTAssertEqual(hit(.keyboardEnd), "\(e)[F")
    XCTAssertEqual(hit(.keyboardPageUp), "\(e)[5~"); XCTAssertEqual(hit(.keyboardPageDown), "\(e)[6~")
    XCTAssertEqual(hit(.keyboardDeleteForward), "\(e)[3~"); XCTAssertEqual(hit(.keyboardInsert), "\(e)[2~")
    XCTAssertEqual(hit(.keyboardEscape), e); XCTAssertEqual(hit(.keyboardReturnOrEnter, .shift, "\r", "\r"), "\(e)\r")
    XCTAssertEqual(hit(.keyboardF1), "\(e)OP"); XCTAssertEqual(hit(.keyboardF4), "\(e)OS"); XCTAssertEqual(hit(.keyboardF5), "\(e)[15~"); XCTAssertEqual(hit(.keyboardF12), "\(e)[24~")
    XCTAssertEqual(hit(.keyboardLeftArrow, .control), "\(e)[1;5D"); XCTAssertEqual(hit(.keyboardRightArrow, [.shift, .alternate]), "\(e)[1;4C")
    XCTAssertEqual(hit(.keyboardC, .control, "\u{3}", "c"), "\u{3}"); XCTAssertEqual(hit(.keyboardB, .alternate, "∫", "b"), "\(e)b")
    XCTAssertEqual(hit(.keyboardL, .alternate, "@", "l"), "", "@ der deutschen Belegung kommt über das Textsystem")
    await feed("\(e)[?1h"); XCTAssertEqual(hit(.keyboardHome), "\(e)OH", "Pfeiltasten im Anwendungsmodus")
  }
  func testGehalteneTasteWiederholtSich() async {
    let p = press(.keyboardUpArrow)
    typing.pressesBegan([p], with: nil); try? await Task.sleep(for: .milliseconds(800)); typing.pressesEnded([p], with: nil)
    XCTAssertGreaterThan(out.taken().components(separatedBy: "\(e)[A").count, 4)
    try? await Task.sleep(for: .milliseconds(200)); XCTAssertEqual(out.taken(), "", "Losgelassen ist Schluss")
    let q = press(.keyboardEscape)
    typing.pressesBegan([q], with: nil); try? await Task.sleep(for: .milliseconds(700)); typing.pressesEnded([q], with: nil)
    XCTAssertEqual(out.taken(), e, "Gehaltenes Esc bricht einmal ab")
  }
  func testStrgRastetEin() {
    pane.toggleCtrl(); XCTAssertEqual(pane.ctrl, .once)
    typing.insertText("c"); XCTAssertEqual(out.taken(), "\u{3}"); XCTAssertEqual(pane.ctrl, .off)
    typing.insertText("c"); XCTAssertEqual(out.taken(), "c")
    pane.toggleCtrl(); pane.toggleCtrl(); XCTAssertEqual(pane.ctrl, .locked)
    typing.insertText("a"); pane.press(.left); XCTAssertEqual(out.taken(), "\u{1}\(e)[1;5D"); XCTAssertEqual(pane.ctrl, .locked)
    pane.toggleCtrl(); XCTAssertEqual(pane.ctrl, .off)
  }
  func testPfeileNachModus() async {
    pane.press(.up); XCTAssertEqual(out.taken(), "\(e)[A")
    await feed("\(e)[?1h"); pane.press(.up); XCTAssertEqual(out.taken(), "\(e)OA")
    pane.perform(.key(.enter, .shift)); XCTAssertEqual(out.taken(), "\(e)\r")
  }
  func testSchwebendeMarke() {
    let t = typing, w = pane.canvas.geo.faces.cell.width
    t.beginFloatingCursor(at: .zero); t.updateFloatingCursor(at: CGPoint(x: -w * 2.5, y: 0)); XCTAssertEqual(out.taken(), "\(e)[D\(e)[D")
    t.updateFloatingCursor(at: CGPoint(x: -w * 0.6, y: 0)); XCTAssertEqual(out.taken(), "\(e)[C"); t.endFloatingCursor()
  }
  func testNurAnsehenSchreibtNicht() async {
    model.canWork = false; await settle()
    pane.press(.enter); typing.insertText("x"); model.insert("y"); await feed("\(e)[c")
    XCTAssertEqual(out.sent, ""); XCTAssertEqual(out.pasted, []); XCTAssertFalse(typing.canBecomeFirstResponder)
  }

  // MARK: Größe

  func testGroesseNurEinmalUndOhneLeisten() async {
    XCTAssertEqual(out.sizes.count, 1, "\(out.sizes)")
    model.awaitsApproval = true; await settle(); pane.openFind(); await settle(300)
    XCTAssertEqual(out.sizes.count, 1, "Freigabe und Suche ändern die Größe nicht: \(out.sizes)")
    pane.closeFind(); model.awaitsApproval = false; await settle(300)
    XCTAssertEqual(out.sizes.count, 1, "\(out.sizes)")
    window.frame.size.width = 700; await settle(300)
    XCTAssertEqual(out.sizes.count, 2, "\(out.sizes)")
  }
  func testVieleGroessenEineMeldung() async {
    for w in stride(from: 400.0, through: 800, by: 10) { window.frame.size.width = w; window.layoutIfNeeded(); try? await Task.sleep(for: .milliseconds(8)) }
    await settle(300)
    XCTAssertEqual(out.sizes.count, 2, "Beim Ziehen am Fenster zählt nur das Ende: \(out.sizes)")
  }
  func testFremdeGroesse() async {
    let own = out.sizes.last!
    model.size(cols: 180, rows: 45, mine: false, by: "Büro-PC"); await settle()
    XCTAssertEqual(model.sizedBy, "Büro-PC"); XCTAssertEqual(pane.canvas.head.cols, 180)
    let c = pane.canvas, px = 1 / c.traitCollection.displayScale
    func wide() -> CGFloat { CGFloat(c.head.cols) * c.geo.faces.cell.width }
    // 180 Zeichen passen nur in einer Schrift hinein, die niemand liest: Dann bleibt sie bei 6 Punkten, und man schiebt zur Seite
    XCTAssertEqual(c.geo.faces.size, 6); XCTAssertGreaterThan(wide(), 370); XCTAssertEqual(c.contentSize.width, wide() + 2 * c.geo.left, accuracy: 0.5)
    c.setContentOffset(CGPoint(x: 5000, y: c.contentOffset.y), animated: false); await settle(); XCTAssertEqual(c.contentOffset.x, c.contentSize.width - 370, accuracy: 0.5, "Bis zum rechten Rand und nicht weiter")
    // 95 passen; die Höhe macht nichts kleiner, denn nach unten rollt man
    model.size(cols: 95, rows: 300, mine: false, by: "Büro-PC"); await settle()
    XCTAssertGreaterThanOrEqual(c.geo.faces.size, 6); XCTAssertLessThanOrEqual(wide(), 370 - 2 * c.geo.left); XCTAssertGreaterThan(wide() + 95 * px, 370 - 2 * c.geo.left, "Ein Bildpunkt mehr je Zeichen passte nicht mehr hinein"); XCTAssertEqual(c.contentSize.width, 370); XCTAssertEqual(c.contentOffset.x, 0)
    // Ein Programm über den ganzen Schirm soll auch in die Höhe passen, solange man es lesen kann
    let across = c.geo.faces.size; model.size(cols: 60, rows: 50, mine: false, by: "Büro-PC"); await feed("\(e)[?1049h")
    XCTAssertLessThanOrEqual(50 * c.geo.faces.cell.height, c.bounds.height); XCTAssertGreaterThanOrEqual(c.geo.faces.size, 6); await feed("\(e)[?1049l"); XCTAssertGreaterThan(c.geo.faces.size, across)
    model.size(cols: 180, rows: 45, mine: false, by: "Büro-PC"); await settle()
    XCTAssertEqual(out.sizes, [own], "Der Hinweis nimmt dem Wunsch nichts weg")
    await feed("\(e)[c"); XCTAssertEqual(out.sent, "", "Dort antwortet der Büro-PC")
    model.size(cols: 180, rows: 45, mine: true, by: ""); await settle()
    XCTAssertEqual("\(c.head.cols)x\(c.head.rows)", own); XCTAssertEqual(model.sizedBy, "")
  }
  /// Solange eine Freigabe wartet, zählt die Frage und nicht der Überblick: lesbar groß, unten links, danach wieder in ganzer Breite
  func testFreigabeIstLesbar() async {
    let c = pane.canvas, own = c.points
    model.size(cols: 180, rows: 45, mine: false, by: "Büro-PC"); await feed((1...60).map { "Zeile \($0)\r\n" }.joined() + "Darf ich das ausführen?\r\n\r\n1. Ja\r\n2. Nein")
    let small = c.geo.faces.size; XCTAssertLessThan(small, own)
    c.setContentOffset(CGPoint(x: 5000, y: c.contentOffset.y), animated: false); await settle(); XCTAssertGreaterThan(c.contentOffset.x, 0)
    model.awaitsApproval = true; await settle(300)
    XCTAssertEqual(c.geo.faces.size, own); XCTAssertEqual(c.contentOffset.x, 0); XCTAssertEqual(c.contentOffset.y, c.geo.home, accuracy: 0.5)
    let last = c.rect(Spot(row: c.head.row, col: 0)); XCTAssertTrue(last.minY >= c.contentOffset.y && last.maxY <= c.contentOffset.y + c.bounds.height, "Die Antworten stehen nicht im Bild: \(last)")
    c.setContentOffset(CGPoint(x: 100, y: c.contentOffset.y), animated: false); await settle(); XCTAssertEqual(c.contentOffset.x, 100, accuracy: 0.5, "lässt sich nicht zur Seite schieben")
    XCTAssertEqual(out.sizes.count, 1, "Der PC merkt davon nichts")
    model.awaitsApproval = false; await settle(300); XCTAssertEqual(c.geo.faces.size, small)
    // Wer nur zusehen darf, hat nichts zu entscheiden und behält den Überblick
    model.canWork = false; model.awaitsApproval = true; await settle(300); XCTAssertEqual(c.geo.faces.size, small)
  }
  /// Was als eigener Schritt ansteht, ist danach geschehen
  private func soon() async { for _ in 0..<5 { await Task.yield() } }
  /// Die Frage steht lange genug da, und Getipptes verfällt nicht mehr
  private func read() async { await settle(); for _ in 0..<300 where !model.answerable || model.lapsing { try? await Task.sleep(for: .milliseconds(20)) }; XCTAssertTrue(model.answerable && !model.lapsing) }
  /// Hält den Hauptfaden an, wie es eine überlastete App tut
  private func hang(_ s: Double) { Thread.sleep(forTimeInterval: s) }
  /// Es steht da, dass Getipptes nicht hinausging
  private var told: Bool { find(UILabel.self, in: pane) { $0.accessibilityIdentifier == "terminal.lapsed" }?.superview?.isHidden == false }
  /// Wie ein Finger: Auf einer Taste, die nicht wirkt, setzt er vergeblich auf
  private func tap(_ c: Cap) { if c.isEnabled, c.beginTracking(UITouch(), with: nil) { c.sendActions(for: .touchUpInside) } }
  private func cap(_ id: String) throws -> Cap { try XCTUnwrap(find(Cap.self, in: pane) { $0.accessibilityIdentifier == id }) }
  /// Zwei Fragen hintereinander und ein langsames Netz: Der zweite Tipp träfe die zweite Frage, die hier noch niemand sieht. Bis der PC die erste Antwort hat und das neue Bild da ist, geht nichts hinaus.
  func testAntwortenGehenEinzeln() async throws {
    let caps = try ["answer.1", "answer.2", "answer.3", "answer.enter"].map(cap), one = caps[0], note = try XCTUnwrap(find(UILabel.self, in: pane) { $0.accessibilityIdentifier == "answer.note" }), plate = try XCTUnwrap(note.superview)
    await feed("\(e)[?1h"); model.awaitsApproval = true; await read(); XCTAssertTrue(caps.allSatisfy { $0.isEnabled && !$0.rests })
    tap(one); XCTAssertTrue(caps.allSatisfy { !$0.isEnabled }); XCTAssertEqual(caps.map(\.busy), [true, false, false, false]); XCTAssertTrue(plate.isHidden, "blitzt auf"); let room = pane.canvas.bounds
    try await Task.sleep(for: .milliseconds(1000)); XCTAssertFalse(plate.isHidden); XCTAssertEqual(pane.canvas.bounds.size, room.size, "das Bild ruckt"); XCTAssertEqual(note.text, "Deine Antwort ist unterwegs."); XCTAssertEqual(one.accessibilityValue, note.text); XCTAssertFalse(told)
    // Auf keinem Weg: Taste, Vorleser, Tastatur, Einfügen, Leiste
    XCTAssertFalse(one.accessibilityActivate()); XCTAssertFalse(caps[1].accessibilityActivate())
    for s in ["1", "2", "\n", "a", " ", "10 Stück"] { typing.insertText(s) }
    typing.deleteBackward(); pane.press(.enter); await soon(); pane.press(.enter); pane.press(.tab, .shift); pane.press(.escape); pane.press(.down); pane.chord("c", .ctrl); model.insert("Pfad"); pane.answer("1"); await soon()
    XCTAssertEqual(out.taken(), "1"); XCTAssertEqual(out.pasted, []); XCTAssertEqual(out.answers, ["1"]); XCTAssertEqual(typing.offset(from: typing.beginningOfDocument, to: typing.endOfDocument), 0, "die Tastatur hält Verworfenes für geschrieben")
    XCTAssertTrue(told); XCTAssertTrue(plate.isHidden, "zwei Sätze zugleich"); XCTAssertEqual(one.accessibilityValue, note.text)
    // Neue Ausgabe allein gibt nichts frei. Das tut erst der Kern, wenn beides da ist.
    await feed("Zweite Frage"); XCTAssertFalse(one.isEnabled); await out.arrived()
    XCTAssertTrue(caps.allSatisfy(\.isEnabled)); XCTAssertTrue(plate.isHidden); await read(); XCTAssertEqual(out.taken(), "", "holt Verworfenes nach")
    tap(caps[3]); await soon(); XCTAssertEqual(out.answers, ["1", "\r"]); await out.arrived(false); out.answers = []
    // Was dasteht, kann vom Abriss her alt sein. Erst was danach nachgereicht ist, gilt wieder.
    await feed("Noch von vorhin"); XCTAssertFalse(one.isEnabled, "nach dem Abriss ein altes Bild beantwortet"); pane.answer("1"); typing.insertText("1"); await soon(); XCTAssertEqual(out.answers, [])
    model.outdated(); model.caughtUp(); await settle(); XCTAssertTrue(one.isEnabled, "nach einem Fehlschlag für immer gesperrt"); XCTAssertFalse(model.answerable); await read(); XCTAssertTrue(model.answerable)
  }
  func testAntwortVonDerTastatur() async throws {
    let one = try cap("answer.1"); model.awaitsApproval = true; await read()
    let ways: [(String, () -> Void)] = [("1", { self.typing.insertText("1") }), ("\r", { self.typing.insertText("\n") }), ("\r", { self.pane.perform(.key(.enter, [])) }), ("\(e)[Z", { self.pane.press(.tab, .shift) }), (e, { self.pane.press(.escape) })]
    for (bytes, go) in ways { out.answers = []; go(); go(); await soon(); go(); XCTAssertEqual(out.answers, [bytes]); XCTAssertFalse(one.isEnabled); await out.arrived(); XCTAssertTrue(one.isEnabled); await read() }
    // Pfeile wählen nur aus, und mitten im Satz ist eine Ziffer Text
    _ = out.taken(); out.answers = []; pane.press(.down); pane.press(.down); for c in "Nimm 10 Stück" { typing.insertText(String(c)) }
    XCTAssertEqual(out.taken(), "\(e)[B\(e)[BNimm 10 Stück"); XCTAssertEqual(out.answers, []); pane.press(.enter); await soon(); XCTAssertEqual(out.answers, ["\r"]); await out.arrived(); await read()
    typing.insertText("10 Stück"); XCTAssertEqual(out.pasted, ["10 Stück"]); XCTAssertEqual(out.answers, ["\r"], "das Diktat hat die 1 gewählt")
    pane.press(.escape); await soon(); await out.arrived(); await read(); out.answers = []; model.insert("1"); model.insert("1"); await soon(); XCTAssertEqual(out.answers, ["1"], "auch eingefügt ist es die Antwort"); await out.arrived(); await read()
    // Die großen Tasten sind auch nach getipptem Text noch die Antwort
    typing.insertText("a"); tap(one); await soon(); XCTAssertEqual(out.answers.last, "1"); XCTAssertFalse(one.isEnabled); await out.arrived()
    // Ohne offene Frage schreibt man wie immer
    model.awaitsApproval = false; out.answers = []; _ = out.taken(); for s in ["1", "2", "\n"] { typing.insertText(s) }; XCTAssertEqual(out.taken(), "12\r"); XCTAssertEqual(out.answers, [])
  }
  /// Ist die Frage weg, schreibt man weiter. Kommt die nächste, bevor die alte Antwort quittiert ist, gilt die Sperre wieder.
  func testSperreGehoertZurFrage() async throws {
    let one = try cap("answer.1"); model.awaitsApproval = true; await read(); tap(one); await soon(); _ = out.taken()
    model.awaitsApproval = false; typing.insertText("ab"); XCTAssertEqual(out.taken(), "ab")
    model.awaitsApproval = true; await settle(); XCTAssertFalse(one.isEnabled); pane.answer("1"); typing.insertText("1"); await soon(); XCTAssertEqual(out.taken(), ""); await out.arrived(); XCTAssertTrue(one.isEnabled)
    // Ein altes Bild lässt sich nicht beantworten, solange noch nachgereicht wird. Danach sind die Tasten von selbst wieder da.
    model.outdated(); await settle(); XCTAssertFalse(one.isEnabled); model.caughtUp(); await settle(); XCTAssertTrue(one.isEnabled)
    model.resumed(); await settle(); XCTAssertFalse(one.isEnabled); model.caughtUp(); await settle(); XCTAssertTrue(one.isEnabled)
    model.reset(); await settle(); XCTAssertFalse(one.isEnabled); model.data(Data("neu".utf8)); await settle(); XCTAssertFalse(one.isEnabled); model.caughtUp(); await settle(); XCTAssertTrue(one.isEnabled)
  }
  /// Wer nach der Antwort gleich weiterschreibt: Der Anfang verfällt, weil sie noch unterwegs ist. Ginge der Rest hinaus, beantwortete sein Enter die nächste Frage.
  func testDerRestEinesTextesGehtNichtHinaus() async throws {
    let one = try cap("answer.1"), typed: (String) -> Void = { self.typing.insertText($0) }, pasted: (String) -> Void = { self.model.insert($0) }; model.awaitsApproval = true
    let ways: [(String, Int, (String) -> Void, [String])] = [
      ("getippt", 200, typed, "weiter so\n".map(String.init)), ("gewischt", 900, typed, ["weiter", " ", "so", " ", "bitte", "\n"]), ("diktiert", 900, typed, ["Mach weiter", " wie bisher", "\n\nund räum auf", "\n"]), ("eingefügt", 900, pasted, ["weiter so", "10", "bitte\n", "1"]),
    ]
    for (why, pause, go, all) in ways {
      await feed(ask("rm a")); await read(); let high = pane.canvas.bounds.height; out.sizes = []; out.answers = []; out.pasted = []; _ = out.taken(); tap(one); await soon()
      for (n, s) in all.enumerated() {
        go(s); XCTAssertTrue(told, "\(why): kein Hinweis beim \(n + 1). Mal")
        // Mitten darin ist die Antwort da, und die nächste Frage steht am Schirm
        if n == 2 { model.data(Data(ask("rm b").utf8)); await out.arrived() }
        try await Task.sleep(for: .milliseconds(pause))
      }
      XCTAssertEqual(out.taken(), "1", "\(why): ein Rest ging hinaus"); XCTAssertEqual(out.pasted, [], why); XCTAssertEqual(out.answers, ["1"], "\(why): beantwortete die nächste Frage"); XCTAssertEqual(typing.offset(from: typing.beginningOfDocument, to: typing.endOfDocument), 0)
      // Der Satz bleibt, bis wieder etwas hinausgeht. Er verdeckt nichts, und am PC bricht deswegen nichts um.
      await read(); XCTAssertTrue(told); XCTAssertLessThan(pane.canvas.bounds.height, high); XCTAssertEqual(pane.canvas.contentOffset.y, pane.canvas.geo.home, accuracy: 1)
      typing.insertText("n"); XCTAssertEqual(out.taken(), "n", why); XCTAssertFalse(told); await settle(); XCTAssertEqual(pane.canvas.bounds.height, high); XCTAssertEqual(out.sizes, [])
      pane.press(.up) // verlässt den Text wieder
    }
    // Den Satz fertig getippt, aufgeschaut, dann erst Enter: Auch das galt noch dem Text
    await feed(ask("rm a")); await read(); out.answers = []; tap(one); await soon(); for c in "so" { typing.insertText(String(c)) }; await out.arrived()
    try await Task.sleep(for: .milliseconds(2200)); XCTAssertTrue(model.answerable && !model.lapsing); typing.insertText("\n"); await soon(); XCTAssertEqual(out.answers, ["1"])
    try await Task.sleep(for: .milliseconds(2500)); typing.insertText("\n"); await soon(); XCTAssertEqual(out.answers, ["1", "\r"], "für immer gesperrt"); await out.arrived()
  }
  /// Auch in der Frist einer neuen Frage: Die 1 verfiele, und „ Fehler“ ginge samt Enter hinaus, sobald sie um ist
  func testEinTextAusDerFristGehtNichtHinaus() async throws {
    await feed(ask("rm a")); model.awaitsApproval = true; await settle(300); XCTAssertFalse(model.answerable)
    for c in "1 Fehler\n" { typing.insertText(String(c)); XCTAssertTrue(told); try await Task.sleep(for: .milliseconds(200)) }
    XCTAssertTrue(model.answerable); XCTAssertEqual(out.taken(), ""); XCTAssertEqual(out.answers, []); await read()
    // Hing die App in der Pause, kommt das Aufgestaute erst danach. Der verspätete Schritt zählt darum nicht.
    model.returned(); await settle(50); typing.insertText("1"); try await Task.sleep(for: .milliseconds(1540)); hang(0.6); try await Task.sleep(for: .milliseconds(5)); typing.insertText("\n"); await soon(); XCTAssertEqual(out.answers, [])
  }
  /// Esc und Strg+C beenden etwas, sie sind nie der Rest eines Textes. Kommen sie nicht an, steht es da. Was jemand groß antippt, meint er auch.
  func testAbbrechenUndTippenGehenVor() async throws {
    let one = try cap("answer.1"); await feed(ask("rm a")); model.awaitsApproval = true; await read(); tap(one); await soon(); XCTAssertFalse(told); _ = out.taken()
    pane.press(.escape); pane.chord("c", .ctrl); XCTAssertTrue(told); XCTAssertEqual(out.taken(), ""); await out.arrived(); typing.insertText("ok"); XCTAssertEqual(out.taken(), "ok", "Esc hielt den nächsten Text auf"); XCTAssertFalse(told)
    pane.press(.up); await read(); tap(one); await soon(); typing.insertText("w"); model.awaitsApproval = false; await out.arrived(); _ = out.taken()
    pane.press(.escape); pane.chord("c", .ctrl); XCTAssertEqual(out.taken(), "\(e)\u{3}"); typing.insertText("e"); XCTAssertEqual(out.taken(), "", "der Rest ging nach Esc hinaus"); XCTAssertTrue(told)
    // Die große Taste gilt, sobald die Frage gelesen ist
    model.awaitsApproval = true; for _ in 0..<150 where !model.answerable { typing.insertText("x"); try await Task.sleep(for: .milliseconds(20)) }
    out.answers = []; _ = out.taken(); tap(one); await soon(); XCTAssertEqual(out.answers, ["1"]); XCTAssertFalse(told); typing.insertText("x"); await out.arrived(); XCTAssertEqual(out.taken(), "1"); XCTAssertTrue(told)
    // Wer nicht mehr schreiben darf, braucht keinen Rat dazu
    model.canWork = false; XCTAssertFalse(told); model.canWork = true; XCTAssertFalse(told || model.lapsing)
    await read(); tap(one); await soon(); typing.insertText("x"); XCTAssertTrue(told); model.ended(code: 0); await settle(); XCTAssertFalse(told); await out.arrived()
  }
  /// Nach jeder Antwort von der Bildschirmtastatur räumt das Terminal ihr Gedächtnis leer. Was sie darauf von selbst meldet, hat niemand getippt.
  func testEineAntwortAlleinMeldetNichts() async throws {
    await feed(ask("rm a")); model.awaitsApproval = true; await read(); XCTAssertTrue(typing.becomeFirstResponder())
    for s in ["1", "\n"] { typing.insertText("a"); pane.press(.up); typing.insertText(s); await settle(500); XCTAssertFalse(told); await out.arrived(); await settle(500); XCTAssertFalse(told || model.lapsing); await read() }
  }
  /// Claudes Frage, wie sie am PC aussieht. Darüber läuft eine Uhr.
  private func ask(_ what: String, clock: Int = 1, more: String = "") -> String {
    "\(e)[2J\(e)[H✳ Rechnet (\(clock) s)\r\n" + String(repeating: "─", count: 40) + "\r\n Bash command\r\n\r\n   \(what)\r\n\r\n Do you want to proceed?\r\n ❯ 1. Yes\(more)\r\n   2. Yes, and don't ask again\r\n   3. No\r\n\r\n Esc to cancel"
  }
  /// Ein ungeduldiger zweiter Tipp darf nicht treffen, was erst seit eben dasteht: 0,3 s nach dem Bild zählt keine Antwort, nach 0,8 s jede. Das gilt für jeden Weg, auf dem eine Frage neu dasteht.
  func testEineNeueFrageWillGelesenSein() async throws {
    let one = try cap("answer.1"), enter = try cap("answer.enter"), esc = try cap("key.escape"), tab = try cap("key.tab"); await feed(ask("rm Film4.txt"))
    let ways: [(String, () -> Void)] = [
      ("sie fragt", { self.model.awaitsApproval = true }), ("es wird eine andere", { self.model.data(Data(self.ask("rm Film5.txt").utf8)) }), ("nachgereicht", { self.model.outdated(); self.model.caughtUp() }),
      ("nach einem Abriss", { self.model.resumed(); self.model.data(Data("\u{7}".utf8)); self.model.caughtUp() }), ("nach der Sperre der App", { self.model.returned() }), ("aus dem Hintergrund", { NotificationCenter.default.post(name: UIScene.willEnterForegroundNotification, object: nil) }),
      ("wieder angezeigt", { let up = self.pane.superview!; self.pane.removeFromSuperview(); up.addSubview(self.pane) }),
    ]
    for (why, go) in ways {
      out.answers = []; _ = out.taken(); go(); model.engine.drain(); try await Task.sleep(for: .milliseconds(300))
      XCTAssertTrue(one.rests && enter.rests && esc.rests, "\(why): sieht aus, als wirkte sie"); XCTAssertFalse(tab.rests); XCTAssertTrue(one.isEnabled); XCTAssertFalse(one.accessibilityTraits.contains(.notEnabled), "\(why): vorgelesen als gesperrt")
      tap(one); tap(enter); tap(esc); pane.answer("1"); XCTAssertTrue(one.accessibilityActivate()); typing.insertText("1"); typing.insertText("\n"); pane.perform(.key(.enter, [])); pane.press(.tab, .shift); pane.press(.escape); model.insert("1"); await soon()
      XCTAssertEqual(out.answers, [], "\(why): nach 0,3 s"); XCTAssertEqual(out.taken(), "", why); XCTAssertEqual(typing.offset(from: typing.beginningOfDocument, to: typing.endOfDocument), 0)
      try await Task.sleep(for: .milliseconds(500)); XCTAssertEqual(out.answers, [], "\(why): nachgeholt"); XCTAssertFalse(one.rests || enter.rests || esc.rests, "\(why): nach 0,8 s")
      tap(one); await soon(); XCTAssertEqual(out.answers, ["1"], why); await out.arrived(); await read()
    }
  }
  /// Was sich um die Frage herum bewegt oder was man selbst hineinschreibt, ist keine neue Frage. Sonst blieben die Tasten matt, solange eine Uhr läuft, und das Enter nach dem Text verfiele.
  func testUhrUndEigenerTextSindKeineNeueFrage() async throws {
    await feed(ask("rm a")); model.awaitsApproval = true; await read()
    for n in 2..<6 { await feed(ask("rm a", clock: n)); XCTAssertTrue(model.answerable, "die Uhr") }
    model.data(Data(ask("rm a").replacingOccurrences(of: " ❯ 1", with: "   1").replacingOccurrences(of: "   2.", with: " ❯ 2.").utf8)); await settle(); XCTAssertTrue(model.answerable, "der Pfeil")
    for (n, c) in "nur a".enumerated() { typing.insertText(String(c)); await feed(ask("rm a", more: ", " + "nur a".prefix(n + 1))); XCTAssertTrue(model.answerable, "der eigene Text") }
    await feed(ask("rm b", more: ", nur a")); XCTAssertFalse(model.answerable, "beim Schreiben kam eine andere"); await read()
    // Ein Zustand ohne Auswahl ist halb gezeichnet, nicht neu
    await feed("\(e)[2J\(e)[H"); await feed(ask("rm b", more: ", nur a")); XCTAssertTrue(model.answerable)
  }
  /// In der Frage selbst läuft etwas mit. Begänne die Frist mit jeder Änderung neu, käme man nie zum Antworten; nach zwei Sekunden ist die Frage gelesen.
  func testEinZaehlerInDerFrageSperrtNichtFuerImmer() async throws {
    let one = try cap("answer.1"), clock = ContinuousClock(); var from = clock.now
    func show(_ s: String, _ more: String = "", after ms: Int = 300) async { model.data(Data(ask(s, more: more).utf8)); await settle(ms) }
    await feed(ask("kopiere 0 %")); model.awaitsApproval = true; from = clock.now
    for n in 1..<34 {
      await show("kopiere \(n) %", after: 100); let t = clock.now - from
      if t < .seconds(1.8) { XCTAssertFalse(model.answerable, "frei nach \(t)") } else if t > .seconds(2.6) { XCTAssertTrue(model.answerable, "wieder gesperrt nach \(t)"); XCTAssertFalse(one.rests) }
    }
    XCTAssertGreaterThan(clock.now - from, .seconds(3)); tap(one); await soon(); XCTAssertEqual(out.answers, ["1"])
    // Nach der eigenen Antwort ist es eine neue Frage, auch wenn sie fast gleich aussieht
    await show("kopiere 40 %", after: 50); await out.arrived(); await settle(250); XCTAssertFalse(model.answerable); await read()
    // Eine einzelne Änderung kann eine andere Frage sein, auch bald nach der ersten: Sie wird nie verkürzt
    model.returned(); await settle(1900); XCTAssertTrue(model.answerable); await show("rm a"); XCTAssertFalse(model.answerable, "eine andere Frage, ungelesen"); await read()
    // Ein Sekundenzähler: Ist er einmal gelesen, sperrt nicht jeder Schlag von vorn
    model.returned(); await settle(1000)
    for n in 1..<6 { await show("warte \(n) s"); XCTAssertEqual(model.answerable, n > 2, "beim \(n). Schlag"); try await Task.sleep(for: .milliseconds(700)) }
    // Eine andere Auswahl ist eine andere Frage, auch mitten im Zählen
    await show("warte 6 s", " to all"); XCTAssertFalse(model.answerable); await read(); for n in 7..<12 { await show("warte \(n) s", " to all", after: 700) }; await read()
    // Mitten darin mit den Pfeilen gewählt: Andere Antworten gehören trotzdem zu einer anderen Frage
    for n in 12..<16 { await show("warte \(n) s", " to all") }; await read(); pane.press(.down); await show("warte 16 s", " to all"); XCTAssertTrue(model.answerable)
    model.data(Data(ask("rm c").replacingOccurrences(of: "Yes", with: "Sure").replacingOccurrences(of: "No", with: "Never").utf8)); await settle(300); XCTAssertFalse(model.answerable, "eine andere Frage, ungelesen"); await read()
    await show("rm d", " to all"); await read()
    // Und stand der Text eine Weile still, läuft nichts mit
    try await Task.sleep(for: .seconds(5.2)); await show("rm b", " to all"); XCTAssertFalse(model.answerable, "nach einer Pause ungelesen"); await read()
  }
  /// Derselbe Befehl zweimal hintereinander sieht gleich aus. Nach der Quittung beginnt die Frist trotzdem, nur nicht noch einmal, wenn sie mit dem neuen Bild schon begann.
  func testDieselbeFrageNocheinmal() async throws {
    let one = try cap("answer.1"); await feed(ask("npm test")); model.awaitsApproval = true; await read()
    tap(one); await soon(); await feed(ask("npm test")); await out.arrived(); XCTAssertFalse(model.answerable, "gleich wieder frei"); await read()
    tap(one); await soon(); await feed(ask("npm run bau")); try await Task.sleep(for: .milliseconds(800)); await out.arrived(); XCTAssertTrue(model.answerable, "wartet doppelt")
    tap(one); await soon(); await out.arrived(false); await settle(900); XCTAssertFalse(model.answerable, "das Bild kann alt sein"); model.caughtUp(); await settle(); XCTAssertFalse(model.answerable); await read(); XCTAssertTrue(model.answerable)
  }
  /// Wer weiter oben liest, sieht die neue Frage nicht, ihre Antworten aber schon: Das Terminal rollt zu ihr, und erst dort läuft die Zeit
  func testRolltZurNeuenFrage() async throws {
    let c = pane.canvas; await feed((1...200).map { "Zeile \($0)\r\n" }.joined()); model.awaitsApproval = true; await settle(900)
    c.setContentOffset(CGPoint(x: 0, y: 0), animated: false); await settle(); XCTAssertFalse(c.following)
    await feed(ask("rm a")); await settle(900); XCTAssertEqual(c.contentOffset.y, c.geo.home, accuracy: 1, "die Frage bleibt ungesehen"); await read()
    // Gelesen ist gelesen: Danach darf man wieder hinauf, und die Tasten bleiben
    c.setContentOffset(CGPoint(x: 0, y: 0), animated: false); await feed(ask("rm a", clock: 2)); await settle(300); XCTAssertEqual(c.contentOffset.y, 0, accuracy: 1, "reißt den Leser weg"); XCTAssertTrue(model.answerable)
  }
  /// Größte Schrift auf einem kleinen iPhone: Zuerst weicht der Hinweis zur Größe, dann wird die Schrift kleiner. Die Frage und ihre Antworten bleiben ganz im Bild.
  func testFreigabePasstInWenigPlatz() async {
    let c = pane.canvas; window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
    model.size(cols: 180, rows: 45, mine: false, by: "Büro-PC"); await feed((1...60).map { "Zeile \($0)\r\n" }.joined() + " npm run bericht\r\n Baut ihn neu\r\n\r\nDarf ich das ausführen?\r\n1. Ja\r\n2. Ja, immer\r\n3. Nein\r\n\r\nEsc bricht ab")
    // In der App steht darüber deren Kopf, hier die Statusleiste
    let top = pane.safeAreaInsets.top
    for (height, full) in [(CGFloat(431), true), (330, false)] {
      model.awaitsApproval = false; window.frame.size = CGSize(width: 375, height: height + top); await settle(300); XCTAssertFalse(pane.sized.isHidden)
      model.awaitsApproval = true; await settle(300); XCTAssertTrue(pane.sized.isHidden, "nimmt der Frage den Platz")
      XCTAssertLessThanOrEqual(c.geo.faces.size, c.points); XCTAssertGreaterThanOrEqual(c.geo.faces.size, full ? 19 : 11.5, "\(height): Terminal \(c.bounds.height), Zeile \(c.geo.faces.cell.height), eigene Schrift \(c.points)")
      let ask = c.rect(Spot(row: c.head.row - (full ? 8 : 5), col: 0)), last = c.rect(Spot(row: c.head.row, col: 0))
      XCTAssertGreaterThanOrEqual(ask.minY + 0.5, c.contentOffset.y, "\(height): Die Frage ist angeschnitten"); XCTAssertLessThanOrEqual(last.maxY, c.contentOffset.y + c.bounds.height + 0.5, "\(height)")
    }
  }
  /// Handy im Querformat mit der größten Schrift: so hoch ist das Terminal dort in der App. Antworten und Tasten stehen nebeneinander, darüber bleibt die Frage ganz zu lesen.
  func testFreigabePasstInsQuerformat() async throws {
    let c = pane.canvas, one = try cap("answer.1"), last = try cap("answer.enter"), esc = try cap("key.escape"); window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge; window.traitOverrides.verticalSizeClass = .compact
    window.frame.size = CGSize(width: 740, height: 215 + pane.safeAreaInsets.top); await settle(300)
    XCTAssertGreaterThanOrEqual(Int(out.sizes.last?.split(separator: "x").last ?? "") ?? 0, 6, "\(out.sizes): So wenige Zeilen fassen keine Frage")
    for foreign in [true, false] {
      model.size(cols: foreign ? 180 : c.head.cols, rows: foreign ? 45 : 6, mine: !foreign, by: foreign ? "Büro-PC" : ""); await feed("\(e)[2J\(e)[H" + (1...60).map { "Zeile \($0)\r\n" }.joined() + " npm run bericht\r\n Baut ihn neu\r\n\r\nDarf ich das ausführen?\r\n1. Ja\r\n2. Ja, immer\r\n3. Nein\r\n\r\nEsc bricht ab")
      model.awaitsApproval = false; await settle(300); model.awaitsApproval = true; await settle(300)
      let a = one.convert(one.bounds, to: pane), z = last.convert(last.bounds, to: pane), k = esc.convert(esc.bounds, to: pane)
      XCTAssertGreaterThanOrEqual(k.minX, z.maxX, "stehen übereinander"); XCTAssertGreaterThanOrEqual(min(a.width, a.height), 44); XCTAssertEqual(a.maxY, k.maxY, accuracy: 0.5, "\(a) \(k) in \(pane.bounds), Terminal \(c.frame)"); XCTAssertEqual(a.minY, k.minY, accuracy: 0.5)
      let ask = c.rect(Spot(row: c.head.row - 5, col: 0)); XCTAssertGreaterThanOrEqual(ask.minY + 0.5, c.contentOffset.y, "fremd \(foreign): Die Frage ist angeschnitten"); XCTAssertGreaterThanOrEqual(c.geo.faces.size, 11.5, "zu klein zum Lesen")
      XCTAssertLessThanOrEqual(c.rect(Spot(row: c.head.row, col: 0)).maxY, c.contentOffset.y + c.bounds.height + 0.5)
    }
  }
  /// Der Knopf ist immer groß genug zum Treffen, steht neben dem Satz, solange Platz ist, und sonst darunter. Beides bleibt im Bild.
  func testGroesseUebernehmenHatPlatz() async throws {
    for (width, size) in [(CGFloat(402), UIContentSizeCategory.large), (320, .accessibilityExtraExtraExtraLarge), (1024, .accessibilityExtraExtraExtraLarge)] {
      window.frame.size.width = width; window.traitOverrides.preferredContentSizeCategory = size
      model.size(cols: 180, rows: 45, mine: false, by: "Evas PC"); await settle(); window.layoutIfNeeded()
      let bar = pane.sized, label = try XCTUnwrap(find(UILabel.self, in: bar) { $0.text == "Größe bestimmt gerade ein anderes Gerät" }), b = bar.take.convert(bar.take.bounds, to: bar), l = label.convert(label.bounds, to: bar)
      XCTAssertGreaterThanOrEqual(b.height, 44); XCTAssertTrue(bar.bounds.contains(b), "\(width) \(b)"); XCTAssertTrue(bar.bounds.contains(l), "\(width) \(l)"); XCTAssertFalse(b.intersects(l))
      XCTAssertGreaterThanOrEqual(l.height + 0.5, label.sizeThatFits(CGSize(width: l.width, height: 9999)).height, "Satz abgeschnitten")
      XCTAssertLessThanOrEqual(bar.bounds.height, max(44, b.minY >= l.maxY ? l.height + b.height + 24 : max(l.height, b.height) + 17), "Die Leiste nimmt dem Terminal Platz weg")
      if b.minY >= l.maxY { XCTAssertGreaterThanOrEqual(l.width, bar.bounds.width - 25, "Darunter gehört dem Satz die ganze Breite") }
      if width == 320 { XCTAssertGreaterThanOrEqual(b.minY, l.maxY) } else { XCTAssertGreaterThanOrEqual(b.minX, l.maxX) }
    }
    model.canWork = false; await settle(); XCTAssertTrue(pane.sized.take.isHidden, "Wer nur zusieht, kann nichts übernehmen"); model.canWork = true
    let n = out.took; pane.sized.take.sendActions(for: .touchUpInside); XCTAssertEqual(out.took, n + 1)
  }
  private func find<V: UIView>(_: V.Type, in v: UIView, _ ok: (V) -> Bool) -> V? {
    if let x = v as? V, ok(x) { return x }
    for s in v.subviews { if let x = find(V.self, in: s, ok) { return x } }
    return nil
  }
  func testNachgereichtesErstAmEnde() async {
    await feed((1...300).map { "alt \($0)\r\n" }.joined())
    let c = pane.canvas, before = c.head
    c.setContentOffset(CGPoint(x: 0, y: 200), animated: false); await settle(); XCTAssertFalse(c.following)
    model.reset(); await feed((1...50).map { "neu \($0)\r\n" }.joined() + "\(e)[c")
    window.frame.size.height = 500; await settle()
    XCTAssertEqual(c.head, before, "Das alte Bild bleibt stehen"); XCTAssertFalse(c.following)
    model.caughtUp(); await settle()
    XCTAssertTrue(c.following, "Dann ans Ende"); XCTAssertEqual(c.contentOffset.y, c.geo.home, accuracy: 0.5); XCTAssertNotEqual(c.head.epoch, before.epoch)
    XCTAssertEqual(out.sent, "", "Die Frage im Nachgereichten ist längst beantwortet")
    // Wer nur weitermacht, bleibt, wo er liest
    c.setContentOffset(CGPoint(x: 0, y: 20), animated: false); await settle(); XCTAssertFalse(c.following)
    model.resumed(); await feed("verpasst\r\n"); model.caughtUp(); await settle()
    XCTAssertFalse(c.following); XCTAssertEqual(c.contentOffset.y, 20, accuracy: 0.5)
  }
  func testNachDemUebernehmenStehtDasEndeDa() async {
    await feed((1...300).map { "Zeile \($0)\r\n" }.joined())
    let c = pane.canvas
    model.size(cols: 120, rows: 40, mine: false, by: "Büro-PC"); await settle(300); XCTAssertEqual(c.contentOffset.y, c.geo.home, accuracy: 0.5)
    model.size(cols: 120, rows: 40, mine: true, by: ""); await settle(300)
    XCTAssertTrue(c.following); XCTAssertEqual(c.contentOffset.y, c.geo.home, accuracy: 0.5)
    window.frame.size.height = 420; await settle(300); XCTAssertTrue(c.following); XCTAssertEqual(c.contentOffset.y, c.geo.home, accuracy: 0.5)
    XCTAssertEqual(c.y(c.head.trimmed + c.head.base), c.contentOffset.y, accuracy: 0.5, "Oben beginnt eine ganze Zeile")
  }
  func testEinfuegeknopfFolgtDemThema() async {
    func paste(_ v: UIView) -> UIPasteControl? { (v as? UIPasteControl) ?? v.subviews.lazy.compactMap(paste).first }
    func ground() -> UIColor? { paste(pane)?.configuration.baseBackgroundColor }
    window.traitOverrides.userInterfaceStyle = .light; await settle(); let day = ground()
    window.traitOverrides.userInterfaceStyle = .dark; await settle(); let night = ground()
    XCTAssertNotNil(day); XCTAssertNotEqual(day, night)
    XCTAssertEqual(night, Look.high.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)))
  }
  func testSucheHatBeiGroessterSchriftPlatz() async {
    await feed((1...300).map { "Zeile \($0)\r\n" }.joined())
    func fields(_ v: UIView) -> [UITextField] { (v as? UITextField).map { [$0] } ?? v.subviews.flatMap(fields) }
    window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge; window.traitOverrides.horizontalSizeClass = .compact
    pane.openFind(); await settle()
    let f = fields(pane)[0]; f.insertText("Zeile"); await settle(400)
    XCTAssertGreaterThan(f.frame.width, 200, "Neben Trefferzahl und Tasten bleibt vom Feld etwas übrig")
    func check(_ v: UIView) {
      if let l = v as? UILabel, !l.isHidden, l.window != nil, let t = l.text, !t.isEmpty { XCTAssertGreaterThanOrEqual(l.bounds.width + 0.5, l.sizeThatFits(CGSize(width: l.numberOfLines == 0 ? l.bounds.width : 9999, height: 9999)).width, "Abgeschnitten: \(t)") }
      let r = v.convert(v.bounds, to: window); if v is UIControl, !v.isHidden { XCTAssertLessThanOrEqual(r.maxX, window.bounds.maxX + 0.5) }
      for s in v.subviews where !s.isHidden { check(s) }
    }
    check(f.superview!.superview!)
    window.traitOverrides.preferredContentSizeCategory = .large; await settle(); XCTAssertEqual(f.superview!.subviews.count, 5, "Sonst wieder alles in einer Zeile")
  }
  func testSchriftGroesse() async {
    let before = pane.canvas.head.cols
    pane.canvas.setPoints(20); await settle()
    XCTAssertEqual(out.fonts, [20]); XCTAssertEqual(model.fontSize, 20); XCTAssertLessThan(pane.canvas.head.cols, before)
    pane.canvas.setPoints(500); XCTAssertEqual(model.fontSize, 32); pane.canvas.setPoints(1); XCTAssertEqual(model.fontSize, 7)
  }

  // MARK: Rollen

  func testFolgtUntenUndBleibtOben() async {
    await feed((1...500).map { "Zeile \($0)\r\n" }.joined())
    let c = pane.canvas
    XCTAssertTrue(c.following); XCTAssertEqual(c.contentOffset.y, c.geo.home, accuracy: 0.5)
    c.setContentOffset(CGPoint(x: 0, y: 1000), animated: false); XCTAssertFalse(c.following)
    let seen = c.spot(CGPoint(x: 20, y: 1010)).row
    await feed((1...50).map { "Neu \($0)\r\n" }.joined())
    XCTAssertEqual(c.contentOffset.y, 1000, accuracy: 0.5, "Wer oben liest, bleibt dort")
    // Auch wenn der Verlauf oben abgeschnitten wird, bleibt dieselbe Zeile stehen
    await feed((1...12000).map { "Mehr \($0)\r\n" }.joined())
    XCTAssertGreaterThan(c.head.trimmed, 0)
    XCTAssertEqual(c.contentOffset.y, max(0, 1000 - CGFloat(c.head.trimmed) * c.geo.faces.cell.height), accuracy: 0.5); XCTAssertGreaterThanOrEqual(seen, 0)
    c.toEnd(animated: false); XCTAssertTrue(c.following); XCTAssertEqual(c.contentOffset.y, c.geo.home, accuracy: 0.5)
    XCTAssertLessThan(c.layer.sublayers!.count, 120, "Nur sichtbare Zeilen haben eine Ebene")
  }
  func testRollenImVollbildGehtAnsProgramm() async {
    await feed("\(e)[?1049h"); let c = pane.canvas, h = c.geo.faces.cell.height
    XCTAssertTrue(c.geo.wheel)
    c.contentOffset.y -= h * 3.2; XCTAssertEqual(out.taken(), String(repeating: "\(e)[A", count: 3))
    await feed("\(e)[?1000h\(e)[?1006h"); c.contentOffset.y += h * 4.5
    XCTAssertTrue(out.taken().hasPrefix("\(e)[<65;"))
    await feed("\(e)[?1000l\(e)[?1049l"); XCTAssertFalse(c.geo.wheel); XCTAssertEqual(c.contentOffset.y, c.geo.home, accuracy: 0.5)
  }

  // MARK: Auswahl, Suche, VoiceOver

  func testKopieren() async {
    await feed("Hallo schöne Welt   \r\nzweite Zeile")
    let c = pane.canvas
    c.selection = model.engine.read { $0.wholeLine($0.trimmed) }
    XCTAssertEqual(c.hand.text, "Hallo schöne Welt")
    c.selection = model.engine.read { $0.word(Spot(row: $0.trimmed, col: 7)) }; XCTAssertEqual(c.hand.text, "schöne")
    pane.press(.left); XCTAssertNil(c.selection)
  }
  func testVorlesen() async {
    model.reset(); await feed("Willkommen\r\n╭──────╮\r\n⏺ Fertig: https://example.com/a\r\n"); model.caughtUp(); await settle()
    let rows = pane.canvas.accessibilityElements as! [Speech.Row]
    XCTAssertEqual(rows.map(\.accessibilityLabel), ["Willkommen", "⏺ Fertig: https://example.com/a"], "Rahmen bleiben stumm")
    XCTAssertTrue(rows[1].accessibilityTraits.contains(.link)); XCTAssertTrue(rows[1].accessibilityActivate()); XCTAssertEqual(out.links, ["https://example.com/a"])
    await feed("noch eine\r\n"); XCTAssertTrue((pane.canvas.accessibilityElements as! [Speech.Row])[0] === rows[0], "VoiceOver behält seinen Platz")
  }
  func testNurGeaendertesWirdGezeichnet() async {
    await feed("eins\r\nzwei\r\ndrei"); let c = pane.canvas
    let rows = c.layer.sublayers!.compactMap { $0 as? RowLayer }.filter { $0.row >= 0 }, before = Dictionary(uniqueKeysWithValues: rows.map { ($0.row, $0.stamp) })
    await feed("!")
    let changed = rows.filter { before[$0.row] != $0.stamp }.map(\.row)
    XCTAssertEqual(changed, [model.engine.read { $0.trimmed + 2 }])
  }

  // MARK: Bilder

  /// Kästchen und Blöcke müssen lückenlos sein: In einer Säule aus █ und │ darf kein Bildpunkt Grund durchscheinen
  func testKaestchenOhneLuecken() async throws {
    model.reset(); await feed((0..<6).map { _ in "██ │ ┃ ║" }.joined(separator: "\r\n") + "\r\n────────"); model.caughtUp(); await settle()
    let c = pane.canvas, cell = c.geo.faces.cell, shot = try image(c)
    for (col, name) in [(0, "█"), (1, "█"), (3, "│"), (5, "┃")] {
      let x = c.geo.left + (CGFloat(col) + 0.5) * cell.width
      for y in stride(from: c.y(c.head.trimmed) + 0.5, to: c.y(c.head.trimmed + 6) - 0.5, by: 1 / 3) { XCTAssertGreaterThan(shot.light(x, y), 0.4, "\(name) bei \(y)") }
    }
    let y = c.y(c.head.trimmed + 6) + cell.height / 2
    XCTAssertTrue(stride(from: c.geo.left + 0.5, to: c.geo.left + 8 * cell.width - 0.5, by: 1 / 3).allSatisfy { x in [-0.7, -0.33, 0, 0.33, 0.7].contains { shot.light(x, y + $0) > 0.4 } }, "Linie hat Lücken")
  }
  /// Rollen, springen, ausgeben, drehen, zoomen in zufälliger Folge: Danach steht auf dem Schirm, was frisch gezeichnet dort stünde.
  /// Verliert eine Ebene ihr Bild, zeigt das nur der Bildserver. Zeilen, Bedienungshilfen und `render(in:)` wissen nichts davon.
  func testNachJedemRollenStehtAllesDa() async throws {
    var seed: UInt64 = 20_261_223
    func random(_ n: Int) -> Int { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int(seed >> 33) % n }
    var made = 0
    func lines(_ n: Int) -> String { (0..<n).map { _ in made += 1; return "\(e)[3\(made % 7 + 1)m\(made)\(e)[0m \(String(repeating: "Zeile ⏺ │ äöü ", count: made % 9))\r\n" }.joined() }
    let c = pane.canvas, px = window.traitCollection.displayScale
    func to(_ y: CGFloat) { c.setContentOffset(CGPoint(x: 0, y: (min(c.geo.home, max(0, y)) * px).rounded() / px), animated: false) }
    model.reset(); await feed("\(e)[?25l" + lines(400)); model.caughtUp(); await settle()
    for i in 0..<140 {
      var did = ""
      switch random(12) {
      case 0, 1, 2:
        let by = CGFloat(random(240) - 120), n = 5 + random(30); did = "rollt \(n) mal \(by)"
        for _ in 0..<n { to(c.contentOffset.y + by); try? await Task.sleep(for: .milliseconds(8)) }
      case 3: did = "springt"; to(CGFloat(random(max(1, Int(c.geo.home)))))
      case 4: did = "rollt ans Ende"; c.toEnd(animated: true); await settle(700)
      case 5: did = "gibt aus"; model.data(Data(lines(1 + random(60)).utf8))
      case 6: did = "ändert die Fläche"; window.frame.size = CGSize(width: 300 + random(3) * 35, height: 420 + random(3) * 110)
      case 7: did = "ändert die Schrift"; model.fontSize = [10, 13, 17][random(3)]
      case 8: did = "wechselt das Thema"; window.traitOverrides.userInterfaceStyle = random(2) == 0 ? .dark : .light
      case 9: did = "verschwindet und kommt wieder"; let v = pane.superview!; pane.removeFromSuperview(); model.data(Data(lines(3).utf8)); await settle(40); pane.frame = v.bounds; v.addSubview(pane)
      case 10: did = "hängt neu an"; if random(2) == 0 { model.reset(); model.data(Data(("\(e)[?25l" + lines(80)).utf8)) } else { model.resumed(); model.data(Data(lines(20).utf8)) }; model.caughtUp()
      default: did = "vorne und wieder hinten"; to(0); try? await Task.sleep(for: .milliseconds(20)); to(c.geo.home)
      }
      await settle(260)
      let wrong = differing(c); XCTAssertEqual(wrong, [], "Schritt \(i), \(did): Zeilen anders als frisch gezeichnet"); if !wrong.isEmpty { return }
    }
    // Und die Prüfung merkt es, wenn einer Zeile das Bild fehlt
    let row = try XCTUnwrap(c.layer.sublayers?.compactMap { $0 as? RowLayer }.filter { !$0.isHidden && c.geo.rows.dropFirst(2).prefix(4).contains($0.row) && $0.shot.cells.contains { $0.code > 32 } }.first)
    row.contents = nil; await settle(100); XCTAssertEqual(differing(c), [row.row])
  }
  /// Zeilen, die auf dem Schirm anders aussehen als frisch gezeichnet
  private func differing(_ c: Canvas) -> [Int] {
    let s = window.traitCollection.displayScale, w = Int(window.bounds.width * s), h = Int(window.bounds.height * s)
    func bitmap(_ what: String, _ draw: (CGContext) -> Void) -> [UInt8] {
      var d = [UInt8](repeating: 0, count: w * h * 4)
      d.withUnsafeMutableBytes { p in
        let ctx = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: s, y: -s); UIGraphicsPushContext(ctx); draw(ctx); UIGraphicsPopContext()
      }
      XCTAssertTrue(stride(from: 0, to: d.count, by: 4).contains { d[$0 + 1] > 150 }, "\(what) ist leer, der Vergleich sagte nichts")
      return d
    }
    let shown = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: false) }
    let seen = bitmap("Das Schirmbild") { _ in shown.draw(in: window.bounds) }
    let cell = c.geo.faces.cell, area = c.convert(c.bounds, to: window), cols = c.head.cols
    func frame(_ row: Int) -> CGRect { c.convert(CGRect(x: c.geo.left - RowLayer.over, y: c.y(row), width: CGFloat(cols) * cell.width + 2 * RowLayer.over, height: cell.height), to: window) }
    let shots = model.engine.read { t in c.geo.rows.map { row in t.line(row - t.trimmed).map { let l = $0.copy(); return WerkbankTerminal.Shot(cells: l.cells, combined: l.combined, ext: l.ext, cols: t.cols) } } }
    let fresh = bitmap("Das frisch gezeichnete Bild") { ctx in
      for (row, shot) in zip(c.geo.rows, shots) {
        guard let shot else { continue }
        let f = frame(row), l = RowLayer(); l.bounds = CGRect(origin: .zero, size: f.size); l.shot = shot; l.painter = c.painter
        ctx.saveGState(); ctx.translateBy(x: f.minX, y: f.minY); ctx.clip(to: l.bounds); l.draw(in: ctx); ctx.restoreGState()
      }
    }
    // Was darüber liegt, zählt nicht mit, rechts auch der Rollbalken nicht
    let cover = pane.subviews.filter { $0 !== c && !($0 is Typing) && !$0.isHidden && $0.alpha > 0 }.map { $0.convert($0.bounds, to: window) }
    return c.geo.rows.filter { row in
      let f = frame(row), left = Int(max(0, f.minX) * s), right = Int(min(f.maxX, area.maxX - 12) * s)
      let from = Int((max(area.minY, f.minY) * s).rounded()), upto = Int((min(area.maxY, f.maxY) * s).rounded())
      return from < upto && (from..<upto).contains { y in
        let a = (y * w + left) * 4, b = (y * w + right) * 4
        if seen[a..<b] == fresh[a..<b] { return false }
        return (left..<right).contains { x in
          let i = (y * w + x) * 4, at = CGPoint(x: (CGFloat(x) + 0.5) / s, y: (CGFloat(y) + 0.5) / s)
          return (0..<3).contains { abs(Int(seen[i + $0]) - Int(fresh[i + $0])) > 24 } && !cover.contains { $0.contains(at) }
        }
      }
    }
  }
  struct Shot {
    let data: [UInt8], w: Int, h: Int, scale: CGFloat
    func light(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
      let i = (min(h - 1, max(0, Int(y * scale))) * w + min(w - 1, max(0, Int(x * scale)))) * 4
      return CGFloat(max(data[i], data[i + 1], data[i + 2])) / 255
    }
  }
  private func image(_ c: Canvas) throws -> Shot {
    let s = c.geo.faces.scale, w = Int(c.bounds.width * s), h = Int(c.bounds.height * s)
    var data = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = try XCTUnwrap(CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: s, y: -s); ctx.translateBy(x: 0, y: -c.contentOffset.y)
    c.layer.render(in: ctx)
    return Shot(data: data, w: w, h: h, scale: s)
  }
}
