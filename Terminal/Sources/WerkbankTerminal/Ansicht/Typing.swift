#if canImport(UIKit)
import TerminalKern
import UIKit

/// Nimmt Text entgegen: Bildschirmtastatur, Wischeingabe, Diktat, Eingabemethoden, Hardware-Tastatur. Unsichtbar; was getippt wird,
/// zeigt das Programm am Rechner. Merkt sich nur das zuletzt Geschriebene, damit das System es im Nachhinein ersetzen kann.
final class Typing: UIView, UITextInput {
  final class Place: UITextPosition {
    let at: Int
    init(_ a: Int) { at = a }
  }
  final class Stretch: UITextRange {
    let a: Int, b: Int
    init(_ x: Int, _ y: Int) { a = min(x, y); b = max(x, y) }
    override var start: UITextPosition { Place(a) }
    override var end: UITextPosition { Place(b) }
    override var isEmpty: Bool { a == b }
  }
  unowned let pane: Pane
  private var typed = Typed()
  /// Vorschlag einer Eingabemethode, noch nicht abgeschickt
  private(set) var marked: String?
  private var markedAt = 0
  private var held: Timer?, heldCode: UIKeyboardHIDUsage?
  private var floating: CGPoint?

  init(_ p: Pane) {
    pane = p
    super.init(frame: .zero)
    // Die Leiste des iPads über der Tastatur böte Fett und Rückgängig an; beides gibt es hier nicht
    inputAssistantItem.leadingBarButtonGroups = []; inputAssistantItem.trailingBarButtonGroups = []
  }
  required init?(coder: NSCoder) { fatalError("nur aus dem Code") }
  override func point(inside _: CGPoint, with _: UIEvent?) -> Bool { false }
  override var isAccessibilityElement: Bool { get { false } set {} }

  // MARK: Fokus

  override var canBecomeFirstResponder: Bool { pane.model.canWork }
  override func becomeFirstResponder() -> Bool { let r = super.becomeFirstResponder(); if r { pane.typingChanged(true) }; return r }
  override func resignFirstResponder() -> Bool { let r = super.resignFirstResponder(); if r { release(); drop(); pane.typingChanged(false) }; return r }

  // MARK: Eigenschaften der Tastatur

  var autocorrectionType = UITextAutocorrectionType.no
  var autocapitalizationType = UITextAutocapitalizationType.none
  var spellCheckingType = UITextSpellCheckingType.no
  var smartQuotesType = UITextSmartQuotesType.no
  var smartDashesType = UITextSmartDashesType.no
  var smartInsertDeleteType = UITextSmartInsertDeleteType.no
  var inlinePredictionType = UITextInlinePredictionType.no
  var writingToolsBehavior = UIWritingToolsBehavior.none
  var keyboardType = UIKeyboardType.default
  var returnKeyType = UIReturnKeyType.default

  // MARK: Schreiben

  /// Immer: Links von hier steht vielleicht Text, den nur das Programm kennt
  var hasText: Bool { true }
  func insertText(_ s: String) {
    drop()
    if s == "\n" { pane.press(.enter); return }
    if s == "\t" { pane.press(.tab); return }
    if pane.takesMods { pane.chord(s); return }
    // Diktierte Absätze sollen im Eingabefeld landen und nicht abgeschickt werden
    if s.contains(where: \.isNewline) { pane.insert(s); return }
    if pane.model.writable { pane.send(typed.append(s)) } // verfällt es, vergisst es das Terminal hier gleich wieder
  }
  func deleteBackward() {
    if marked != nil { drop(); return }
    if pane.takesMods { pane.press(.backspace); return }
    pane.send(typed.deleteBackward())
  }
  func replace(_ range: UITextRange, withText s: String) {
    guard let r = range as? Stretch, pane.model.writable else { return }
    drop(); pane.send(typed.replace(NSRange(location: r.a, length: r.b - r.a), s))
  }
  /// Was jetzt links von der Schreibmarke steht, ist etwas anderes als zuvor
  func forget() {
    if typed.length == 0, marked == nil { return }
    inputDelegate?.selectionWillChange(self); inputDelegate?.textWillChange(self)
    typed.forget(); marked = nil; pane.canvas.compose(nil)
    inputDelegate?.textDidChange(self); inputDelegate?.selectionDidChange(self)
  }
  private func drop() { if marked != nil { marked = nil; pane.canvas.compose(nil) } }

  // MARK: Eingabemethoden

  var markedTextStyle: [NSAttributedString.Key: Any]?
  var markedTextRange: UITextRange? { marked.map { Stretch(typed.length, typed.length + $0.utf16.count) } }
  func setMarkedText(_ s: String?, selectedRange: NSRange) {
    marked = s?.isEmpty == false ? s : nil
    markedAt = min(max(0, selectedRange.location == NSNotFound ? 0 : selectedRange.upperBound), marked?.utf16.count ?? 0)
    pane.canvas.compose(marked)
  }
  func unmarkText() {
    guard let m = marked else { return }
    drop(); insertText(m)
  }

  // MARK: Text, wie das System ihn sieht

  weak var inputDelegate: (any UITextInputDelegate)?
  lazy var tokenizer: any UITextInputTokenizer = UITextInputStringTokenizer(textInput: self)
  private var all: NSString { (typed.text + (marked ?? "")) as NSString }
  var beginningOfDocument: UITextPosition { Place(0) }
  var endOfDocument: UITextPosition { Place(all.length) }
  var selectedTextRange: UITextRange? {
    get { let n = typed.length + (marked == nil ? 0 : markedAt); return Stretch(n, n) }
    set {} // Die Schreibmarke gehört dem Programm am Rechner
  }
  func text(in range: UITextRange) -> String? {
    guard let r = range as? Stretch else { return nil }
    let a = min(max(0, r.a), all.length), b = min(max(a, r.b), all.length)
    return all.substring(with: NSRange(location: a, length: b - a))
  }
  func textRange(from a: UITextPosition, to b: UITextPosition) -> UITextRange? { if let a = a as? Place, let b = b as? Place { Stretch(a.at, b.at) } else { nil } }
  func position(from p: UITextPosition, offset: Int) -> UITextPosition? {
    guard let p = p as? Place, (0...all.length).contains(p.at + offset) else { return nil }
    return Place(p.at + offset)
  }
  func position(from p: UITextPosition, in d: UITextLayoutDirection, offset: Int) -> UITextPosition? { position(from: p, offset: d == .left || d == .up ? -offset : offset) }
  func compare(_ a: UITextPosition, to b: UITextPosition) -> ComparisonResult {
    let x = (a as? Place)?.at ?? 0, y = (b as? Place)?.at ?? 0
    return x < y ? .orderedAscending : x > y ? .orderedDescending : .orderedSame
  }
  func offset(from a: UITextPosition, to b: UITextPosition) -> Int { ((b as? Place)?.at ?? 0) - ((a as? Place)?.at ?? 0) }
  func position(within r: UITextRange, farthestIn d: UITextLayoutDirection) -> UITextPosition? { d == .left || d == .up ? r.start : r.end }
  func characterRange(byExtending p: UITextPosition, in d: UITextLayoutDirection) -> UITextRange? {
    guard let p = p as? Place else { return nil }
    return d == .left || d == .up ? Stretch(0, p.at) : Stretch(p.at, all.length)
  }
  func baseWritingDirection(for _: UITextPosition, in _: UITextStorageDirection) -> NSWritingDirection { .leftToRight }
  func setBaseWritingDirection(_: NSWritingDirection, for _: UITextRange) {}
  private var here: CGRect { convert(pane.canvas.caretRect, from: pane.canvas) }
  func firstRect(for _: UITextRange) -> CGRect { here }
  func caretRect(for _: UITextPosition) -> CGRect { here }
  func selectionRects(for _: UITextRange) -> [UITextSelectionRect] { [] }
  func closestPosition(to _: CGPoint) -> UITextPosition? { endOfDocument }
  func closestPosition(to _: CGPoint, within r: UITextRange) -> UITextPosition? { r.end }
  func characterRange(at _: CGPoint) -> UITextRange? { nil }

  // MARK: Leertaste halten und ziehen

  func beginFloatingCursor(at p: CGPoint) { floating = p }
  func updateFloatingCursor(at p: CGPoint) {
    guard var f = floating else { return }
    let c = pane.canvas.geo.faces.cell, x = Int((p.x - f.x) / c.width), y = Int((p.y - f.y) / c.height)
    f.x += CGFloat(x) * c.width; f.y += CGFloat(y) * c.height; floating = f
    for _ in 0..<min(abs(x), 20) { pane.press(x < 0 ? .left : .right) }
    for _ in 0..<min(abs(y), 5) { pane.press(y < 0 ? .up : .down) }
  }
  func endFloatingCursor() { floating = nil }

  // MARK: Hardware-Tastatur

  override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    var rest = presses
    for p in presses { if let k = p.key, handle(k) { rest.remove(p) } }
    if !rest.isEmpty { super.pressesBegan(rest, with: event) }
  }
  override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) { release(presses); super.pressesEnded(presses, with: event) }
  override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) { release(presses); super.pressesCancelled(presses, with: event) }
  private func release(_ presses: Set<UIPress>? = nil) {
    if let presses, !presses.contains(where: { $0.key?.keyCode == heldCode }) { return }
    held?.invalidate(); held = nil; heldCode = nil
  }
  static func press(_ k: UIKey) -> Board.Press {
    let f = k.modifierFlags
    var m = Mods()
    if f.contains(.shift) { m.insert(.shift) }
    if f.contains(.control) { m.insert(.ctrl) }
    if f.contains(.alternate) { m.insert(.alt) }
    return .init(code: k.keyCode.rawValue, characters: k.characters, plain: k.charactersIgnoringModifiers, mods: m, command: f.contains(.command))
  }
  private func handle(_ k: UIKey) -> Bool {
    // Solange eine Eingabemethode vorschlägt, gehören Pfeile und Enter ihr
    if marked != nil { return false }
    let act = Board.act(Typing.press(k))
    if act == .text { return false }
    pane.perform(act)
    release(); heldCode = k.keyCode
    if act == .key(.escape, []) || act == .key(.enter, []) { return true } // Halten soll nicht zehnmal abschicken
    // Was wir abfangen, wiederholt das System nicht mehr von selbst
    held = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.held = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { _ in MainActor.assumeIsolated { self?.pane.perform(act) } }
      }
    }
    return true
  }
}
#endif
