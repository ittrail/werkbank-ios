/// Der Anfang eines Textes durfte nicht hinaus, weil die Antwort davor noch unterwegs oder die Frage noch zu neu war. Dann verfällt auch alles danach samt Enter: Von „weiter so“ käme sonst
/// „ter so“ an und ginge gleich hinaus. Es endet erst, wenn die Sperre vorbei ist und eine Weile nichts mehr kam; dann beginnt jemand neu.
/// Gezählt wird in Schritten, die der Hauptfaden wirklich abgearbeitet hat, nicht nach der Uhr: Hing die App, kämen die aufgestauten Zeichen sonst scheinbar nach der Pause.
public struct Lapse: Sendable {
  public static let step = Duration.milliseconds(100)
  /// So viele Schritte lang tippt mitten im Satz niemand nicht weiter, auch nicht mit einem Finger
  static let pause = 15
  /// Zwischen zwei gewischten oder diktierten Wörtern vergeht leicht mehr als eine Sekunde
  static let long = 30
  /// Was jetzt kommt, verfällt
  public private(set) var on = false
  private var still = 0, whole = false
  /// Schritte seit dem letzten verfallenen Text
  private var text: Int?
  public init() {}

  public mutating func drop(_ s: String) {
    on = true; still = 0
    // Ersetzt die Tastatur etwas, stehen Löschzeichen davor
    let t = s.unicodeScalars.drop { $0.value == 0x7F }
    guard let c = t.first, c.value >= 0x20 else { return }
    if Substring(t).count > 1 { whole = true; text = 0 } else if !(0x30...0x39).contains(c.value) { text = 0 }
  }
  /// Ein Schritt ohne Eingabe. `locked`: Es darf noch gar nichts hinaus
  public mutating func rest(locked: Bool) {
    still += 1
    if !locked, still > (whole ? Lapse.long : Lapse.pause) { on = false; whole = false }
    if let n = text { text = n < Lapse.long ? n + 1 : nil }
  }
  /// Verfällt auch das? Enter oder eine Ziffer allein beantwortet etwas. Wer den Satz fertig tippt, kurz aufschaut und dann Enter drückt, träfe damit die nächste Frage.
  public func takes(answer: Bool) -> Bool { on || answer && text != nil }
  /// Es ging wieder Text hinaus
  public mutating func sent() { text = nil }
  public var idle: Bool { !on && text == nil }
}
