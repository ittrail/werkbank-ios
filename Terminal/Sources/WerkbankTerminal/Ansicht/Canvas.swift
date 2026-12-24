#if canImport(UIKit)
import TerminalKern
import UIKit

/// Stand des Terminals, unter der Sperre abgelesen
struct Head: Equatable {
  var cols = 80, rows = 24, count = 24, base = 0, trimmed = 0, epoch = 0, x = 0, y = 0
  var alt = false, mouse = MouseMode.none, modes = Modes(), hidden = false, shape = CursorShape.block, blinks = false
  /// Leere Zeilen unter der Schreibmarke
  var blank = 0
  init() {}
  init(_ t: Emulator) {
    cols = t.cols; rows = t.rows; count = t.lineCount; base = t.base; trimmed = t.trimmed; epoch = t.epoch; (x, y) = t.cursor
    alt = t.isAlt; mouse = t.mouse; modes = t.modes; hidden = t.cursorHidden; shape = t.cursorShape; blinks = t.cursorBlinks
    while blank < rows - 1 - y, let l = t.line(base + rows - 1 - blank), l.trimmedLength == 0 { blank += 1 }
  }
  /// Bleibende Nummer der Zeile mit der Schreibmarke
  var row: Int { trimmed + base + y }
}

/// Zeichenfläche und Verlauf. Jede sichtbare Zeile ist eine Ebene; gezeichnet wird eine nur, wenn sich ihr Inhalt geändert hat.
/// Das Rollen übernimmt UIScrollView, darum fühlt es sich an wie überall.
final class Canvas: UIScrollView, UIScrollViewDelegate {
  struct Geo {
    var faces: Faces, left: CGFloat = 0, top: CGFloat = 0, home: CGFloat = 0, content = CGSize.zero, offset = CGPoint.zero
    /// Rollen geht ans Programm, nicht durch den Verlauf
    var wheel = false
    var rows = 0..<0
  }
  let model: TerminalModel
  weak var pane: Pane?
  private(set) var head = Head(), geo: Geo, painter: Painter
  private var colors: [Int: RGB] = [:]
  private var live: [Int: RowLayer] = [:], spare: [RowLayer] = []
  /// So lange läuft die Bewegung der Tastatur: Zeilen, die dabei hinausrollen, bleiben bis dahin stehen, sonst wären sie mit einem Schlag weg
  private var gliding = Date.distantPast
  let caret = Caret()
  private var link: CADisplayLink?, dirty = false, placing = false
  private var fitting: Task<Void, Never>?, fitted = false, linking: Task<Void, Never>?
  private(set) var following = true, heading = false
  private var wheelAt: CGFloat = 0, wheelRest: CGFloat = 0
  private static let middle: CGFloat = 500_000
  /// Luft unter der letzten Zeile; über der ersten hält sie die Ansicht frei, sonst schaute dort ein Rest der vorigen herein
  static let pad: CGFloat = 4

  /// Fläche, nach der sich die Größe richtet. Hinweis, Suche und Freigabeleiste liegen darüber und ändern sie nicht: Sonst müsste
  /// das Programm am Rechner jedes Mal alles neu setzen.
  var room = CGSize.zero { didSet { if room != oldValue { fitSoon() } } }
  /// Schriftgröße, während zwei Finger ziehen; bei fremdem Bild auch danach
  private var pinched: CGFloat?, pinchFrom: CGFloat = 0
  var marks: [Int: [Mark]] = [:]
  // Auswahl und Bedienung mit dem Finger, siehe Hand.swift
  var selection: Span? { didSet { if selection != oldValue { decorate(); hand.selectionChanged() } } }
  private(set) lazy var hand = Hand(self)
  let speech = Speech()
  private let composing = UILabel()

  init(model: TerminalModel) {
    self.model = model
    let faces = Faces.of(CGFloat(model.fontSize), UITraitCollection.current.displayScale > 0 ? UITraitCollection.current.displayScale : 3)
    geo = Geo(faces: faces); painter = Painter(faces: faces, theme: .desktop)
    super.init(frame: .zero)
    delegate = self
    contentInsetAdjustmentBehavior = .never; automaticallyAdjustsScrollIndicatorInsets = false
    indicatorStyle = .white; alwaysBounceVertical = true; isDirectionalLockEnabled = true; clipsToBounds = true
    panGestureRecognizer.allowedTouchTypes = [UITouch.TouchType.direct.rawValue, UITouch.TouchType.pencil.rawValue].map { NSNumber(value: $0) }
    layer.addSublayer(caret)
    composing.isHidden = true; composing.layer.zPosition = 2
    addSubview(composing)
    let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinch))
    addGestureRecognizer(pinch)
    hand.install(); speech.canvas = self
    registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self, UITraitDisplayScale.self, UITraitVerticalSizeClass.self]) { (c: Canvas, _: UITraitCollection) in c.settingsChanged() }
    NotificationCenter.default.addObserver(self, selector: #selector(woke), name: UIScene.willEnterForegroundNotification, object: nil)
    settingsChanged()
  }
  required init?(coder: NSCoder) { fatalError("nur aus dem Code") }

  // MARK: Größe

  /// Wächst die Schrift des Systems, wächst diese mit, höchstens auf das Doppelte. Im Querformat eines Handys zählt jede Zeile, dort bleibt sie bei der eingestellten Größe.
  private var growth: CGFloat { min(Look.low(traitCollection) ? 1 : 2, max(0.8, UIFontMetrics(forTextStyle: .body).scaledValue(for: 100, compatibleWith: traitCollection) / 100)) }
  /// Am quer gehaltenen Handy ist sie so klein, dass eine Frage mit drei Antworten ganz zu sehen ist: Bei fünf Zeilen fehlte am PC und hier die erste
  var points: CGFloat {
    let p = min(40, max(6, (CGFloat(model.fontSize) * growth * 2).rounded() / 2))
    guard Look.low(traitCollection), room.height > 40 else { return p }
    return min(p, max(Canvas.least, Sheet.shrink(cols: 1, rows: 6, width: room.width, height: room.height - Canvas.pad, scale: scale, advance: 1200 / 2048, line: 1.15 * 2380 / 2048, most: p)))
  }
  var foreign: Bool { !model.sizedBy.isEmpty }
  var asked: Bool { model.canWork && model.awaitsApproval }
  private var wasAsked = false
  private var side: CGFloat { traitCollection.horizontalSizeClass == .regular ? 12 : 8 }
  private var scale: CGFloat { traitCollection.displayScale > 0 ? traitCollection.displayScale : 3 }
  private var gaps: UIEdgeInsets { UIEdgeInsets(top: 0, left: safeAreaInsets.left + side, bottom: Canvas.pad, right: safeAreaInsets.right + side) }
  /// So groß steht ein fremdes Bild zuerst da: in ganzer Breite, denn nach unten rollt man sowieso; nur Programme über den ganzen Schirm
  /// auch in ganzer Höhe. Kleiner als das Lesbare wird es nicht von selbst, dann schiebt man es zur Seite.
  /// Wartet eine Freigabe, zählt nicht der Überblick, sondern die Frage: Sie steht unten links und so groß wie sonst die eigene Schrift, nur muss sie mit ihren
  /// Antworten ganz zu sehen sein. Eng wird das mit sehr großer Schrift auf einem kleinen iPhone und im Querformat.
  private func shrunk(_ h: Head) -> CGFloat { asked ? asking : min(points, max(6 * growth, shrunk(h, high: h.alt))) }
  private static let question = 9
  /// Darunter liest niemand gern, was er da freigibt
  private static let least: CGFloat = 11.5
  /// Der Befehl gehört dazu, soweit er lesbar hineinpasst. Sonst bleibt wenigstens die Frage selbst ganz im Bild, und zum Befehl rollt man.
  private var asking: CGFloat { (6...Canvas.question).reversed().lazy.map { self.shrunk(cols: 1, rows: $0) }.first { $0 >= Canvas.least } ?? max(8, shrunk(cols: 1, rows: 6)) }
  /// So viel Höhe braucht eine Frage samt ihrem Befehl in der eigenen Schrift
  var need: CGFloat { Faces.of(points, scale).cell.height * CGFloat(Canvas.question) + Canvas.pad }
  /// Mit zwei Fingern geht es bis zum ganzen Bild
  private func whole(_ h: Head) -> CGFloat { min(shrunk(h), shrunk(h, high: true)) }
  private func shrunk(_ h: Head, high: Bool) -> CGFloat { shrunk(cols: h.cols, rows: high ? h.rows : nil) }
  private func shrunk(cols: Int, rows: Int?) -> CGFloat {
    Sheet.shrink(cols: cols, rows: rows, width: bounds.width - gaps.left - gaps.right, height: bounds.height - Canvas.pad, scale: scale, advance: 1200 / 2048, line: 1.15 * 2380 / 2048, most: points)
  }
  /// Im Hintergrund dreht das System die App für seine Vorschaubilder; danach darf sich die Größe nicht richten
  private var awake: Bool { window != nil && window?.windowScene?.activationState != .background }

  func fitSoon() {
    fitting?.cancel()
    if !fitted { fitNow(); return }
    fitting = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(50))
      if !Task.isCancelled { self?.fitNow() }
    }
  }
  private func fitNow() {
    guard awake, pinched == nil || foreign, room.width > 40, room.height > 40 else { return }
    let c = Faces.of(points, scale).cell
    fitted = true
    model.engine.fits(Sheet.fit(width: room.width - gaps.left - gaps.right, height: room.height - Canvas.pad, cellWidth: c.width, cellHeight: c.height))
    refresh()
  }
  func settingsChanged() {
    allowsKeyboardScrolling = !model.canWork // Pos1, Ende und Bild gehören dem Programm, solange man hineinschreiben darf
    model.engine.theme(theme)
    backgroundColor = UIColor(cgColor: painter.background)
    if !foreign { pinched = nil }
    if asked != wasAsked { wasAsked = asked; if asked, foreign, pinched == nil { placing = true; contentOffset.x = 0; placing = false } }
    if fitted { fitNow() }
    refresh()
  }
  private var theme: Theme { traitCollection.userInterfaceStyle == .dark ? .night : .desktop }

  @objc private func pinch(_ g: UIPinchGestureRecognizer) {
    switch g.state {
    case .began: pinchFrom = geo.faces.size; pinched = pinchFrom; hand.cancel()
    case .changed:
      let least = foreign ? whole(head) : 7 * growth, to = min(max(32 * growth, least), max(least, (pinchFrom * g.scale * 2).rounded() / 2))
      guard to != pinched else { return }
      // Was zwischen den Fingern liegt, bleibt dort
      let at = g.location(in: self), k = to / (pinched ?? to)
      pinched = to; refresh()
      if foreign { contentOffset.x = max(0, min(contentSize.width - bounds.width, contentOffset.x + at.x * (k - 1))) }
    case .ended, .cancelled, .failed:
      guard let to = pinched else { return }
      if foreign { if abs(to - shrunk(head)) < 0.3 { pinched = nil }; refresh(); return }
      pinched = nil
      setPoints(to / growth)
    default: break
    }
  }
  /// Neue Schriftgröße vom Benutzer: gilt gleich und wird von der App gemerkt
  func setPoints(_ p: CGFloat) {
    let v = Double(min(32, max(7, (p * 2).rounded() / 2)))
    if v != model.fontSize { model.fontSize = v; model.output?.fontSizeChanged(v) } else { settingsChanged() }
  }

  // MARK: Anlässe

  override func didMoveToWindow() {
    super.didMoveToWindow()
    link?.invalidate(); link = nil
    if window == nil { caret.hide(); fitting?.cancel(); return }
    let l = CADisplayLink(target: Tick(self), selector: #selector(Tick.fire))
    l.isPaused = true; l.add(to: .main, forMode: .common); link = l
    changed(); fitSoon()
  }
  private final class Tick: NSObject {
    weak var canvas: Canvas?
    init(_ c: Canvas) { canvas = c }
    @MainActor @objc func fire() { canvas?.tick() }
  }
  /// Bei der Meldung selbst gilt die App noch als im Hintergrund
  @objc private func woke() { DispatchQueue.main.async { [weak self] in self?.model.returned(); self?.changed(); self?.fitSoon() } }
  /// Es gibt etwas zu zeichnen. Der Takt läuft nur, solange etwas ansteht.
  func changed() { dirty = true; if awake { link?.isPaused = false } }
  private func tick() {
    // Was in einem Takt gezeichnet wird, steht erst nach dem nächsten am Schirm
    if frames > 0, drawn, !unseen || geo.wheel || following { frames -= 1; if frames == 0 { unseen = false; model.onScreen() } }
    if !awake || !dirty && frames == 0 { link?.isPaused = true; return }
    if dirty, model.engine.settled { dirty = false; refresh(); speech.outputChanged() }
  }
  /// Takte, bis eine neue Frage am Schirm steht; `drawn`: gezeichnet ist sie schon
  private var frames = 0, drawn = false
  /// Die Frage hat noch niemand gesehen, weil gerade jemand weiter oben liest
  private var unseen = false
  func appeared() { frames = 2; drawn = false; changed() }
  private var laidOut = CGSize.zero
  override func layoutSubviews() {
    super.layoutSubviews()
    if bounds.size != laidOut { laidOut = bounds.size; refresh() }
  }

  // MARK: Zeichnen

  func refresh() {
    guard window != nil, bounds.width > 1, bounds.height > 1 else { return }
    let old = head, was = geo, theme = theme
    var fresh: [Int: (stamp: UInt64, shot: Shot)] = [:], caretShot = Shot(), caretStamp: UInt64 = 0, question: Question?
    let whole = model.engine.show { t in
      head = Head(t)
      place(was, old)
      if painter.faces !== geo.faces || painter.theme != theme || t.colors != colors {
        colors = t.colors; painter = Painter(faces: geo.faces, theme: theme, colors: colors)
      }
      for row in geo.rows {
        guard let l = t.line(row - head.trimmed) else { continue }
        if let r = live[row], r.stamp == l.stamp, r.painter === painter, r.shot.cols == head.cols { continue }
        let c = l.copy()
        fresh[row] = (l.stamp, Shot(cells: c.cells, combined: c.combined, ext: c.ext, cols: head.cols, links: live[row]?.shot.links ?? []))
      }
      // Adressen zu suchen kostet mehr als zu zeichnen: beim Rollen gleich, bei viel Ausgabe erst, wenn sie steht
      if fresh.count <= 4 { for row in fresh.keys { fresh[row]!.shot.links = t.links(row).compactMap { $0.span.columns(row, head.cols) } } }
      if let l = t.line(head.row - head.trimmed) {
        let c = l.copy()
        caretShot = Shot(cells: c.cells, combined: c.combined, ext: c.ext, cols: head.cols); caretStamp = l.stamp
      }
      if asked { question = t.question }
    }
    // Halb Nachgereichtes zeigt sich nicht, auch nicht beim Drehen. Mit seinem Ende wird gezeichnet.
    if !whole { return }
    if fresh.count > 4 { linkSoon() }
    if head.cols != old.cols || head.alt != old.alt || head.epoch != old.epoch || head.trimmed < old.trimmed { selection = nil; pane?.textMoved() }
    if let s = selection, s.end.row < head.trimmed { selection = nil }

    placing = true
    if contentSize != geo.content { contentSize = geo.content }
    if contentOffset != geo.offset { contentOffset = geo.offset }
    placing = false
    let ground = UIColor(cgColor: painter.background)
    if backgroundColor != ground { backgroundColor = ground; pane?.ground = ground }
    showsVerticalScrollIndicator = !geo.wheel

    let length = UIView.inheritedAnimationDuration
    if length > 0 {
      gliding = .now + length
      DispatchQueue.main.asyncAfter(deadline: .now() + length + 0.02) { [weak self] in self?.refresh() }
    }
    for (row, l) in live where !geo.rows.contains(row) && (Date.now >= gliding || row < head.trimmed || row >= head.trimmed + head.count) {
      live[row] = nil; l.isHidden = true; l.row = -1
      if spare.count < 12 { spare.append(l) } else { l.removeFromSuperlayer() }
    }
    let cell = geo.faces.cell
    for row in geo.rows {
      let l = live[row] ?? spare.popLast() ?? { let l = RowLayer(); layer.insertSublayer(l, at: 0); return l }()
      if l.row != row { l.row = row; l.isHidden = false; live[row] = l }
      if let f = fresh[row] {
        l.stamp = f.stamp; l.shot = f.shot; l.painter = painter; l.contentsScale = geo.faces.scale
        l.setNeedsDisplay()
      }
      let f = CGRect(x: geo.left - RowLayer.over, y: y(row), width: CGFloat(head.cols) * cell.width + 2 * RowLayer.over, height: cell.height)
      if l.frame != f { l.frame = f }
    }
    decorate()
    showCaret(caretShot, caretStamp)
    hand.moved(); speech.moved(); pane?.canvasMoved()
    if let question, model.drew(question) { unseen = true; toQuestion() }
    drawn = true
  }
  /// Wer weiter oben liest, bekommt eine neue Frage gezeigt: Ihre Antworten stehen schon darunter
  private func toQuestion() { if unseen, !heading { toEnd(animated: true) } }
  /// Rechnet nur; UIScrollView zu verstellen riefe sich hier selbst wieder auf
  private func place(_ was: Geo, _ old: Head) {
    var g = Geo(faces: Faces.of(foreign ? max(pinched ?? shrunk(head), whole(head)) : pinched ?? points, scale))
    let cell = g.faces.cell, height = bounds.height - Canvas.pad, moving = isDragging || isDecelerating
    g.left = gaps.left
    g.home = Sheet.home(base: head.base, rows: head.rows, blank: head.blank, cellHeight: cell.height, height: height)
    g.wheel = model.canWork && !foreign && model.exitCode == nil && (head.alt || head.mouse != .none && head.mouse != .x10)
    var off = contentOffset
    if g.wheel {
      if !was.wheel || !moving && abs(off.y - Canvas.middle) > Canvas.middle / 2 { off.y = Canvas.middle; wheelAt = off.y; wheelRest = 0 }
      g.content.height = 2 * Canvas.middle
      g.top = off.y - g.home
    } else {
      g.content.height = g.home + bounds.height
      if was.wheel || head.epoch != old.epoch || head.trimmed < old.trimmed { following = true }
      off.y = (off.y - CGFloat(head.trimmed - old.trimmed) * cell.height) * (was.wheel ? 1 : cell.height / was.faces.cell.height)
      if following, !moving { off.y = g.home } else if !moving { off.y = min(max(0, off.y), g.home) }
    }
    g.content.width = max(bounds.width, gaps.left + gaps.right + CGFloat(head.cols) * cell.width)
    if g.content.width <= bounds.width + 1 || !foreign && pinched == nil { g.content.width = bounds.width; off.x = 0 }
    off.x = max(0, min(off.x, g.content.width - bounds.width))
    g.offset = off
    let a = Int(((off.y - g.top) / cell.height).rounded(.down)), b = Int(((off.y + bounds.height - g.top) / cell.height).rounded(.down))
    let first = min(max(0, a), head.count), last = max(first, min(head.count, b + 1))
    g.rows = (head.trimmed + first)..<(head.trimmed + last)
    geo = g
  }
  func y(_ row: Int) -> CGFloat { geo.top + CGFloat(row - head.trimmed) * geo.faces.cell.height }
  func rect(_ s: Spot, width: Int = 1) -> CGRect {
    let c = geo.faces.cell
    return CGRect(x: geo.left + CGFloat(s.col) * c.width, y: y(s.row), width: CGFloat(width) * c.width, height: c.height)
  }
  /// Zelle unter einem Punkt des Inhalts; `between`: nächste Fuge statt Zelle, für die Griffe
  func spot(_ p: CGPoint, between: Bool = false) -> Spot {
    let c = geo.faces.cell, x = (p.x - geo.left) / c.width, row = head.trimmed + Int(((p.y - geo.top) / c.height).rounded(.down))
    return Spot(row: min(max(row, head.trimmed), head.trimmed + head.count - 1), col: min(max(0, Int(between ? x.rounded() : x.rounded(.down))), between ? head.cols : head.cols - 1))
  }

  /// Auswahl und Fundstellen; zeichnet nur Zeilen neu, an denen sich dadurch etwas ändert
  func decorate() {
    for (row, l) in live {
      let s = selection?.columns(row, head.cols), m = marks[row] ?? []
      if l.shot.selected != s || l.shot.marks != m { l.shot.selected = s; l.shot.marks = m; l.setNeedsDisplay() }
    }
  }
  private func linkSoon() {
    if linking != nil { return }
    linking = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(180))
      guard let self else { return }
      linking = nil
      if dirty { linkSoon(); return }
      let found = model.engine.read { t in live.keys.map { row in (row, t.trimmed == head.trimmed && t.cols == head.cols ? t.links(row).compactMap { $0.span.columns(row, head.cols) } : []) } }
      for (row, links) in found { if let l = live[row], l.shot.links != links { l.shot.links = links; l.setNeedsDisplay() } }
    }
  }
  private func showCaret(_ s: Shot, _ stamp: UInt64) {
    let col = min(head.x, head.cols - 1), row = head.row
    composing.frame.origin = rect(Spot(row: row, col: col)).origin
    guard !head.hidden, model.exitCode == nil, composing.isHidden, geo.rows.contains(row) else { caret.hide(); return }
    let look = Caret.Look(shape: head.shape, focused: pane?.isTyping == true && !foreign, column: col, width: s[col].width == 2 ? 2 : 1, stamp: stamp)
    caret.show(look, s, painter, at: rect(Spot(row: row, col: col)).origin, blinks: head.blinks && !UIAccessibility.isReduceMotionEnabled)
  }
  var caretRect: CGRect { rect(Spot(row: head.row, col: min(head.x, head.cols - 1))) }
  /// Was eine Eingabemethode erst vorschlägt, steht an der Schreibmarke, gehört dem Programm aber noch nicht
  func compose(_ text: String?) {
    composing.isHidden = text?.isEmpty ?? true
    composing.attributedText = NSAttributedString(string: text ?? "", attributes: [
      .font: Faces.font(geo.faces.size), .foregroundColor: UIColor(cgColor: painter.ink(painter.theme.foreground)), .backgroundColor: UIColor(cgColor: painter.ink(painter.theme.selection)), .underlineStyle: NSUnderlineStyle.single.rawValue])
    composing.sizeToFit(); refresh()
  }

  // MARK: Rollen

  func scrollViewDidScroll(_: UIScrollView) {
    // Ändert sich die Fläche, rückt UIKit den Versatz selbst zurecht; das war niemand, der woanders lesen will
    if placing || bounds.size != laidOut { return }
    if geo.wheel { wheel() } else { following = contentOffset.y >= geo.home - 2 }
    refresh()
  }
  func scrollViewWillBeginDragging(_: UIScrollView) { heading = false; hand.hideMenu() }
  func scrollViewDidEndDragging(_: UIScrollView, willDecelerate d: Bool) { if !d { settle() } }
  func scrollViewDidEndDecelerating(_: UIScrollView) { settle() }
  func scrollViewDidEndScrollingAnimation(_: UIScrollView) { if heading { heading = false; following = true }; settle() }
  func scrollViewShouldScrollToTop(_: UIScrollView) -> Bool { !geo.wheel }
  private func settle() { refresh(); hand.rested(); toQuestion() }

  private func wheel() {
    wheelRest += contentOffset.y - wheelAt; wheelAt = contentOffset.y
    // Programme rollen je Raste des Mausrads mehrere Zeilen, je Pfeil eine
    let step = geo.faces.cell.height * (head.mouse == .none ? 1 : 2), n = Int(wheelRest / step)
    if n == 0 { return }
    wheelRest -= CGFloat(n) * step
    let p = panGestureRecognizer.location(in: self), s = spot(p)
    let bytes = model.engine.read { t -> String in
      let one = t.mouse == .none ? Input.bytes(n < 0 ? .up : .down, appCursor: t.modes.appCursor)
        : t.bytes(MouseEvent(.wheel, n < 0 ? .up : .down, col: s.col, row: s.row - t.trimmed - t.base, x: Int(p.x - geo.left), y: Int(p.y - y(head.trimmed + head.base)))) ?? ""
      return String(repeating: one, count: min(abs(n), 12))
    }
    model.write(bytes)
  }
  func toEnd(animated: Bool) {
    if geo.wheel || following && !isDragging { return }
    if animated, !UIAccessibility.isReduceMotionEnabled { heading = true; setContentOffset(CGPoint(x: contentOffset.x, y: geo.home), animated: true); return }
    setContentOffset(contentOffset, animated: false) // hält den Schwung an
    following = true; refresh()
  }
  /// Seitenweise blättern; sagt, ob sich etwas bewegt hat
  @discardableResult func page(_ d: Int) -> Bool {
    if geo.wheel { return false }
    let to = min(geo.home, max(0, contentOffset.y + CGFloat(d) * (bounds.height - 2 * geo.faces.cell.height)))
    if abs(to - contentOffset.y) < 1 { return false }
    setContentOffset(CGPoint(x: contentOffset.x, y: to), animated: false); settle()
    return true
  }
  func edge(_ d: Int) { if !geo.wheel { setContentOffset(CGPoint(x: contentOffset.x, y: d < 0 ? 0 : geo.home), animated: false); settle() } }
  /// Holt eine Stelle ins Bild, wenn sie nicht schon gut zu sehen ist
  func reveal(_ s: Span) {
    let a = rect(s.start), b = rect(Spot(row: s.end.row, col: max(0, s.end.col - 1))), cell = geo.faces.cell
    if geo.wheel { return }
    var o = contentOffset
    if a.minY < o.y + cell.height || b.maxY > o.y + bounds.height - cell.height { o.y = min(geo.home, max(0, a.minY - bounds.height * 0.4)) }
    if a.minX < o.x || b.maxX > o.x + bounds.width { o.x = max(0, min(contentSize.width - bounds.width, a.minX - bounds.width * 0.3)) }
    setContentOffset(o, animated: false); refresh()
  }

  // MARK: Bedienungshilfen

  override var isAccessibilityElement: Bool { get { false } set {} }
  override var accessibilityElements: [Any]? { get { speech.elements() } set {} }
  override func accessibilityScroll(_ d: UIAccessibilityScrollDirection) -> Bool { speech.scroll(d) }
}
#endif
