/// Was Getipptes bedeutet, solange Claude etwas fragt. Manche Taste ist schon die Antwort, und danach kann am PC die nächste Frage offen sein, die hier noch niemand sieht.
/// Zwei Antworten dürfen darum nie zugleich unterwegs sein.
public struct Reply: Sendable {
  public enum Kind: Sendable { case answer, paste, other }
  /// Jemand schreibt freien Text: In „Nimm 10 Stück“ ist die 1 keine Wahl
  private var writing = false
  public init() {}

  public mutating func kind(_ s: String) -> Kind {
    switch s {
    // Umschalt und Tab heißt bei Änderungen an Dateien „ja, und ab jetzt immer“. Esc lehnt ab: Eine 1 hinterher stünde schon in Claudes Eingabezeile.
    case "\r", "\n", "\u{1B}", "\u{1B}[Z", "\u{3}": writing = false; return .answer
    // Umschalt und Enter ist im Text eine neue Zeile, auf einer Auswahl ein Enter
    case "\u{1B}\r": return writing ? .other : .answer
    // Damit verlässt man ein Textfeld
    case "\t", "\u{1B}[A", "\u{1B}[B", "\u{1B}OA", "\u{1B}OB": writing = false; return .other
    default: break
    }
    // Ersetzt die Tastatur etwas, stehen Löschzeichen davor
    let t = s.unicodeScalars.drop { $0.value == 0x7F }
    guard let c = t.first, c.value >= 0x20 else { return .other }
    let picks = !writing && (0x30...0x39).contains(c.value)
    if picks, t.count == 1 { return .answer }
    // „10 Stück“ aus einem Diktat ist Text. Zeichen für Zeichen getippt wählte es die 1 und schickte den Rest an die nächste Frage.
    writing = true
    return picks ? .paste : .other
  }
  public mutating func pasted() { writing = true }
}
