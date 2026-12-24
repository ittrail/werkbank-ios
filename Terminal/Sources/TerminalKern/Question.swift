/// Claudes Frage, wie sie am Schirm steht. Daran merkt die Ansicht, dass eine andere dasteht, bevor es die Liste der Sitzungen weiß.
public struct Question: Equatable, Sendable {
  /// Worum es geht, samt Befehl oder Änderung
  public let text: String
  /// Was zur Wahl steht. Schreibt jemand in eine der Zeilen hinein, ändert sie sich mit jeder Taste.
  public let choices: String

  /// Von der letzten durchgehenden Linie bis zur Auswahl. Was darüber steht, gehört nicht zur Frage: Dort drehen sich Kreisel und laufen Uhren. Eine gestrichelte Linie
  /// fasst nur eine Änderung ein, die gehört dazu. Ohne Linie zählt der Absatz über der Auswahl.
  init?(_ rows: [String]) {
    guard let first = rows.lastIndex(where: { Question.number($0) == 1 }) else { return nil }
    let above = rows[..<first]
    var from = above.lastIndex(where: Question.isRule).map { $0 + 1 }
    if from == nil, let end = above.lastIndex(where: { !Question.plain($0).isEmpty }) { from = above[..<end].lastIndex { Question.plain($0).isEmpty }.map { $0 + 1 } ?? 0 }
    text = above[(from ?? first)...].map(Question.plain).joined()
    choices = rows[first...].filter { Question.number($0) != nil }.map(Question.plain).joined(separator: "\n")
  }
  /// Wie viele Antworten anders lauten. Wer in eine hineinschreibt, ändert genau diese; eine andere Frage ändert mehr.
  public func differs(_ o: Question) -> Int {
    let a = choices.split(separator: "\n", omittingEmptySubsequences: false), b = o.choices.split(separator: "\n", omittingEmptySubsequences: false)
    return a.count == b.count ? zip(a, b).count { $0 != $1 } : max(a.count, b.count)
  }
  /// „❯ 2. Ja, immer“ ist 2
  private static func number(_ s: String) -> Int? {
    let t = s.unicodeScalars.drop { skips($0) }, digits = t.prefix { (0x30...0x39).contains($0.value) }, rest = t.dropFirst(digits.count)
    guard (1...2).contains(digits.count), rest.first == ".", rest.dropFirst().first?.properties.isWhitespace == true else { return nil }
    return Int(String(String.UnicodeScalarView(digits)))
  }
  private static func isRule(_ s: String) -> Bool {
    var n = 0
    for c in s.unicodeScalars { n = c.value == 0x2500 || c.value == 0x2501 || c.value == 0x2550 ? n + 1 : 0; if n == 10 { return true } }
    return false
  }
  /// Ohne Leerraum, denn umgebrochen wird je nach Breite anders, und ohne Pfeile, Rahmen, Häkchen und Kreisel: Sie sagen nur, wo man gerade steht
  private static func plain(_ s: String) -> String { String(String.UnicodeScalarView(s.unicodeScalars.filter { !skips($0) })) }
  private static func skips(_ c: Unicode.Scalar) -> Bool {
    switch c.value {
    case 0x203A, 0x2190...0x21FF, 0x2500...0x25FF, 0x2700...0x27BF, 0x2800...0x28FF: true
    default: c.properties.isWhitespace
    }
  }
}

extension Emulator {
  /// Nur vom Schirm des Programms, nicht aus dem Verlauf. `nil`, solange keine Auswahl dasteht.
  public var question: Question? { Question((0..<rows).map { line(base + $0)?.string() ?? "" }) }
}
