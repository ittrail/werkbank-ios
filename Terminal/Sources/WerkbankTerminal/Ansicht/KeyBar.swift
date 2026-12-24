#if canImport(UIKit)
import TerminalKern
import UIKit

/// Eine Taste auf der Leiste. Wächst mit der Schrift des Systems, nie kleiner als 44 Punkt.
final class Cap: UIControl {
  enum Face { case text(String), icon(Icon) }
  private let label = UILabel(), image = UIImageView()
  private var face: Face
  /// `big`: die Antworten auf eine Freigabe, groß und in der Farbe des Schilds „braucht dich“
  private let size: CGFloat, most: CGFloat, big: Bool
  var fire: () -> Void = {}
  /// Wiederholt sich, solange sie gehalten wird
  let repeats: Bool
  /// Beantwortet Claudes Frage, wenn eine offen ist
  var answers = false
  private var timer: Timer?
  /// Eingerastet: nur für die nächste Taste oder bis auf Weiteres
  enum Latch { case off, once, locked }
  var latch = Latch.off { didSet { if latch != oldValue { paint() } } }
  /// Was sie schickt, ist unterwegs
  var busy = false { didSet { if busy != oldValue { paint() } } }
  override var isEnabled: Bool { didSet { if isEnabled != oldValue { accessibilityTraits = isEnabled ? .keyboardKey : [.keyboardKey, .notEnabled]; paint() } } }
  /// Wirkt gerade nicht und sieht auch so aus. Gleich geht es wieder, darum sagt VoiceOver nichts von gesperrt.
  var rests = false { didSet { if rests != oldValue { expired = expired || rests; paint() } } }
  /// Der Finger liegt seit einer Zeit auf der Taste, als sie nicht wirkte oder für etwas anderes stand. Er zählt auch dann nicht, wenn er später loslässt.
  private var expired = false
  private var flat: Bool { !isEnabled || rests }
  private var turning: UIActivityIndicatorView?

  init(_ f: Face, size: CGFloat = 16, most: CGFloat = 2, big: Bool = false, repeats: Bool = false, id: String) {
    face = f; self.size = size; self.most = most; self.big = big; self.repeats = repeats
    super.init(frame: .zero)
    accessibilityIdentifier = id; isAccessibilityElement = true; accessibilityTraits = .keyboardKey
    layer.cornerRadius = 4; layer.borderWidth = 1
    setContentHuggingPriority(.init(999), for: .vertical) // stehen Leisten nebeneinander, soll keine Taste die Höhe ausfüllen
    label.textAlignment = .center; image.contentMode = .center
    for v in [label, image] {
      v.translatesAutoresizingMaskIntoConstraints = false; v.isUserInteractionEnabled = false; addSubview(v)
      NSLayoutConstraint.activate([v.centerXAnchor.constraint(equalTo: centerXAnchor), v.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }
    if repeats { addTarget(self, action: #selector(down), for: .touchDown); addTarget(self, action: #selector(up), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit]) } else { addTarget(self, action: #selector(tapped), for: .touchUpInside) }
    registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self, UITraitVerticalSizeClass.self]) { (c: Cap, _: UITraitCollection) in c.paint() }
    addInteraction(UIPointerInteraction())
    paint()
  }
  required init?(coder: NSCoder) { fatalError("nur aus dem Code") }

  func rename(_ s: String) { face = .text(s); paint() }
  private func paint() {
    switch face {
    case .text(let s): label.text = s; label.font = Look.font(size, big ? .semibold : .medium, traitCollection, most: most)
    case .icon(let i): image.image = i.image(Look.scale(18, traitCollection))
    }
    // Einmal: Rahmen. Festgehalten: ausgefüllt. Wirkungslos: flach
    let on = latch == .locked, sign = big && (!flat || busy), ink = sign ? Look.signInk : flat ? Look.quiet : on ? Look.lack : Look.ink
    label.textColor = ink; image.tintColor = ink
    backgroundColor = sign ? (isHighlighted ? Look.signDeep : Look.sign) : flat ? Look.lack : on ? Look.ink : isHighlighted || latch == .once ? Look.deep : Look.high
    layer.borderColor = (sign ? Look.signDeep : latch == .off ? Look.edge : Look.ink).resolvedColor(with: traitCollection).cgColor
    layer.borderWidth = latch == .off ? 1 : 2
    label.isHidden = busy; image.isHidden = busy
    if busy, turning == nil {
      let t = UIActivityIndicatorView(style: .medium); t.color = Look.signInk; t.translatesAutoresizingMaskIntoConstraints = false; t.isUserInteractionEnabled = false; addSubview(t); t.startAnimating(); turning = t
      NSLayoutConstraint.activate([t.centerXAnchor.constraint(equalTo: centerXAnchor), t.centerYAnchor.constraint(equalTo: centerYAnchor)])
    } else if !busy { turning?.removeFromSuperview(); turning = nil }
    invalidateIntrinsicContentSize()
  }
  override var isHighlighted: Bool { didSet { if isHighlighted != oldValue { paint() } } }
  override var intrinsicContentSize: CGSize {
    let least: CGFloat = big && !Look.low(traitCollection) ? 52 : 44, h = most < 2 ? label.intrinsicContentSize.height + 22 : Look.scale(least, traitCollection), w: CGFloat
    switch face {
    case .text: w = label.intrinsicContentSize.width + (big ? 22 : 16)
    case .icon: w = Look.scale(18, traitCollection) + 24
    }
    return CGSize(width: max(big ? 60 : 44, w), height: max(least, min(h, 76)))
  }
  override func beginTracking(_ t: UITouch, with e: UIEvent?) -> Bool { expired = rests; return !rests && super.beginTracking(t, with: e) }
  @objc private func tapped() { if !expired { fire() } }
  @objc private func down() {
    fire()
    timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.timer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { _ in MainActor.assumeIsolated { self?.fire() } } }
    }
  }
  @objc private func up() { timer?.invalidate(); timer = nil }
  override func didMoveToWindow() { super.didMoveToWindow(); if window == nil { up() } }
  override func accessibilityActivate() -> Bool { if !flat { fire() }; return isEnabled }
}

/// Tasten, die der Bildschirmtastatur fehlen. Die letzte bleibt stehen, die anderen lassen sich schieben.
final class KeyBar: UIView {
  unowned let pane: Pane
  private let scroller = UIScrollView(), row = UIStackView()
  let ctrl = Cap(.text("Strg"), id: "key.ctrl"), keyboard = Cap(.icon(.keyboard), id: "key.keyboard"), keyboardOff = Cap(.icon(.keyboardOff), id: "key.keyboardOff")
  private var language = ""

  init(_ p: Pane) {
    pane = p
    super.init(frame: .zero)
    backgroundColor = Look.lack
    accessibilityContainerType = .semanticGroup
    scroller.showsHorizontalScrollIndicator = false; scroller.alwaysBounceHorizontal = false; scroller.contentInsetAdjustmentBehavior = .never
    scroller.accessibilityIdentifier = "quer" // rollt mit Absicht zur Seite; die Prüfung der App auf zu breite Ansichten nimmt sie aus
    row.axis = .horizontal; row.spacing = 6; row.alignment = .center
    keyboard.fire = { [unowned p] in p.focus() }
    keyboardOff.fire = { [unowned p] in p.blur() }
    let last = UIStackView(arrangedSubviews: [keyboard, keyboardOff])
    for v in [scroller, last] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
    row.translatesAutoresizingMaskIntoConstraints = false; scroller.addSubview(row)
    let c = scroller.contentLayoutGuide, f = scroller.frameLayoutGuide, s = safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      scroller.leadingAnchor.constraint(equalTo: s.leadingAnchor), scroller.topAnchor.constraint(equalTo: topAnchor), scroller.bottomAnchor.constraint(equalTo: bottomAnchor),
      last.leadingAnchor.constraint(equalTo: scroller.trailingAnchor, constant: 6), last.trailingAnchor.constraint(equalTo: s.trailingAnchor, constant: -6), last.centerYAnchor.constraint(equalTo: centerYAnchor),
      row.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 6), row.trailingAnchor.constraint(equalTo: c.trailingAnchor), row.topAnchor.constraint(equalTo: c.topAnchor, constant: 5),
      row.bottomAnchor.constraint(equalTo: c.bottomAnchor, constant: -5), row.heightAnchor.constraint(equalTo: f.heightAnchor, constant: -10),
      heightAnchor.constraint(equalTo: keyboard.heightAnchor, constant: 10),
    ])
    // Das System zeichnet den Knopf zum Einfügen selbst und fragt nur beim Anlegen nach den Farben
    registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (b: KeyBar, _: UITraitCollection) in
      guard let old = b.row.arrangedSubviews.last as? UIPasteControl else { return }
      old.removeFromSuperview(); b.row.addArrangedSubview(b.pasteControl())
    }
  }
  required init?(coder: NSCoder) { fatalError("nur aus dem Code") }

  /// Passt nicht alles hinein, ist die letzte sichtbare Taste angeschnitten: So sieht man, dass es weitergeht
  override func layoutSubviews() {
    super.layoutSubviews()
    let widths = row.arrangedSubviews.map { max($0.intrinsicContentSize.width, 44) }, room = scroller.bounds.width - 6
    if room < 50 || widths.isEmpty { return }
    func cut(_ gap: CGFloat) -> CGFloat {
      var x: CGFloat = 0
      for w in widths { if x + w > room { return abs((room - x) / w - 0.5) }; x += w + gap }
      return 0
    }
    let best = stride(from: 5.0, through: 11, by: 0.5).min { cut($0) + $0 * 0.03 < cut($1) + $1 * 0.03 } ?? 5
    if row.spacing != best { row.spacing = best }
  }

  func update(_ w: Words, typing: Bool) {
    keyboard.hide(typing); keyboardOff.hide(!typing)
    ctrl.latch = pane.ctrl
    ctrl.accessibilityValue = pane.ctrl == .off ? nil : w[pane.ctrl == .once ? "ctrlOnce" : "ctrlLocked"]
    if language != w.language { language = w.language; build(w) }
    // Während eine Antwort unterwegs ist, geht keine dieser Tasten hinaus. Steht die Frage erst seit eben da, gilt das nur für die, die sie beantworten.
    let m = pane.model
    for c in row.arrangedSubviews { if let c = c as? Cap { c.rests = m.awaitsApproval && (m.waiting || !m.answerable && c.answers) } }
  }
  private func build(_ w: Words) {
    for v in row.arrangedSubviews { v.removeFromSuperview() }
    func cap(_ f: Cap.Face, _ word: String, repeats: Bool = false, _ go: @escaping () -> Void) -> Cap {
      let c = Cap(f, repeats: repeats, id: "key.\(word)"); c.accessibilityLabel = w[word]; c.fire = go
      return c
    }
    let p = pane
    func key(_ f: Cap.Face, _ word: String, _ k: Key, _ m: Mods = [], repeats: Bool = false) -> Cap { cap(f, word, repeats: repeats) { [unowned p] in p.press(k, m) } }
    ctrl.rename(w["ctrl"]); ctrl.accessibilityLabel = w["ctrl"]; ctrl.accessibilityHint = w["ctrlHint"]
    ctrl.fire = { [unowned p] in p.toggleCtrl() }
    keyboard.accessibilityLabel = w["keyboardShow"]; keyboardOff.accessibilityLabel = w["keyboardHide"]
    accessibilityLabel = w["keys"]
    let escape = key(.text("Esc"), "escape", .escape), back = key(.text("⇧Tab"), "backTab", .tab, .shift)
    escape.answers = true; back.answers = true
    let caps: [UIView] = [
      escape, key(.text("Tab"), "tab", .tab), back, ctrl,
      // Hoch und runter zuerst: Damit wählt man in Claude aus, und sie sind so auch auf dem schmalsten Gerät ohne Schieben da
      key(.icon(.up), "up", .up, repeats: true), key(.icon(.down), "down", .down, repeats: true), key(.icon(.left), "left", .left, repeats: true), key(.icon(.right), "right", .right, repeats: true),
      cap(.text("/"), "slash") { [unowned p] in p.type("/") },
    ]
    for c in caps { row.addArrangedSubview(c) }
    row.addArrangedSubview(pasteControl())
  }
  /// Nur über diesen Knopf des Systems darf eine App die Zwischenablage lesen, ohne jedes Mal zu fragen. Sein Zeichen stammt darum von Apple.
  private func pasteControl() -> UIView {
    let c = UIPasteControl.Configuration()
    c.displayMode = .iconOnly; c.cornerStyle = .fixed; c.cornerRadius = 4
    c.baseBackgroundColor = Look.high.resolvedColor(with: traitCollection); c.baseForegroundColor = Look.ink.resolvedColor(with: traitCollection)
    let p = UIPasteControl(configuration: c)
    p.target = pane; p.accessibilityIdentifier = "key.paste"
    p.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    p.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    p.layer.cornerRadius = 4; p.layer.borderWidth = 1; p.layer.borderColor = Look.edge.resolvedColor(with: traitCollection).cgColor
    return p
  }
}

/// Claude wartet auf eine Freigabe: die Antworten groß, damit es ohne Tastatur geht. Ist eine unterwegs, sind alle vier gesperrt und sagen es:
/// Ein zweiter Tipp träfe sonst eine Frage, die noch niemand gesehen hat.
final class AnswerBar: UIView {
  private let row = UIStackView(), note = UILabel(), plate = UIView(), haptic = UIImpactFeedbackGenerator(style: .medium)
  private var caps: [(send: String, cap: Cap)] = []
  /// Auch im schnellen Netz dauert es eine halbe Sekunde, bis das neue Bild steht. Der Satz soll dann nicht aufblitzen; dass die Taste gegriffen hat, zeigt gleich der Kreis darin.
  private var telling: Task<Void, Never>?
  private lazy var above = row.topAnchor.constraint(equalTo: topAnchor, constant: 8)
  private lazy var below = row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3)
  /// Neben der Leiste statt darüber: Dann stehen ihre Tasten auf derselben Höhe
  var beside = false { didSet { above.constant = beside ? 5 : 8; below.constant = beside ? -5 : -3 } }
  init(_ pane: Pane) {
    super.init(frame: .zero)
    backgroundColor = Look.lack; accessibilityContainerType = .semanticGroup
    row.axis = .horizontal; row.spacing = 8; row.distribution = .fillEqually
    caps = (1...3).map { ("\($0)", Cap(.text("\($0)"), size: 22, big: true, id: "answer.\($0)")) } + [("\r", Cap(.icon(.enter), size: 22, big: true, id: "answer.enter"))]
    for (send, c) in caps { c.fire = { [unowned pane, haptic] in haptic.impactOccurred(); pane.answer(send) }; row.addArrangedSubview(c) }
    note.numberOfLines = 0; note.textColor = Look.ink; note.textAlignment = .center; note.accessibilityIdentifier = "answer.note"
    // Der Satz liegt über der letzten Zeile, statt Platz zu nehmen: Sonst ruckte das Bild bei jeder langsamen Antwort hinauf und wieder herunter
    plate.backgroundColor = Look.lack; plate.isHidden = true
    for (v, to) in [(row, self), (plate, self), (note, plate)] { v.translatesAutoresizingMaskIntoConstraints = false; to.addSubview(v) }
    let s = safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      row.leadingAnchor.constraint(equalTo: s.leadingAnchor, constant: 8), row.trailingAnchor.constraint(equalTo: s.trailingAnchor, constant: -8),
      above, below,
      plate.bottomAnchor.constraint(equalTo: topAnchor),
      note.leadingAnchor.constraint(equalTo: s.leadingAnchor, constant: 12), note.trailingAnchor.constraint(equalTo: s.trailingAnchor, constant: -12),
      note.topAnchor.constraint(equalTo: plate.topAnchor, constant: 8), note.bottomAnchor.constraint(equalTo: plate.bottomAnchor),
    ])
  }
  required init?(coder: NSCoder) { fatalError("nur aus dem Code") }
  /// Der Satz geht über die ganze Breite, auch wenn die Tasten der Leiste daneben stehen
  func spread(over v: UIView) { NSLayoutConstraint.activate([plate.leadingAnchor.constraint(equalTo: v.leadingAnchor), plate.trailingAnchor.constraint(equalTo: v.trailingAnchor)]) }
  /// `waits`: die Antwort, die unterwegs ist. `ready`: Was zu sehen ist, ist der Stand am PC. `rests`: Es steht erst seit eben da.
  /// `quiet`: Darüber steht schon, dass etwas nicht hinausging
  func update(_ w: Words, waits: String?, ready: Bool, rests: Bool, quiet: Bool) {
    accessibilityLabel = w["answers"]
    for (i, c) in caps.enumerated() {
      c.cap.accessibilityLabel = i < 3 ? w["answer", ["n": c.send]] : w["enter"]; c.cap.accessibilityValue = waits == c.send ? w["answering"] : nil
      c.cap.busy = waits == c.send; c.cap.isEnabled = ready; c.cap.rests = ready && rests
    }
    note.font = Look.font(15, .medium, traitCollection, most: 1.5); note.text = w["answering"]
    if waits == nil || quiet { telling?.cancel(); telling = nil; plate.isHidden = true; return }
    if telling != nil { return }
    telling = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(800))
      guard let self, !Task.isCancelled else { return }
      plate.isHidden = false; UIAccessibility.post(notification: .announcement, argument: note.text)
    }
  }
}

/// Getipptes ging nicht hinaus. Der Satz bleibt länger stehen als der zur Antwort und nimmt sich darum einen Streifen: Die letzte Zeile darunter wäre sonst nicht mehr zu lesen.
final class LapseNote: UIView {
  private let note = UILabel()
  init() {
    super.init(frame: .zero)
    backgroundColor = Look.lack; isHidden = true; isUserInteractionEnabled = false
    note.numberOfLines = 0; note.textColor = Look.ink; note.textAlignment = .center; note.accessibilityIdentifier = "terminal.lapsed"
    note.translatesAutoresizingMaskIntoConstraints = false; addSubview(note)
    let s = safeAreaLayoutGuide
    NSLayoutConstraint.activate([note.leadingAnchor.constraint(equalTo: s.leadingAnchor, constant: 12), note.trailingAnchor.constraint(equalTo: s.trailingAnchor, constant: -12), note.topAnchor.constraint(equalTo: topAnchor, constant: 8), note.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8)])
  }
  required init?(coder: NSCoder) { fatalError("nur aus dem Code") }
  func update(_ w: Words, on: Bool) {
    note.font = Look.font(15, .medium, traitCollection, most: 1.5); note.text = w["lapsed"]
    hide(!on)
  }
  /// Gleich und vor dem Vorlesen der nächsten Taste, sonst tippte man blind weiter
  func say() { UIAccessibility.post(notification: .announcement, argument: NSAttributedString(string: note.text ?? "", attributes: [.accessibilitySpeechAnnouncementPriority: UIAccessibilityPriority.high])) }
}
#endif
