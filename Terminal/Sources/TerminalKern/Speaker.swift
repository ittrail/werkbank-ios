/// Was VoiceOver von neuer Ausgabe vorliest. Claude Code zeichnet Uhr und Stern jede Sekunde neu; vorgelesen wird nur, was es noch nicht gab.
public struct Speaker: Sendable {
  private var known: [String] = []
  /// Mehr kann niemand am Stück anhören; das Neueste zählt
  static let most = 700
  public init() {}

  /// Zeile ohne das, was nur weiterzählt: Ziffern, Rahmen, Sterne
  private static func essence(_ s: String) -> String { String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.properties.isAlphabetic })) }

  /// `lines`: Zeilen des Bildschirms ohne die, in der gerade geschrieben wird. Beim ersten Mal gilt alles als bekannt.
  public mutating func news(_ lines: [String], first: Bool = false) -> String {
    let now = lines.map { ($0, Speaker.essence($0)) }.filter { !$0.1.isEmpty }
    var left = Dictionary(known.map { ($0, 1) }, uniquingKeysWith: +), fresh: [String] = []
    for (line, e) in now {
      if let n = left[e], n > 0 { left[e] = n - 1 } else { fresh.append(line) }
    }
    // Was kurz verdeckt war, soll beim Wiederkommen nicht noch einmal kommen
    known = Array((known.filter { left[$0, default: 0] > 0 } + now.map(\.1)).suffix(400))
    if first { return "" }
    var res: [String] = [], n = 0
    for l in fresh.reversed() {
      let t = l.split(whereSeparator: \.isWhitespace).joined(separator: " ").drop { !$0.isLetter && !$0.isNumber }
      if n + t.count > Speaker.most, !res.isEmpty { break }
      res.append(String(t.prefix(Speaker.most))); n += t.count
    }
    return res.reversed().joined(separator: "\n")
  }
}
