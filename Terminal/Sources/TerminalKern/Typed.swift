import Foundation

/// Was die Bildschirmtastatur für ihren Text hält. Wischeingabe, Diktat und Wortvorschläge ersetzen im Nachhinein, was sie schon
/// geschrieben haben; ein Terminal kennt aber nur Zeichen und Löschen. Hier wird aus einer Ersetzung beides.
public struct Typed: Sendable {
  public private(set) var text = ""
  /// Länger muss sich niemand erinnern: Ersetzt wird höchstens der letzte Satz
  static let most = 600
  public init() {}

  public var length: Int { text.utf16.count }
  /// Der Zusammenhang ist weg (Enter, Pfeile, Einfügen): Was jetzt links steht, weiß niemand mehr
  public mutating func forget() { text = "" }

  /// Ersetzt `range` und liefert, was dafür ans Programm geht
  public mutating func replace(_ range: NSRange, _ new: String) -> String {
    let old = text, ns = text as NSString, r = NSIntersectionRange(range, NSRange(location: 0, length: ns.length))
    let at = range.location >= ns.length ? NSRange(location: ns.length, length: 0) : r
    text = ns.replacingCharacters(in: at, with: new)
    let same = zip(old, text).prefix { $0 == $1 }.count
    let send = String(repeating: "\u{7F}", count: old.count - same) + String(text.dropFirst(same))
    if text.count > Typed.most { text = String(text.suffix(Typed.most / 2)) }
    return send
  }
  public mutating func append(_ s: String) -> String { replace(NSRange(location: length, length: 0), s) }
  /// Ein Zeichen zurück; auch dann, wenn hier nichts mehr steht, denn das Programm hat womöglich noch etwas
  public mutating func deleteBackward() -> String { if !text.isEmpty { text.removeLast() }; return "\u{7F}" }
}
