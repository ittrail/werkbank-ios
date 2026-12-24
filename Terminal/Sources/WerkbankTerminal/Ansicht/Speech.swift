#if canImport(UIKit)
import TerminalKern
import UIKit

/// VoiceOver: jede Zeile ein Element, umgebrochene als eine; neue Ausgabe wird auf Wunsch angesagt
@MainActor final class Speech {
  weak var canvas: Canvas?
  private var known: [Int: Row] = [:], stale = true
  private var speaker = Speaker(), waiting: Task<Void, Never>?, first = true, epoch = 0

  final class Row: UIAccessibilityElement {
    var link: String?
    weak var canvas: Canvas?
    override func accessibilityActivate() -> Bool {
      if let link { canvas?.model.output?.open(link: link); return true }
      canvas?.pane?.focus()
      return canvas?.pane?.isTyping == true
    }
  }

  func moved() { stale = true }
  func elements() -> [Any] {
    guard let canvas else { return [] }
    if !stale { return known.keys.sorted().map { known[$0]! } }
    stale = false
    var rows: [(row: Int, n: Int, text: String, link: String?)] = []
    canvas.model.engine.read { t in
      var row = canvas.geo.rows.lowerBound
      while row < canvas.geo.rows.upperBound, let s = t.wholeLine(row) {
        let text = t.text(s).trimmingCharacters(in: .whitespaces)
        // Rahmen und Linien sagen niemandem etwas
        if text.unicodeScalars.contains(where: { $0.properties.isAlphabetic || $0.properties.numericType != nil }) { rows.append((s.start.row, s.end.row - s.start.row + 1, text, t.links(row).first?.uri)) }
        row = max(row, s.end.row) + 1
      }
    }
    let cell = canvas.geo.faces.cell
    var now: [Int: Row] = [:]
    for r in rows {
      // Dasselbe Element behalten, sonst verliert VoiceOver bei jeder Ausgabe seinen Platz
      let e = known[r.row] ?? Row(accessibilityContainer: canvas)
      e.canvas = canvas; e.link = r.link; e.accessibilityLabel = r.text; e.accessibilityTraits = r.link == nil ? .staticText : [.staticText, .link]
      e.accessibilityFrameInContainerSpace = CGRect(x: canvas.geo.left, y: canvas.y(r.row), width: CGFloat(canvas.head.cols) * cell.width, height: CGFloat(r.n) * cell.height).intersection(CGRect(origin: canvas.contentOffset, size: canvas.bounds.size))
      now[r.row] = e
    }
    known = now
    return now.keys.sorted().map { now[$0]! }
  }
  func scroll(_ d: UIAccessibilityScrollDirection) -> Bool {
    guard let canvas, d == .up || d == .down, canvas.page(d == .down ? 1 : -1) else { return false }
    let a = canvas.geo.rows.lowerBound - canvas.head.trimmed + 1, b = canvas.geo.rows.upperBound - canvas.head.trimmed
    UIAccessibility.post(notification: .pageScrolled, argument: (canvas.pane?.words ?? Words(nil))["page", ["from": "\(a)", "to": "\(b)", "of": "\(canvas.head.count)"]])
    return true
  }

  func outputChanged() {
    guard let canvas else { return }
    if !canvas.model.speaksOutput || !UIAccessibility.isVoiceOverRunning { first = true; return }
    // Ein nachgereichter Bildschirm ist nichts Neues
    if canvas.head.epoch != epoch { epoch = canvas.head.epoch; first = true }
    if waiting != nil { return }
    // Gebündelt, sonst fiele jede Zeile der vorigen ins Wort
    waiting = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(900))
      guard let self, let canvas = self.canvas, canvas.window != nil else { self?.waiting = nil; return }
      waiting = nil
      let lines = canvas.model.engine.read { t -> [String] in
        var res: [String] = [], row = t.trimmed + t.base
        let own = t.wholeLine(row + t.cursor.y)
        while row <= t.lastRow, let s = t.wholeLine(row) { if s != own { res.append(t.text(s)) }; row = max(row, s.end.row) + 1 }
        return res
      }
      let news = speaker.news(lines, first: first)
      first = false
      if !news.isEmpty { UIAccessibility.post(notification: .announcement, argument: NSAttributedString(string: news, attributes: [.accessibilitySpeechQueueAnnouncement: true])) }
    }
  }
}
#endif
