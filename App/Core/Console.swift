import SwiftUI
import WerkbankKern
import WerkbankTerminal

/// Eine Rückfrage vor dem Einfügen. Beantwortet wird sie genau einmal, wenn ihr Blatt zu ist.
@MainActor final class Pasting {
  let text: String, runs: Int
  /// Die letzte Zeile ohne Umbruch wartet auf Enter. Sie läuft nicht mit, zählt aber zu dem, was eingefügt wird.
  var lines: Int { runs + (open ? 1 : 0) }
  var open: Bool { text.last?.isNewline != true }
  private var done: ((Bool) -> Void)?
  init(text: String, runs: Int, done: @escaping (Bool) -> Void) { self.text = text; self.runs = runs; self.done = done }
  func answer(_ yes: Bool) { done?(yes); done = nil }
}

/// Brücke zwischen einem Terminal am PC und der Ansicht hier. Lebt, solange die Sitzung offen ist, auch wenn gerade der Verlauf zu sehen ist.
@MainActor @Observable final class Console: TerminalOutput {
  let pty: String
  let model: TerminalModel
  @ObservationIgnored private let client: Client
  @ObservationIgnored private var term: Term?
  @ObservationIgnored private var left: Date?
  @ObservationIgnored private var views = 0
  @ObservationIgnored private var resting: Task<Void, Never>?
  /// So lange bleibt es nach dem Abschicken aus dem Verlauf noch angehängt
  @ObservationIgnored private let linger: Duration
  @ObservationIgnored private var used = Date.now
  /// Am PC gerade nicht zu haben: nicht mehr freigegeben, oder er ist neu gestartet. Kein Ende, denn es kann wiederkommen. Der letzte Schirm bleibt stehen, nur getippt wird nicht.
  private(set) var away = false
  var attached: Bool { term != nil }
  /// Seit wann es niemand braucht; `nil`, solange es zu sehen oder angehängt ist
  var idle: Date? { views == 0 && term == nil ? used : nil }
  @ObservationIgnored private var size: (cols: Int, rows: Int)?
  /// Fremder Link aus der Ausgabe, Dateien aus Zwischenablage und Ziehen, neue Schriftgröße: Darum kümmert sich die Ansicht
  @ObservationIgnored var onLink: ((String) -> Void)?
  @ObservationIgnored var onAttach: (([NSItemProvider]) -> Void)?
  @ObservationIgnored var onFont: ((Double) -> Void)?
  @ObservationIgnored var onPaste: ((Pasting) -> Void)?
  /// Eine Antwort auf Claudes Frage ist am PC angekommen
  @ObservationIgnored var onAnswered: (() -> Void)?
  /// Zuletzt gewünschte Größe: Damit startet Claude gleich richtig
  static private(set) var lastSize: (cols: UInt16, rows: UInt16) = (80, 30)

  init(pty: String, client: Client, linger: Duration = .seconds(20)) {
    self.pty = pty; self.client = client; self.linger = linger; model = TerminalModel()
    model.output = self
  }
  /// Baut SwiftUI die Seite neu auf, etwa beim Drehen oder Teilen am iPad, erscheint die neue Ansicht, bevor die alte verschwindet. Darum hängt erst die letzte ab:
  /// Sonst stünde das Terminal da und nähme nichts mehr an.
  func appear() { views += 1; attach() }
  func disappear() { views = max(0, views - 1); leave() }
  /// Ist noch eine Antwort unterwegs, bleibt es so lange angehängt: Wer kurz in den Verlauf und zurück wechselt, stünde sonst wieder vor der alten Frage, und die Tasten wären frei.
  private func leave() { if views == 0, model.answering == nil { detach() } }
  private func attach() {
    guard term == nil else { return }
    // Die Konsole von Windows malt den Bildschirm selbst neu, die anderer Systeme nicht
    model.windows = client.osOf(id: pty) == .windows
    model.outdated()
    let resume = left.map { Date.now.timeIntervalSince($0) < 55 } ?? false
    term = client.attach(pty: pty, sink: sink(), resume: resume)
    if let size { term?.resize(cols: UInt16(clamping: size.cols), rows: UInt16(clamping: size.rows)) }
  }
  func detach() { guard term != nil else { return }; term?.detach(); term = nil; left = .now; used = .now; away = false }
  func sink() -> Sink { Sink(model) { [weak self] a in DispatchQueue.main.async { MainActor.assumeIsolated { if let self, self.away != a { self.away = a } } } } }
  func send(_ text: String) { attach(); term?.sendPrompt(text: text); rest() }
  /// Kam eine Datei fertig an, während eine Antwort unterwegs ist, wartet ihr Pfad so lange
  func insert(_ text: String) {
    guard model.answering != nil else { attach(); term?.paste(text: text); rest(); return }
    Task { [weak self] in while self?.model.answering != nil { try? await Task.sleep(for: .milliseconds(100)) }; self?.insert(text) }
  }
  /// Ein angehängtes Terminal gilt am PC als gesehen, und er parkt die Sitzung nie. Sieht hier niemand hin, hängt es darum bald wieder ab.
  private func rest() {
    resting?.cancel()
    resting = Task { [weak self, linger] in try? await Task.sleep(for: linger); if let self, !Task.isCancelled, views == 0 { detach() } }
  }

  func write(_ text: String) { term?.write(bytes: Data(text.utf8)) }
  /// Der Kern kehrt erst zurück, wenn der PC sie ausgeführt hat und das neue Bild hier ist. Kam sie nicht an, sagt er den Grund als `unsent`.
  func answer(_ text: String) async -> Bool {
    guard let ok = await term?.answer(data: Data(text.utf8)) else { return false }
    // Nach einem kurzen Abriss steht die Leitung schon wieder, das Bild ist aber noch von vorher. Neu angehängt sagt der PC, was jetzt dasteht, und erst damit gibt das Terminal die Tasten frei.
    if ok { onAnswered?() } else if views > 0, !away { detach(); attach() }
    // Als unterwegs gilt sie noch, bis das hier zurück ist
    if views == 0 { Task { while model.answering != nil { await Task.yield() }; leave() } }
    return ok
  }
  // Klammern setzt der Kern selbst, er kennt den Zustand des Programms am PC
  func paste(_ text: String, bracketed: Bool) { term?.paste(text: text) }
  /// Wie viele Zeilen sofort losliefen, weiß nur der Kern. Bei Claude, zsh und neuem bash ist es keine, und niemand wird gefragt.
  func runsAtOnce(_ text: String) async -> Int { Int(await term?.runsAtOnce(text: text) ?? 0) }
  func mayPaste(_ text: String, runs: Int) async -> Bool {
    guard let onPaste else { return false }
    return await withCheckedContinuation { c in onPaste(Pasting(text: text, runs: runs) { c.resume(returning: $0) }) }
  }
  func resize(cols: Int, rows: Int) {
    size = (cols, rows); Self.lastSize = (UInt16(clamping: cols), UInt16(clamping: rows))
    term?.resize(cols: UInt16(clamping: cols), rows: UInt16(clamping: rows))
  }
  func takeSize() { term?.takeSize() }
  func open(link: String) { onLink?(link) }
  func attach(_ items: [NSItemProvider]) { onAttach?(items) }
  func fontSizeChanged(_ points: Double) { onFont?(points) }

  final class Sink: TermSink, @unchecked Sendable {
    let model: TerminalModel
    private let gone: @Sendable (Bool) -> Void
    init(_ m: TerminalModel, _ g: @escaping @Sendable (Bool) -> Void) { model = m; gone = g }
    // Was noch nachgereicht werden sollte, kommt nicht mehr: Zu sehen ist, was schon da ist
    func away() { model.caughtUp(); gone(true) }
    func reset() { model.reset(); gone(false) }
    func resumed() { model.resumed(); gone(false) }
    func data(bytes: Data) { model.data(bytes) }
    func size(cols: UInt16, rows: UInt16, mine: Bool, by: String) { model.size(cols: Int(cols), rows: Int(rows), mine: mine, by: by) }
    func caughtUp() { model.caughtUp() }
    func ended(code: Int32) { model.ended(code: code); gone(false) }
  }
}
