#if canImport(UIKit)
import TerminalKern
import UIKit
import UniformTypeIdentifiers

/// Alles zusammen: oben Hinweis und Suche, in der Mitte das Terminal, unten Freigabe und Tasten. Weicht der Tastatur selbst aus.
final class Pane: UIView, Screen, UIDropInteractionDelegate {
  let model: TerminalModel
  private(set) var words = Words(nil)
  private(set) lazy var canvas = Canvas(model: model)
  private lazy var typing = Typing(self)
  private lazy var bar = KeyBar(self)
  private lazy var answers = AnswerBar(self)
  private lazy var find = FindBar(self)
  private(set) lazy var sized = SizedBar()
  private let lost = LapseNote()
  private let under = UIView(), end = Cap(.icon(.toEnd), id: "terminal.toEnd")
  private let top = UIStackView(), bottom = UIStackView()
  /// Der Satz über Verfallenes schiebt sich dazwischen. Die gemeldete Größe bleibt, sonst bräche der PC alles um.
  private lazy var settled = canvas.bottomAnchor.constraint(equalTo: bottom.topAnchor)
  private lazy var raised = canvas.bottomAnchor.constraint(equalTo: lost.topAnchor)
  private lazy var lift = bottom.bottomAnchor.constraint(equalTo: bottomAnchor)
  private lazy var share = { let c = answers.widthAnchor.constraint(equalTo: bottom.widthAnchor, multiplier: 0.42); c.priority = .init(999); return c }()
  private(set) var ctrl = Cap.Latch.off
  private var ctrlAt = Date.distantPast, active = false
  /// Grund rund um die Zeilen; das Programm kann ihn ändern
  var ground: UIColor? { didSet { backgroundColor = ground } }

  init(model: TerminalModel) {
    self.model = model
    super.init(frame: .zero)
    clipsToBounds = true
    canvas.pane = self
    end.fire = { [weak self] in self?.canvas.toEnd(animated: true) }
    end.isHidden = true; end.accessibilityTraits = .button
    sized.isHidden = true; sized.take.fire = { [weak self] in self?.takeSize() }
    find.isHidden = true; answers.isHidden = true; under.backgroundColor = Look.lack
    for s in [top, bottom] { s.axis = .vertical }
    top.addArrangedSubview(sized); top.addArrangedSubview(find); bottom.addArrangedSubview(answers); bottom.addArrangedSubview(bar)
    for v in [typing, canvas, under, top, bottom, end, lost] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
    NSLayoutConstraint.activate([
      top.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor), top.leadingAnchor.constraint(equalTo: leadingAnchor), top.trailingAnchor.constraint(equalTo: trailingAnchor),
      bottom.leadingAnchor.constraint(equalTo: leadingAnchor), bottom.trailingAnchor.constraint(equalTo: trailingAnchor),
      lift,
      under.topAnchor.constraint(equalTo: bottom.topAnchor), under.leadingAnchor.constraint(equalTo: leadingAnchor), under.trailingAnchor.constraint(equalTo: trailingAnchor), under.bottomAnchor.constraint(equalTo: bottomAnchor),
      canvas.topAnchor.constraint(equalTo: top.bottomAnchor, constant: Canvas.pad), settled, canvas.leadingAnchor.constraint(equalTo: leadingAnchor), canvas.trailingAnchor.constraint(equalTo: trailingAnchor),
      typing.leadingAnchor.constraint(equalTo: leadingAnchor), typing.topAnchor.constraint(equalTo: topAnchor), typing.widthAnchor.constraint(equalToConstant: 1), typing.heightAnchor.constraint(equalToConstant: 1),
      end.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -10), end.bottomAnchor.constraint(equalTo: canvas.bottomAnchor, constant: -10),
      lost.leadingAnchor.constraint(equalTo: leadingAnchor), lost.trailingAnchor.constraint(equalTo: trailingAnchor), lost.bottomAnchor.constraint(equalTo: bottom.topAnchor),
    ])
    answers.spread(over: bottom)
    pasteConfiguration = UIPasteConfiguration(acceptableTypeIdentifiers: [UTType.plainText.identifier, UTType.image.identifier, UTType.fileURL.identifier, UTType.data.identifier])
    addInteraction(UIDropInteraction(delegate: self))
    registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self, UITraitVerticalSizeClass.self]) { (p: Pane, _: UITraitCollection) in p.settingsChanged() }
    NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoves), name: Keyboard.moves, object: nil)
    ground = canvas.backgroundColor
    settingsChanged()
  }
  required init?(coder: NSCoder) { fatalError("nur aus dem Code") }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil { if model.screen === self { model.screen = nil; model.begin() }; return }
    model.screen = self; model.begin()
    settingsChanged(); outputChanged()
    // Erst nach dem Einbau: Vorher lehnt das System die Tastatur ab
    DispatchQueue.main.async { [weak self] in
      guard let self, window != nil else { return }
      if model.wantsFocus { model.wantsFocus = false; focus() }
      if model.wantsFind { model.wantsFind = false; openFind() }
    }
  }
  /// Zeilen und Tasten gleiten mit der Tastatur
  @objc private func keyboardMoves() {
    if window == nil { return }
    setNeedsLayout()
    if -lift.constant == covered { return }
    let k = Keyboard.shared
    UIView.animate(withDuration: k.duration, delay: 0, options: [k.curve, .beginFromCurrentState, .allowUserInteraction]) { self.layoutIfNeeded() }
  }
  /// Von der Tastatur, sonst vom Strich am unteren Rand
  private var covered: CGFloat { max(Keyboard.shared.covers(self), safeAreaInsets.bottom) }
  override func safeAreaInsetsDidChange() { super.safeAreaInsetsDidChange(); setNeedsLayout() }
  override func layoutSubviews() {
    if lift.constant != -covered { lift.constant = -covered }
    if canvas.foreign {
      sized.fit(bounds.width)
      // Wartet eine Freigabe und ist wenig Platz, geht die Frage vor. Wer die Größe bestimmt, steht danach wieder da.
      let hide = canvas.asked && bounds.height - covered - safeAreaInsets.top - high(bottom) - high(sized) - (lost.isHidden ? 0 : high(lost)) < canvas.need
      if sized.isHidden != hide { sized.isHidden = hide }
    }
    super.layoutSubviews()
    bottom.layoutIfNeeded()
    // Wer sucht, soll am Rechner nichts umbrechen, auch wenn dafür die Tastatur aufgeht
    if !find.isHidden, canvas.room.width == bounds.width { return }
    if Keyboard.shared.turning(typing: active) { Keyboard.shared.settle(); return }
    let low = bottom.frame.maxY - (bar.isHidden ? 0 : bar.frame.height)
    canvas.room = CGSize(width: bounds.width, height: low - safeAreaInsets.top - Canvas.pad)
  }

  private func high(_ v: UIView) -> CGFloat { v.systemLayoutSizeFitting(CGSize(width: bounds.width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height }

  // MARK: Screen

  func outputChanged() { canvas.changed(); if !find.isHidden { find.again() } }
  func settingsChanged() {
    words = Words(model.language)
    if !model.canWork { if active { blur() }; ctrl = .off; forgot() }
    bar.hide(!model.canWork); under.hide(bar.isHidden); answers.hide(!(model.canWork && model.awaitsApproval))
    answersChanged(); find.update(words)
    // Im Querformat stehen Antworten und Tasten nebeneinander: Übereinander bliebe von der Frage nichts zu sehen
    let low = Look.low(traitCollection)
    bottom.axis = low ? .horizontal : .vertical; bottom.alignment = low ? .bottom : .fill; share.isActive = low; answers.beside = low
    sized.update(words, foreign: !model.sizedBy.isEmpty, canWork: model.canWork)
    end.accessibilityLabel = words["toEnd"]
    setNeedsLayout(); canvas.settingsChanged()
  }
  func answersChanged() {
    bar.update(words, typing: active); lost.update(words, on: model.lapsed)
    if raised.isActive != model.lapsed { NSLayoutConstraint.deactivate([settled, raised]); (model.lapsed ? raised : settled).isActive = true }
    answers.update(words, waits: model.waiting ? model.answering : nil, ready: model.current, rests: model.fresh, quiet: model.lapsed)
  }
  func refused() { lost.say() }
  func appeared() { canvas.appeared() }
  func forgot() { typing.forget() }
  func wrote() { typing.forget(); canvas.selection = nil; canvas.toEnd(animated: false) }
  var isTyping: Bool { active }
  func focus() { if model.canWork, !active { _ = typing.becomeFirstResponder() } }
  func blur() { _ = typing.resignFirstResponder() }
  func openFind() {
    if find.isHidden { focusBack = active; find.isHidden = false; layoutIfNeeded() }
    find.open(canvas.hand.text.flatMap { $0.contains("\n") ? nil : $0 })
  }
  func closeFind() {
    if find.isHidden { return }
    if focusBack { focus() } // vor dem Schließen, sonst ginge die Tastatur kurz zu
    find.shut(); find.isHidden = true
    setNeedsLayout()
  }
  /// Vor dem Suchen stand die Tastatur im Terminal
  private var focusBack = false

  func typingChanged(_ on: Bool) {
    active = on; setNeedsLayout()
    bar.update(words, typing: on); canvas.refresh()
    let mine = !canvas.foreign
    if mine, model.engine.read({ $0.modes.focus }) { model.report(on ? "\u{1B}[I" : "\u{1B}[O") }
  }
  func canvasMoved() {
    let hide = canvas.geo.wheel || canvas.following || canvas.heading
    if end.isHidden != hide { end.isHidden = hide }
  }
  /// Zeilen haben andere Nummern bekommen: Fundstellen stimmen nicht mehr
  func textMoved() { if !find.isHidden { find.again() } }

  // MARK: Schreiben

  /// Strg wartet auf seine Taste
  var takesMods: Bool { ctrl != .off }
  func toggleCtrl() {
    let quick = Date.now.timeIntervalSince(ctrlAt) < 0.45
    ctrlAt = .now
    ctrl = ctrl == .off ? .once : ctrl == .once && quick ? .locked : .off
    bar.update(words, typing: active)
    if ctrl != .off { focus() } // ohne Tastatur gäbe es nichts, worauf es wirken könnte
  }
  private func mods(_ m: Mods) -> Mods {
    if ctrl == .off { return m }
    if ctrl == .once { ctrl = .off; bar.update(words, typing: active) }
    return m.union(.ctrl)
  }
  func send(_ s: String, answers: Bool = false) {
    if s.isEmpty { return }
    if canvas.selection != nil { canvas.selection = nil }
    model.write(s, answers: answers); canvas.toEnd(animated: false)
  }
  func press(_ k: Key, _ m: Mods = []) {
    let app = model.engine.read { $0.modes.appCursor }
    if k != .backspace { typing.forget() }
    send(Input.bytes(k, mods(m), appCursor: app))
  }
  func chord(_ s: String, _ m: Mods = []) { typing.forget(); send(Input.bytes(s, mods(m))) }
  func type(_ s: String) { if takesMods { chord(s) } else { typing.insertText(s) } }
  /// Die großen Tasten sind immer die Antwort, auch wenn vorher jemand Text getippt hat
  func answer(_ s: String) { typing.forget(); send(s, answers: true) }
  func insert(_ s: String) { model.insert(s) }
  func perform(_ a: Board.Act) {
    switch a {
    case .key(let k, let m): press(k, m)
    case .chord(let s, let m): chord(s, m)
    case .page(let d): canvas.page(d)
    case .edge(let d): canvas.edge(d)
    case .text: break
    }
  }
  private func takeSize() { model.output?.takeSize() }

  // MARK: Kopieren, Einsetzen, Ziehen

  override var canBecomeFirstResponder: Bool { !model.canWork }
  override func canPerformAction(_ a: Selector, withSender s: Any?) -> Bool {
    switch a {
    case #selector(copy(_:)): canvas.selection != nil
    case #selector(paste(_:)): model.canWork && (UIPasteboard.general.hasStrings || UIPasteboard.general.hasImages || UIPasteboard.general.numberOfItems > 0)
    case #selector(selectAll(_:)), #selector(find(_:)), #selector(findNext(_:)), #selector(findPrevious(_:)), #selector(larger), #selector(smaller), #selector(normal), #selector(escape): true
    default: false
    }
  }
  override func copy(_: Any?) { canvas.hand.copyOut() }
  override func paste(_: Any?) { paste(itemProviders: UIPasteboard.general.itemProviders) }
  override func selectAll(_: Any?) { canvas.hand.selectAll() }
  override func find(_: Any?) { openFind() }
  override func findNext(_: Any?) { find.next(1) }
  override func findPrevious(_: Any?) { find.next(-1) }
  @objc private func larger() { canvas.setPoints(CGFloat(model.fontSize) + 1) }
  @objc private func smaller() { canvas.setPoints(CGFloat(model.fontSize) - 1) }
  @objc private func normal() { canvas.setPoints(13) }
  @objc private func escape() { if !find.isHidden { closeFind() } else { press(.escape) } }
  override var keyCommands: [UIKeyCommand]? {
    func key(_ title: String, _ a: Selector, _ k: String, _ m: UIKeyModifierFlags = .command) -> UIKeyCommand {
      let c = UIKeyCommand(title: title, action: a, input: k, modifierFlags: m); c.wantsPriorityOverSystemBehavior = true
      return c
    }
    return [
      key(words["find"], #selector(find(_:)), "f"), key(words["findEarlier"], #selector(findPrevious(_:)), "g"), key(words["findLater"], #selector(findNext(_:)), "g", [.command, .shift]),
      key(words["larger"], #selector(larger), "+"), key(words["smaller"], #selector(smaller), "-"), key(words["escape"], #selector(escape), "."),
    ]
  }

  override func canPaste(_ items: [NSItemProvider]) -> Bool { model.canWork }
  override func paste(itemProviders items: [NSItemProvider]) {
    if !model.canWork || items.isEmpty { return }
    // Ein kopierter Text bringt oft noch ein Bild von sich mit; der Text zählt
    let texts = items.filter { $0.canLoadObject(ofClass: NSString.self) && !$0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
    if texts.isEmpty { model.output?.attach(items); return }
    Task { [weak self] in
      var all: [String] = []
      for t in texts { if let s = await Pane.string(t) { all.append(s) } }
      self?.insert(all.joined(separator: "\n"))
    }
  }
  private static func string(_ p: NSItemProvider) async -> String? {
    await withCheckedContinuation { c in _ = p.loadObject(ofClass: NSString.self) { s, _ in c.resume(returning: s as? String) } }
  }
  // Nur Text und Dateien. Was sonst gezogen wird, gehört der App um das Terminal herum.
  func dropInteraction(_: UIDropInteraction, canHandle s: any UIDropSession) -> Bool { model.canWork && s.hasItemsConforming(toTypeIdentifiers: [UTType.data.identifier, UTType.fileURL.identifier]) }
  func dropInteraction(_: UIDropInteraction, sessionDidUpdate _: any UIDropSession) -> UIDropProposal { UIDropProposal(operation: .copy) }
  func dropInteraction(_: UIDropInteraction, performDrop s: any UIDropSession) { paste(itemProviders: s.items.map(\.itemProvider)) }
}
#endif
