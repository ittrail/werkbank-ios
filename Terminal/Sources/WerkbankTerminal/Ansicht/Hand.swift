#if canImport(UIKit)
import TerminalKern
import UIKit

/// Finger, Maus und Trackpad auf der Zeichenfläche: tippen, auswählen, Links öffnen, Mausmeldungen ans Programm
@MainActor final class Hand: NSObject, UIGestureRecognizerDelegate, @preconcurrency UIEditMenuInteractionDelegate, UIPointerInteractionDelegate {
  private unowned let canvas: Canvas
  private var words: Words { canvas.pane?.words ?? Words(nil) }
  private let start = Handle(leading: true), end = Handle(leading: false)
  private var menu: UIEditMenuInteraction!
  private var loupe: UITextLoupeSession?
  /// Wort oder Zeile, an der die Auswahl begann; beim Ziehen bleibt es immer dabei
  private var anchor: Span?
  private var opening: Task<Void, Never>?
  /// Der wievielte Tipp in Folge gerade aufliegt
  private var taps = 1
  private var edge: Timer?, finger = CGPoint.zero, onEdge: ((CGPoint) -> Void)?
  /// Maustaste liegt gerade auf dem Programm
  private var pressed: MouseEvent.Button?, lastCell: Spot?, expired = false

  init(_ c: Canvas) { canvas = c }

  func install() {
    menu = UIEditMenuInteraction(delegate: self)
    canvas.addInteraction(menu); canvas.addInteraction(UIPointerInteraction(delegate: self))
    for h in [start, end] {
      h.isHidden = true; h.layer.zPosition = 3
      let g = UIPanGestureRecognizer(target: self, action: #selector(handle)); g.delegate = self
      h.addGestureRecognizer(g); canvas.addSubview(h)
    }
    let fingers = [UITouch.TouchType.direct, .pencil].map { NSNumber(value: $0.rawValue) }, pointer = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
    let triple = tap(3, #selector(line)), double = tap(2, #selector(word)), one = tap(1, #selector(single))
    double.require(toFail: triple)
    // Der erste Tipp wartet nicht auf einen zweiten: Ein Klick fürs Programm soll sofort ankommen
    for g in [triple, double, one] { g.allowedTouchTypes = fingers }
    let long = UILongPressGestureRecognizer(target: self, action: #selector(hold)); long.allowedTouchTypes = fingers; long.minimumPressDuration = 0.4
    canvas.addGestureRecognizer(long)
    let mouse = UILongPressGestureRecognizer(target: self, action: #selector(mouse)); mouse.allowedTouchTypes = pointer; mouse.minimumPressDuration = 0; mouse.delegate = self
    canvas.addGestureRecognizer(mouse)
    canvas.addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hover)))
  }
  private func tap(_ n: Int, _ a: Selector) -> UITapGestureRecognizer {
    let g = UITapGestureRecognizer(target: self, action: a)
    g.numberOfTapsRequired = n; g.delegate = self; canvas.addGestureRecognizer(g)
    return g
  }
  func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive t: UITouch) -> Bool {
    // Der Doppeltipp gilt erst, wenn kein dritter folgt; bis dahin darf der erste nichts mehr auslösen
    if g is UITapGestureRecognizer { taps = t.tapCount; if taps > 1 { opening?.cancel() } }
    return !(t.view is Handle) || g.view is Handle
  }
  func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { g is UITapGestureRecognizer && o is UITapGestureRecognizer }

  // MARK: Tippen

  /// Kommt auch beim zweiten und dritten Tipp: Ein Programm mit Maus soll jeden Klick bekommen, alles andere gilt nur beim ersten
  @objc private func single(_ g: UITapGestureRecognizer) {
    let p = g.location(in: canvas), s = canvas.spot(p)
    if taps > 1 { if send(.left, .down, s, p) { _ = send(.left, .up, s, p) }; return }
    if canvas.selection != nil { canvas.selection = nil; return }
    if let link = link(at: p) { unlessDouble { $0.model.output?.open(link: link) }; return }
    if send(.left, .down, s, p) { _ = send(.left, .up, s, p) }
    // Ginge die Tastatur gleich auf, träfe der zweite Tipp eines Doppeltipps unten auf eine ihrer Tasten statt auf das Wort
    unlessDouble { $0.pane?.focus() }
  }
  /// Wartet, ob aus dem Tipp noch ein Doppeltipp wird, der auswählen will
  private func unlessDouble(_ act: @escaping @MainActor (Canvas) -> Void) {
    opening?.cancel()
    opening = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(280))
      if !Task.isCancelled, let self { act(canvas) }
    }
  }
  @objc private func word(_ g: UITapGestureRecognizer) {
    opening?.cancel()
    select(canvas.model.engine.read { $0.word(canvas.spot(g.location(in: canvas))) }); showMenu()
  }
  @objc private func line(_ g: UITapGestureRecognizer) {
    opening?.cancel()
    select(canvas.model.engine.read { $0.wholeLine(canvas.spot(g.location(in: canvas)).row) }); showMenu()
  }
  /// Ein Finger ist gröber als eine Zelle: Knapp daneben zählt auch
  func link(at p: CGPoint) -> String? {
    let c = canvas.geo.faces.cell
    return canvas.model.engine.read { t in
      for (dx, dy) in [(0.0, 0.0), (-0.8, 0), (0.8, 0), (0, -0.45), (0, 0.45)] {
        let q = CGPoint(x: p.x + dx * c.width, y: p.y + dy * c.height)
        if q.x >= canvas.geo.left, let l = t.link(canvas.spot(q)) { return l.uri }
      }
      return nil
    }
  }

  // MARK: Auswählen

  @objc private func hold(_ g: UILongPressGestureRecognizer) {
    let p = g.location(in: canvas)
    switch g.state {
    case .began:
      hideMenu(); opening?.cancel()
      let s = canvas.spot(p)
      anchor = canvas.model.engine.read { $0.word(s) } ?? Span(s, Spot(row: s.row, col: s.col + 1))
      select(anchor); magnify(p); onEdge = { [weak self] in self?.extend($0) }
    case .changed: extend(p); magnify(p); roll(p)
    default: stopRolling(); loupe?.invalidate(); loupe = nil; if canvas.selection != nil { showMenu() }
    }
  }
  private func extend(_ p: CGPoint) {
    guard let anchor else { return }
    let s = canvas.spot(p, between: true)
    select(Span(min(anchor.start, s), max(anchor.end, s)))
  }
  @objc private func handle(_ g: UIPanGestureRecognizer) {
    guard let h = g.view as? Handle, let sel = canvas.selection else { return }
    var p = g.location(in: canvas); p.y += h.leading ? canvas.geo.faces.cell.height : -canvas.geo.faces.cell.height * 0.6 // der Finger liegt neben dem Text
    switch g.state {
    case .began:
      hideMenu(); let other = h.leading ? sel.end : sel.start
      onEdge = { [weak self] q in
        guard let self else { return }
        var s = canvas.spot(q, between: true)
        // Nie leer: Ein Zeichen bleibt stehen, sonst wären die Griffe weg
        if s == other { s.col += h.leading ? -1 : 1; if s.col < 0 || s.col > canvas.head.cols { return } }
        select(Span(s, other))
      }
      magnify(p)
    case .changed: onEdge?(p); magnify(p); roll(p)
    default: stopRolling(); loupe?.invalidate(); loupe = nil; showMenu()
    }
  }
  private func magnify(_ p: CGPoint) {
    let r = canvas.rect(canvas.spot(p, between: true)), caret = CGRect(x: r.minX, y: r.minY, width: 2, height: r.height)
    if let loupe { loupe.move(to: p, withCaretRect: caret, trackingCaret: true) } else { loupe = UITextLoupeSession.begin(at: p, fromSelectionWidgetView: nil, in: canvas) }
  }
  /// Am oberen und unteren Rand rollt der Verlauf weiter, solange der Finger dort liegt
  private func roll(_ p: CGPoint) {
    finger = CGPoint(x: p.x, y: p.y - canvas.contentOffset.y)
    let near = finger.y < 28 || finger.y > canvas.bounds.height - 28
    if !near { edge?.invalidate(); edge = nil; return }
    if edge != nil || canvas.geo.wheel { return }
    let t = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        let c = self.canvas, d = self.finger.y < 28 ? self.finger.y - 28 : self.finger.y - (c.bounds.height - 28)
        let y = min(c.geo.home, max(0, c.contentOffset.y + max(-24, min(24, d * 0.5))))
        if y != c.contentOffset.y { c.setContentOffset(CGPoint(x: c.contentOffset.x, y: y), animated: false) }
        self.onEdge?(CGPoint(x: self.finger.x, y: self.finger.y + c.contentOffset.y))
      }
    }
    RunLoop.main.add(t, forMode: .common); edge = t
  }
  private func stopRolling() { edge?.invalidate(); edge = nil; onEdge = nil; anchor = nil }
  func cancel() { stopRolling(); hideMenu(); loupe?.invalidate(); loupe = nil; opening?.cancel() }

  private func select(_ s: Span?) { canvas.selection = s.flatMap { $0.isEmpty ? nil : $0 } }
  func selectionChanged() { moved(); if canvas.selection == nil { hideMenu() } }
  /// Die Griffe folgen dem Text
  func moved() {
    guard let s = canvas.selection else { start.isHidden = true; end.isHidden = true; return }
    let c = canvas.geo.faces.cell
    start.place(CGPoint(x: canvas.rect(s.start).minX, y: canvas.y(s.start.row)), c.height, visible: canvas.geo.rows.contains(s.start.row))
    end.place(CGPoint(x: canvas.rect(s.end).minX, y: canvas.y(s.end.row)), c.height, visible: canvas.geo.rows.contains(s.end.row))
    start.accessibilityLabel = words["selectionStart"]; end.accessibilityLabel = words["selectionEnd"]
  }
  func rested() { if canvas.selection != nil, loupe == nil { showMenu() } }

  var text: String? { canvas.selection.map { s in canvas.model.engine.read { $0.text(s) } } }
  func copyOut() {
    guard let t = text, !t.isEmpty else { return }
    UIPasteboard.general.string = t
    canvas.selection = nil
    UIAccessibility.post(notification: .announcement, argument: words["copied"])
  }
  func selectAll() { select(canvas.model.engine.read { $0.everything }); showMenu() }

  // MARK: Menü

  func hideMenu() { menu?.dismissMenu() }
  func showMenu(at p: CGPoint? = nil) {
    if canvas.selection == nil && p == nil { return }
    menu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: p ?? CGPoint(x: canvas.contentOffset.x + canvas.bounds.midX, y: target.minY)))
  }
  /// Sichtbarer Teil der Auswahl
  private var target: CGRect {
    guard let s = canvas.selection else { return .zero }
    let a = canvas.y(s.start.row), b = canvas.y(s.end.row) + canvas.geo.faces.cell.height, one = s.start.row == s.end.row
    let x = one ? canvas.rect(s.start).minX : canvas.contentOffset.x + 8, r = one ? canvas.rect(s.end).minX : canvas.contentOffset.x + canvas.bounds.width - 8
    return CGRect(x: x, y: a, width: max(1, r - x), height: b - a).intersection(canvas.bounds)
  }
  func editMenuInteraction(_: UIEditMenuInteraction, targetRectFor c: UIEditMenuConfiguration) -> CGRect {
    let t = target
    return t.isNull || t.isEmpty ? CGRect(origin: c.sourcePoint, size: .init(width: 1, height: 1)) : t.insetBy(dx: 0, dy: -8)
  }
  func editMenuInteraction(_: UIEditMenuInteraction, menuFor _: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]) -> UIMenu? {
    var items: [UIMenuElement] = []
    if canvas.selection != nil { items.append(UIAction(title: words["copy"]) { [weak self] _ in self?.copyOut() }) }
    // Nur das Einsetzen des Systems liest die Zwischenablage ohne Rückfrage
    if canvas.model.canWork {
      func pastes(_ e: UIMenuElement) -> UIMenuElement? {
        if let c = e as? UICommand { return c.action == #selector(UIResponderStandardEditActions.paste(_:)) ? c : nil }
        return (e as? UIMenu)?.children.lazy.compactMap(pastes).first
      }
      if let p = suggestedActions.lazy.compactMap(pastes).first { items.append(p) }
    }
    items.append(UIAction(title: words["selectAll"]) { [weak self] _ in self?.selectAll() })
    return UIMenu(children: items)
  }

  // MARK: Maus und Trackpad

  /// Meldet dem Programm die Maus, wenn es das will und dieses Gerät dran ist
  private func send(_ b: MouseEvent.Button, _ a: MouseEvent.Action, _ s: Spot, _ p: CGPoint, _ m: Mods = []) -> Bool {
    if !canvas.geo.wheel || canvas.head.mouse == .none { return false }
    let h = canvas.head, e = MouseEvent(b, a, col: s.col, row: s.row - h.trimmed - h.base, x: Int(p.x - canvas.geo.left), y: Int(p.y - canvas.y(h.trimmed + h.base)), mods: m)
    guard let bytes = canvas.model.engine.read({ $0.bytes(e) }) else { return false }
    let model = canvas.model
    if b != .wheel, b != .none {
      // Beginnt ein Klick, während keine Antwort zählt, zählt er auch dann nicht, wenn die Taste später loslässt
      if a == .down { expired = model.awaitsApproval && !model.answerable }
      if expired { return true }
    }
    if a == .up, b != .wheel { model.write(bytes, answers: true) } else if model.takes { model.report(bytes) }
    return true
  }
  private func mods(_ f: UIKeyModifierFlags) -> Mods { Mods(rawValue: (f.contains(.control) ? Mods.ctrl.rawValue : 0) | (f.contains(.alternate) ? Mods.alt.rawValue : 0)) }
  @objc private func mouse(_ g: UILongPressGestureRecognizer) {
    let p = g.location(in: canvas), s = canvas.spot(p), m = mods(g.modifierFlags)
    switch g.state {
    case .began:
      hideMenu(); canvas.pane?.focus()
      let secondary = g.buttonMask.contains(.secondary)
      // Umschalt wählt aus, auch wenn das Programm die Maus will: überall im Terminal so
      if !g.modifierFlags.contains(.shift), send(secondary ? .right : .left, .down, s, p, m) { pressed = secondary ? .right : .left; lastCell = s; return }
      if secondary { showMenu(at: p); return }
      canvas.selection = nil
      let b = canvas.spot(p, between: true); anchor = Span(b, b); lastCell = s
      onEdge = { [weak self] in self?.extend($0) }
    case .changed:
      if let pressed { if s != lastCell { _ = send(pressed, .move, s, p, m); lastCell = s }; return }
      if anchor != nil { extend(p); roll(p) }
    default:
      if let b = pressed { _ = send(b, .up, s, p, m); pressed = nil; return }
      let clicked = canvas.selection == nil && anchor != nil && g.state == .ended
      stopRolling()
      if clicked, let l = link(at: p) { canvas.model.output?.open(link: l) }
    }
  }
  @objc private func hover(_ g: UIHoverGestureRecognizer) {
    guard canvas.head.mouse == .any, g.state == .changed, pressed == nil else { return }
    let p = g.location(in: canvas), s = canvas.spot(p)
    if s != lastCell { lastCell = s; _ = send(.none, .move, s, p, mods(g.modifierFlags)) }
  }
  func pointerInteraction(_: UIPointerInteraction, styleFor _: UIPointerRegion) -> UIPointerStyle? {
    canvas.geo.wheel && canvas.head.mouse != .none ? nil : UIPointerStyle(shape: .verticalBeam(length: canvas.geo.faces.cell.height))
  }
}

/// Griff am Rand der Auswahl: schmal zu sehen, 44 Punkt breit anzufassen
final class Handle: UIView {
  let leading: Bool
  private let mark = CAShapeLayer()
  init(leading: Bool) {
    self.leading = leading
    super.init(frame: .zero)
    mark.fillColor = UIColor(red: 0x8C / 255, green: 0xCB / 255, blue: 0xA6 / 255, alpha: 1).cgColor
    layer.addSublayer(mark); isAccessibilityElement = true; accessibilityTraits = .adjustable
  }
  required init?(coder: NSCoder) { fatalError("nur aus dem Code") }
  func place(_ p: CGPoint, _ line: CGFloat, visible: Bool) {
    isHidden = !visible
    let f = CGRect(x: p.x - 22, y: leading ? p.y - 27 : p.y, width: 44, height: line + 27)
    if f == frame { return }
    frame = f
    let stem = CGRect(x: 21, y: leading ? 17 : 0, width: 2, height: line + 10), knob = CGRect(x: 16, y: leading ? 7 : line + 8, width: 12, height: 12)
    let path = CGMutablePath(); path.addRect(stem); path.addEllipse(in: knob)
    CATransaction.begin(); CATransaction.setDisableActions(true); mark.path = path; CATransaction.commit()
  }
  /// Für VoiceOver: Wischen hoch und runter schiebt den Rand um ein Zeichen
  override func accessibilityIncrement() { shift(1) }
  override func accessibilityDecrement() { shift(-1) }
  private func shift(_ d: Int) {
    guard let c = superview as? Canvas, let s = c.selection else { return }
    var e = leading ? s.start : s.end
    e.col += d
    if e.col < 0 { e = Spot(row: e.row - 1, col: c.head.cols - 1) } else if e.col > c.head.cols { e = Spot(row: e.row + 1, col: 1) }
    if e.row < c.head.trimmed || e.row >= c.head.trimmed + c.head.count || leading && e >= s.end || !leading && e <= s.start { return }
    c.selection = leading ? Span(e, s.end) : Span(s.start, e)
  }
}
#endif
