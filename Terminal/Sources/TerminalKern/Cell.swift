// Aufbau der Zellen wie in xterm.js 6.0 (common/buffer/Constants.ts), damit sich beide Abbilder Zelle für Zelle vergleichen lassen.

/// Eine Zelle: Zeichen und Breite, Vordergrund mit Schaltern, Hintergrund mit Schaltern.
public struct Cell: Equatable, Sendable {
  public var content: UInt32
  public var fg: UInt32
  public var bg: UInt32
  @inline(__always) public init(content: UInt32 = Cell.empty, fg: UInt32 = 0, bg: UInt32 = 0) { self.content = content; self.fg = fg; self.bg = bg }

  // content: 21 Bit Zeichen, dann „mehrere Zeichen“ (stehen in der Zeile), dann zwei Bit Breite
  public static let codeMask: UInt32 = 0x1F_FFFF, combined: UInt32 = 0x20_0000, contentMask: UInt32 = 0x3F_FFFF, widthMask: UInt32 = 0xC0_0000, widthShift: UInt32 = 22
  /// Leere Zelle, eine Spalte breit
  public static let empty: UInt32 = 1 << 22

  // Farbe: 24 Bit Wert, zwei Bit Art
  public static let rgbMask: UInt32 = 0xFF_FFFF, modeMask: UInt32 = 0x300_0000, p16: UInt32 = 0x100_0000, p256: UInt32 = 0x200_0000, rgb: UInt32 = 0x300_0000
  // Schalter in fg
  public static let inverse: UInt32 = 0x400_0000, bold: UInt32 = 0x800_0000, underline: UInt32 = 0x1000_0000, blink: UInt32 = 0x2000_0000, invisible: UInt32 = 0x4000_0000, strike: UInt32 = 0x8000_0000
  // Schalter in bg
  public static let italic: UInt32 = 0x400_0000, dim: UInt32 = 0x800_0000, extended: UInt32 = 0x1000_0000, protected: UInt32 = 0x2000_0000, overline: UInt32 = 0x4000_0000

  @inline(__always) public var width: Int { Int(content >> Cell.widthShift) }
  @inline(__always) public var code: UInt32 { content & Cell.codeMask }
  @inline(__always) public var hasContent: Bool { content & Cell.contentMask != 0 }
  @inline(__always) public var isCombined: Bool { content & Cell.combined != 0 }
}

/// Ziel eines OSC-8-Links. Lebt, solange eine Zelle darauf zeigt.
public final class Link: Sendable {
  public let uri: String, id: String
  init(uri: String, id: String) { self.uri = uri; self.id = id }
  /// Teile eines Links gehören zusammen, wenn das Programm ihnen dieselbe Kennung gab
  public func same(as o: Link) -> Bool { self === o || (!id.isEmpty && id == o.id && uri == o.uri) }
}

public enum UnderlineStyle: UInt32, Sendable { case none, single, double, curly, dotted, dashed }

/// Was nur wenige Zellen haben: Art und Farbe der Unterstreichung, Link
public struct Extended: Sendable {
  /// Farbe in den unteren 26 Bit, Art der Unterstreichung ab Bit 26
  public var raw: UInt32 = 0
  public var link: Link?
  public var isEmpty: Bool { raw & 0x1C00_0000 == 0 && link == nil }
  public var style: UnderlineStyle {
    get { UnderlineStyle(rawValue: (raw >> 26) & 7) ?? .single }
    set { raw = raw & ~0x1C00_0000 | newValue.rawValue << 26 }
  }
  public var color: UInt32 {
    get { raw & 0x3FF_FFFF }
    set { raw = raw & ~0x3FF_FFFF | newValue & 0x3FF_FFFF }
  }
}

/// Womit gerade geschrieben wird
struct Attributes {
  var fg: UInt32 = 0, bg: UInt32 = 0, ext = Extended()
  mutating func updateExtended() { if ext.isEmpty { bg &= ~Cell.extended } else { bg |= Cell.extended } }
}
