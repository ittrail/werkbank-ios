/// Was eine Taste der Hardware-Tastatur tut. Gewöhnliche Zeichen laufen über das Textsystem, damit tote Tasten (´ + e) und
/// Eingabemethoden gehen; alles, was ein Terminal anders versteht, wird hier abgefangen.
public enum Board {
  public struct Press: Sendable {
    /// Nummer der Taste nach USB-HID, unabhängig von der Belegung
    public var code: Int
    /// Zeichen mit und ohne Zusatztasten, wie UIKit sie liefert
    public var characters: String, plain: String
    public var mods: Mods, command: Bool
    public init(code: Int, characters: String = "", plain: String = "", mods: Mods = [], command: Bool = false) {
      self.code = code; self.characters = characters; self.plain = plain; self.mods = mods; self.command = command
    }
  }
  public enum Act: Equatable, Sendable {
    /// Taste oder Zeichen mit Zusatztasten: geht so ans Programm und wiederholt sich, solange sie gehalten wird
    case key(Key, Mods), chord(String, Mods)
    /// Eine Seite im Verlauf blättern oder an ein Ende springen, ohne dass das Programm etwas merkt
    case page(Int), edge(Int)
    /// Das Textsystem ist dran
    case text
  }

  private static let keys: [Int: Key] = [
    0x28: .enter, 0x58: .enter, 0x29: .escape, 0x2A: .backspace, 0x2B: .tab, 0x49: .insert, 0x4A: .home, 0x4B: .pageUp, 0x4C: .delete, 0x4D: .end, 0x4E: .pageDown,
    0x4F: .right, 0x50: .left, 0x51: .down, 0x52: .up,
  ]
  /// Zeichen, die auf Belegungen wie der deutschen nur mit der Wahltaste zu erreichen sind. Alles andere mit ihr ist Alt.
  private static let typed = Set("@[]{}|\\~#^`$€„“”‚‘’«»–")

  public static func act(_ p: Press) -> Act {
    if p.command { return .text } // Kurzbefehle der App und des Systems
    if let k = keys[p.code] {
      // Wie am Desktop: Umschalt+Bild blättert im Verlauf
      if p.mods == .shift, k == .pageUp || k == .pageDown { return .page(k == .pageUp ? -1 : 1) }
      if p.mods == .shift, k == .home || k == .end { return .edge(k == .home ? -1 : 1) }
      return .key(k, p.mods)
    }
    if (0x3A...0x45).contains(p.code) { return .key(.function(p.code - 0x39), p.mods) }
    if p.mods.contains(.ctrl) { return p.plain.count == 1 ? .chord(p.plain, p.mods) : .text }
    if p.mods.contains(.alt) {
      // Leer heißt tote Taste: ~ liegt auf der deutschen Mac-Belegung auf Wahltaste+N
      if p.plain.count != 1 || p.characters.isEmpty || p.characters.allSatisfy({ typed.contains($0) }) { return .text }
      return .chord(p.plain, p.mods)
    }
    return .text
  }
}
