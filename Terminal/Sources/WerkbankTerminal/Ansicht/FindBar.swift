#if canImport(UIKit)
import TerminalKern
import UIKit

/// Suche im Verlauf dieses Terminals. Beginnt wie am Desktop beim jüngsten Treffer; Enter geht weiter zurück.
final class FindBar: UIView, UITextFieldDelegate {
  unowned let pane: Pane
  private let field = UITextField(), count = UILabel(), row = UIStackView(), second = UIStackView(), both = UIStackView()
  private let earlier = Cap(.icon(.up), id: "find.earlier"), later = Cap(.icon(.down), id: "find.later"), close = Cap(.icon(.close), id: "find.close")
  private var found: [Span] = [], at = 0, searching: Task<Void, Never>?
  private var words = Words(nil)

  init(_ p: Pane) {
    pane = p
    super.init(frame: .zero)
    backgroundColor = Look.lack; accessibilityContainerType = .semanticGroup
    field.delegate = self; field.addTarget(self, action: #selector(typed), for: .editingChanged)
    field.autocorrectionType = .no; field.autocapitalizationType = .none; field.spellCheckingType = .no; field.returnKeyType = .search
    field.clearButtonMode = .never; field.adjustsFontForContentSizeCategory = true; field.accessibilityIdentifier = "find.field"; count.accessibilityIdentifier = "find.count"
    field.textColor = Look.ink; field.tintColor = Look.ink; field.backgroundColor = Look.deep; field.layer.cornerRadius = 4; field.layer.borderWidth = 1
    field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 1)); field.leftViewMode = .always
    field.setContentHuggingPriority(.init(1), for: .horizontal) // freier Platz gehört ihm, sonst nimmt ihn irgendeine Taste
    count.textColor = Look.ink; count.textAlignment = .right; count.setContentCompressionResistancePriority(.required, for: .horizontal); count.setContentHuggingPriority(.required, for: .horizontal)
    earlier.fire = { [unowned self] in step(-1) }; later.fire = { [unowned self] in step(1) }; close.fire = { [unowned p] in p.closeFind() }
    for r in [row, second] { r.axis = .horizontal; r.spacing = 6; r.alignment = .center }
    both.axis = .vertical; both.spacing = 6
    both.addArrangedSubview(row); both.addArrangedSubview(second); arrange()
    both.translatesAutoresizingMaskIntoConstraints = false; addSubview(both)
    let s = safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      both.leadingAnchor.constraint(equalTo: s.leadingAnchor, constant: 8), both.trailingAnchor.constraint(equalTo: s.trailingAnchor, constant: -8),
      both.topAnchor.constraint(equalTo: topAnchor, constant: 5), both.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
      field.heightAnchor.constraint(equalTo: close.heightAnchor),
    ])
    // Selbst angemeldet: Die Ansicht darüber erfährt es früher, als es hier gilt
    registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self, UITraitHorizontalSizeClass.self]) { (b: FindBar, _: UITraitCollection) in b.update(b.words) }
  }
  required init?(coder: NSCoder) { fatalError("nur aus dem Code") }

  /// Ist die Schrift sehr groß und der Platz schmal, bliebe neben Trefferzahl und Tasten nichts vom Feld: Dann kommen sie darunter
  private func arrange() {
    let two = traitCollection.preferredContentSizeCategory.isAccessibilityCategory && traitCollection.horizontalSizeClass != .regular
    if second.isHidden == !two, !row.arrangedSubviews.isEmpty { return }
    second.hide(!two)
    for v in [count, earlier, later, close] { v.removeFromSuperview() }
    for v in [field] + (two ? [close] : [count, earlier, later, close]) { row.addArrangedSubview(v) }
    if two { for v in [count, earlier, later] { second.addArrangedSubview(v) } }
    (two ? second : row).setCustomSpacing(10, after: count)
    count.textAlignment = two ? .left : .right; count.setContentHuggingPriority(two ? .init(1) : .required, for: .horizontal)
  }

  func update(_ w: Words) {
    words = w; arrange()
    field.font = Look.font(17, .regular, traitCollection); count.font = Look.font(15, .regular, traitCollection)
    field.layer.borderColor = Look.edge.resolvedColor(with: traitCollection).cgColor
    field.attributedPlaceholder = NSAttributedString(string: w["find"], attributes: [.foregroundColor: Look.quiet]); field.accessibilityLabel = w["find"]
    for (c, k) in [(earlier, "findEarlier"), (later, "findLater"), (close, "findClose")] { c.accessibilityLabel = w[k] }
    show()
  }
  func open(_ text: String?) {
    if let text, !text.isEmpty { field.text = text }
    field.becomeFirstResponder(); field.selectAll(nil); search(near: nil)
  }
  func shut() { searching?.cancel(); found = []; field.resignFirstResponder(); mark() }

  @objc private func typed() { search(near: nil) }
  /// Neue Ausgabe: noch einmal suchen, aber beim selben Treffer bleiben
  func again() { if !isHidden, field.text?.isEmpty == false { search(near: found.indices.contains(at) ? found[at].start : nil, reveal: false, after: 400) } }
  private func search(near: Spot?, reveal: Bool = true, after ms: Int = 60) {
    searching?.cancel()
    let term = field.text ?? "", engine = pane.model.engine
    if term.isEmpty { found = []; mark(); return }
    searching = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(ms))
      if Task.isCancelled { return }
      let work = Task.detached(priority: .userInitiated) { engine.find(term) }
      let r = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
      guard let self, let r, !Task.isCancelled else { return }
      found = r; at = near.flatMap { n in r.firstIndex { $0.start >= n } } ?? max(0, r.count - 1)
      mark()
      if reveal, r.indices.contains(at) { pane.canvas.reveal(r[at]) }
      if reveal { UIAccessibility.post(notification: .announcement, argument: count.text) }
    }
  }
  private func step(_ d: Int) {
    if found.isEmpty { return }
    at = (at + d + found.count) % found.count
    mark(); pane.canvas.reveal(found[at])
    UIAccessibility.post(notification: .announcement, argument: count.text)
  }
  private func mark() {
    let c = pane.canvas
    var m: [Int: [Mark]] = [:]
    for (i, s) in found.enumerated() { for row in s.start.row...s.end.row { if let r = s.columns(row, c.head.cols) { m[row, default: []].append(Mark(columns: r, active: i == at)) } } }
    c.marks = m; c.decorate(); show()
  }
  private func show() {
    count.text = field.text?.isEmpty != false ? "" : found.isEmpty ? words["findNone"] : words["findOf", ["at": "\(at + 1)", "of": "\(found.count)"]]
    for c in [earlier, later] { c.isEnabled = !found.isEmpty; c.alpha = found.isEmpty ? 0.45 : 1 }
  }

  func textFieldShouldReturn(_: UITextField) -> Bool { step(-1); return false }
  override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    for p in presses {
      if p.key?.keyCode == .keyboardEscape { pane.closeFind(); return }
      if p.key?.keyCode == .keyboardReturnOrEnter, p.key?.modifierFlags.contains(.shift) == true { step(1); return }
    }
    super.pressesBegan(presses, with: event)
  }
  func next(_ d: Int) { step(d) }
}
#endif
