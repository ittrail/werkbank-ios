import Foundation
import Observation
import TerminalKern

/// Ein Terminal, unabhängig davon, ob es gerade zu sehen ist. Die App hält es am Leben, solange die Sitzung offen ist;
/// `TerminalScreen(model:)` zeigt es an und darf jederzeit verschwinden und wiederkommen.
///
///     let model = TerminalModel(output: bridge, fontSize: settings.terminalFont)
///     final class Sink: TermSink {                       // Rückrufe des Rust-Kerns, aus seinem Faden
///       let model: TerminalModel
///       func reset() { model.reset() }
///       func data(bytes: Data) { model.data(bytes) }
///       func size(cols: UInt16, rows: UInt16, mine: Bool, by: String) { model.size(cols: Int(cols), rows: Int(rows), mine: mine, by: by) }
///       func resumed() { model.resumed() }
///       func caughtUp() { model.caughtUp() }
///       func ended(code: Int32) { model.ended(code: code) }
///     }
@MainActor @Observable public final class TerminalModel {
  public init(output: (any TerminalOutput)? = nil, fontSize: Double = 13) {
    let post = Post()
    engine = Engine { DispatchQueue.main.async { MainActor.assumeIsolated { post.model?.fetch() } } }
    self.output = output; self.fontSize = fontSize
    post.model = self
#if canImport(UIKit)
    _ = Keyboard.shared // hört ab jetzt zu, auch wenn die Tastatur vor der Ansicht da ist
#endif
  }

  @ObservationIgnored public weak var output: (any TerminalOutput)?
  @ObservationIgnored let engine: Engine
  @ObservationIgnored weak var screen: (any Screen)?
  /// `focus()` oder `openFind()`, bevor es eine Ansicht gab
  @ObservationIgnored var wantsFocus = false
  @ObservationIgnored var wantsFind = false
  private final class Post: @unchecked Sendable { @MainActor weak var model: TerminalModel? }

  // MARK: Vom Kern, aus jedem Faden, der Reihe nach

  /// Neuer Anfang: Bildschirm und Verlauf leeren. Danach kommt der bisherige Inhalt, dann `caughtUp`.
  nonisolated public func reset() { engine.reset() }
  /// Gleich wird angehängt: Was von früher dasteht, bleibt zu lesen, ist bis zu `caughtUp` aber nicht mehr zu beantworten
  nonisolated public func outdated() { engine.outdated() }
  /// Weiter nach einer Pause oder einem Abriss: Der Bildschirm bleibt, es folgt nur Verpasstes, dann `caughtUp`.
  nonisolated public func resumed() { engine.resumed() }
  /// Alles Nachgereichte ist da. Bis hierher beantwortet das Terminal nichts und zeigt nichts Neues; nach einem `reset` rollt es dann ans Ende.
  nonisolated public func caughtUp() { engine.caughtUp() }
  nonisolated public func data(_ bytes: Data) { engine.data(bytes) }
  /// Es gilt diese Größe. `mine`: Dieses Gerät bestimmt sie, sonst `by`.
  nonisolated public func size(cols: Int, rows: Int, mine: Bool, by: String) { engine.size(.init(cols, rows), mine: mine, by: by) }
  nonisolated public func ended(code: Int32) { engine.ended(code) }

  // MARK: Von der App

  /// Recht „arbeiten“. Ohne es bleibt Auswählen, Kopieren, Suchen und Blättern.
  public var canWork = true { didSet { if canWork != oldValue { engine.mayAnswer(canWork); if !canWork { close() }; screen?.settingsChanged() } } }
  /// Der Rechner läuft unter Windows. Vor dem Anhängen setzen; danach richtet sich, was bei einem Wechsel der Größe geschieht.
  public var windows = true { didSet { engine.windows(windows) } }
  /// Claude wartet auf eine Freigabe: 1, 2, 3 und Enter stehen groß über der Tastatur
  public var awaitsApproval = false { didSet { if awaitsApproval != oldValue { seen = nil; touched = false; begin(); screen?.settingsChanged() } } }
  /// Schriftgröße in Punkt, vor der Vergrößerung durch das System
  public var fontSize: Double { didSet { if fontSize != oldValue { screen?.settingsChanged() } } }
  /// VoiceOver sagt neue Zeilen an
  public var speaksOutput = false { didSet { if speaksOutput != oldValue { screen?.settingsChanged() } } }
  /// `de` oder `en`; `nil` folgt dem System
  public var language: String? { didSet { if language != oldValue { screen?.settingsChanged() } } }

  // MARK: Stand

  /// Es steht etwas Lesbares da. Vorher zeigt die App besser den Verlauf.
  public private(set) var hasContent = false
  /// Der PC, an dem gerade ein anderes Gerät die Größe bestimmt; leer, wenn es dieses hier ist
  public private(set) var sizedBy = ""
  /// Gesetzt, sobald der Prozess zu Ende ist
  public private(set) var exitCode: Int32?
  public private(set) var title = ""
  /// Die Antwort, die gerade zum PC unterwegs ist. Solange die Frage hier noch steht, geht von Hand nichts anderes hinaus, und Verworfenes wird nicht aufgehoben:
  /// Am PC kann schon die nächste Frage offen sein, und die hat noch niemand gesehen.
  public private(set) var answering: String?
  /// Was zu sehen ist, kann älter sein als der Stand am PC
  @ObservationIgnored private var stale = false
  @ObservationIgnored private var turns = 0
  /// Die letzte Antwort kam nicht an. Riss es nur kurz ab, steht die Leitung vielleicht schon wieder, das Bild ist aber noch das alte: Es gilt erst, wenn alles nachgereicht ist.
  @ObservationIgnored private var behind = false
  @ObservationIgnored private var reply = Reply()
  /// So lange muss eine Frage am Schirm stehen, bevor eine Antwort zählt: Ein ungeduldiger zweiter Tipp träfe sonst die nächste, kaum dass sie da ist
  static let grace = Duration.milliseconds(600)
  /// Läuft in der Frage selbst etwas mit, ein Zähler oder ein Fortschritt, käme man sonst nie zum Antworten: Ändert sich nur ihr Text zum dritten Mal, ist sie spätestens so lange
  /// nach ihrem Anfang gelesen, und weitere solche Änderungen sperren nicht mehr. Die ersten beiden zählen voll, denn es kann wirklich eine andere Frage mit derselben Auswahl sein.
  static let most = Duration.seconds(2)
  /// Stand der Text so lange still, läuft nichts mit
  static let still = Duration.seconds(5)
  /// Seit wann die Frage am Schirm steht, wann sich ihr Text zuletzt änderte und wie oft
  @ObservationIgnored private var since: ContinuousClock.Instant?
  @ObservationIgnored private var changed: ContinuousClock.Instant?
  @ObservationIgnored private var changes = 0
  /// Was zu sehen ist, steht noch nicht so lange da
  @ObservationIgnored private(set) var fresh = true
  @ObservationIgnored private var seen: Question?
  @ObservationIgnored private var reading: Task<Void, Never>?
  /// Seit der letzten Antwort stand schon ein neues Bild da
  @ObservationIgnored private var begun = false
  /// Der Mensch hat in dieser Frage etwas geschrieben oder gewählt
  @ObservationIgnored private var touched = false
  /// Bei Eingefügtem ist noch offen, ob es gleich hinausdarf. Was inzwischen kommt, wartet hier dahinter: Ein schnelles Enter überholte es sonst und führte etwas anderes aus.
  @ObservationIgnored private var later: [() -> Void]?
  /// Der Mensch wird gerade gefragt. Was er dabei noch tippt, galt dem Eingefügten.
  @ObservationIgnored private var asking = false
  /// Getipptes und Eingefügtes, das nicht hinausdarf
  @ObservationIgnored private var lapse = Lapse()
  var lapsing: Bool { lapse.on }
  /// Der Satz dazu steht da, bis wieder etwas hinausgeht: Wie lange jemand zum Lesen oder Anhören braucht, weiß hier niemand
  @ObservationIgnored private(set) var lapsed = false
  @ObservationIgnored private var resting: Task<Void, Never>?

  // MARK: Befehle

  /// Setzt Text in das Eingabefeld, ohne ihn abzuschicken
  public func insert(_ text: String) {
    let clean = Input.pasted(text)
    guard !clean.isEmpty, writable, !asking else { return }
    if later != nil { later?.append { [weak self] in self?.insert(text) }; return }
    if waiting || lapse.takes(answer: picks(clean)) { drop(clean); return }
    // Auch eine eingefügte 1 ist die Antwort
    if awaitsApproval, kind(clean) == .answer { if answerable { answer(clean) } else { drop(clean) }; return }
    guard clean.contains("\r"), let output else { put(clean); return }
    let typing = screen?.isTyping == true
    later = []
    Task { [weak self] in
      let runs = await output.runsAtOnce(clean)
      guard let self else { return }
      let rest = later ?? []; later = nil
      if runs == 0 { if takes { put(clean) }; for go in rest { go() }; return }
      asking = true; screen?.forgot()
      let yes = await output.mayPaste(clean, runs: runs)
      asking = false
      if yes, takes { put(clean) }
      // Unter einer Rückfrage geht die Tastatur zu
      if typing { focus() }
    }
  }
  private func put(_ clean: String) { reply.pasted(); touched = true; went(text: true); paste(clean); screen?.wrote() }
  /// Das Terminal ist wieder zu sehen, etwa nach der Sperre der App: Inzwischen kann etwas anderes dastehen
  public func returned() { begin() }
  /// Getipptes kam nicht an. Die Tastatur hielte es sonst weiter für geschrieben und löschte beim nächsten Ersetzen ebenso viele fremde Zeichen.
  public func lost() { screen?.forgot() }
  public func focus() { if let screen { screen.focus() } else { wantsFocus = true } }
  public func blur() { wantsFocus = false; screen?.blur() }
  public func openFind() { if let screen { screen.openFind() } else { wantsFind = true } }

  // MARK: Innen

  /// Holt, was sich getan hat. Beobachtet wird nur, was sich wirklich ändert: Sonst rechnete SwiftUI bei jeder Ausgabe neu.
  func fetch() {
    let n = engine.take()
    if hasContent != n.hasContent { hasContent = n.hasContent }
    if exitCode != n.exit { exitCode = n.exit; if n.exit != nil { close(); screen?.answersChanged() } }
    if title != n.title { title = n.title }
    if sizedBy != n.by { sizedBy = n.by; screen?.settingsChanged() }
    if stale != n.stale { stale = n.stale; screen?.settingsChanged() }
    if turns != n.turns { turns = n.turns; behind = false; begin() }
    if let w = n.wish { output?.resize(cols: w.cols, rows: w.rows) }
    if !n.answers.isEmpty { output?.write(n.answers) }
    screen?.outputChanged()
  }
  /// Tasten und Text von Hand. Wer nur zusieht, schreibt nicht. `answers`: ein Klick, mit dem das Programm eine Wahl trifft
  func write(_ s: String, answers: Bool = false) {
    guard writable, !s.isEmpty else { return }
    if asking { screen?.forgot(); return }
    if later != nil { later?.append { [weak self] in self?.write(s, answers: answers) }; return }
    // Ein Tipp auf eine große Taste, Esc und Strg+C sind nie der Rest eines Textes. Wer abbrechen will, muss aber erfahren, dass es nicht ankam.
    let typed = !answers && s != "\u{1B}" && s != "\u{3}"
    func refuse() { if typed { drop(s) } else if !answers, !lapsed { tell() } }
    if waiting || typed && lapse.takes(answer: picks(s)) { refuse(); return }
    guard awaitsApproval else { reply = Reply(); went(text: typed); output?.write(s); return }
    switch answers ? .answer : kind(s) {
    case .answer: if answerable { answer(s) } else { screen?.forgot(); refuse() }
    case .paste: touched = true; went(text: true); paste(s)
    case .other: touched = true; went(text: true); output?.write(s)
    }
  }
  /// Eine Antwort, die verfällt, beendet auch keinen Text, an dem jemand schreibt
  private func kind(_ s: String) -> Reply.Kind {
    var r = reply
    let k = r.kind(s)
    if k != .answer || answerable { reply = r }
    return k
  }
  /// Dem Programm gemeldet, nicht getippt
  func report(_ s: String) { if canWork, exitCode == nil { output?.write(s) } }
  private func paste(_ s: String) { output?.paste(s, bracketed: engine.read { $0.modes.bracketedPaste }) }
  private func answer(_ s: String) {
    screen?.forgot()
    guard let output, answerable else { return }
    went(text: false); answering = s; begun = false; screen?.settingsChanged()
    Task {
      let arrived = await output.answer(s)
      answering = nil
      // Die nächste Frage kann genauso aussehen wie die vorige, etwa derselbe Befehl noch einmal
      if !arrived { behind = true } else if !begun { begin() }
      screen?.settingsChanged()
    }
  }

  // MARK: Verfallenes

  private func drop(_ s: String) {
    let first = !lapse.on
    lapse.drop(s); screen?.forgot()
    if first || !lapsed { tell() }
    if resting != nil { return }
    resting = Task { [weak self] in
      while let m = self, !m.lapse.idle {
        let from = ContinuousClock.now
        try? await Task.sleep(for: Lapse.step)
        // Kam der Schritt viel zu spät, hing die App, und was inzwischen getippt wurde, kommt erst noch
        if ContinuousClock.now - from < Lapse.step * 3 { m.lapse.rest(locked: m.awaitsApproval && !m.answerable) }
      }
      self?.resting = nil
    }
  }
  private func tell() { lapsed = true; screen?.answersChanged(); screen?.refused() }
  /// Es geht wieder etwas hinaus. Eine Antwort beendet das Verfallen nicht, denn der Rest des Textes kann noch kommen.
  private func went(text: Bool) { if text { lapse.sent() }; if lapsed { lapsed = false; screen?.answersChanged() } }
  /// Hier schreibt niemand mehr
  private func close() { lapse = Lapse(); lapsed = false }
  /// Enter und Ähnliches, eine Ziffer nur, solange Claude etwas fragt
  private func picks(_ s: String) -> Bool { var r = reply; return r.kind(s) == .answer && (awaitsApproval || (s.unicodeScalars.first?.value ?? 0) < 0x20) }

  // MARK: Die Frist

  /// Ab dem nächsten fertigen Bild muss die Frage von vorn stehen bleiben. Wer in dieser Zeit antwortet, hat sie nicht gelesen: Das verfällt, ohne Nachholen.
  /// `anew: false`: Es ist dieselbe Frage, nur läuft in ihr etwas mit.
  func begin(anew: Bool = true) {
    let coming = fresh && reading == nil
    fresh = true; begun = true; reading?.cancel(); reading = nil
    if anew { since = nil; changed = .now; changes = 0 }
    if awaitsApproval { if anew || !coming { screen?.appeared() }; screen?.answersChanged() }
  }
  /// Was gerade gezeichnet wurde. Sagt, ob es eine andere Frage ist als zuletzt; läuft in ihr nur etwas mit, bleibt stehen, wohin jemand gerollt hat.
  func drew(_ q: Question) -> Bool {
    let other = seen.map { $0.text != q.text || !touched && $0.choices != q.choices } ?? true, now = ContinuousClock.now
    let same = answering == nil && (seen.map { $0.differs(q) <= (touched ? 1 : 0) } ?? false) && changed.map { now - $0 <= Self.still } ?? false
    seen = q
    if !other { return false }
    if !same { touched = false; begin(); return true }
    changes += 1; changed = now
    if changes < 3 { touched = false; begin(anew: false); return true }
    if fresh || since.map({ now - $0 < Self.most }) ?? true { begin(anew: false) }
    return false
  }
  /// Es steht am Schirm
  func onScreen() {
    reading?.cancel()
    let now = ContinuousClock.now, from = since ?? now, rest = changes < 3 ? Self.grace : min(Self.grace, from + Self.most - now)
    since = from
    reading = Task {
      if rest > .zero { try? await Task.sleep(for: rest) }
      if Task.isCancelled { return }
      fresh = false; reading = nil; screen?.answersChanged()
    }
  }

  /// Ist die Frage weg, wartet niemand mehr auf die Quittung ihrer Antwort. Kommt gleich die nächste, gilt die Sperre wieder.
  var waiting: Bool { awaitsApproval && answering != nil }
  /// Hier darf geschrieben werden, auch wenn es gerade verfällt
  var writable: Bool { canWork && exitCode == nil }
  var takes: Bool { writable && !waiting }
  /// Die Tasten zum Antworten gelten dem, was gerade zu sehen ist
  var current: Bool { takes && !stale && !behind }
  var answerable: Bool { current && !fresh }
}

/// Die Ansicht, die ein Terminal gerade zeigt
@MainActor protocol Screen: AnyObject {
  var isTyping: Bool { get }
  func outputChanged()
  func settingsChanged()
  /// Ob eine Antwort zählt, ist jetzt anders
  func answersChanged()
  /// Etwas Neues steht da oder ist wieder zu sehen: Sobald es am Schirm ist, ruft die Ansicht `onScreen`
  func appeared()
  /// Es ging etwas ans Programm: Wer schreibt, will das Ende sehen
  func wrote()
  /// Was zuletzt getippt wurde, steht nicht oder vielleicht nicht im Programm
  func forgot()
  /// Getipptes geht gerade nicht hinaus
  func refused()
  func focus()
  func blur()
  func openFind()
}
