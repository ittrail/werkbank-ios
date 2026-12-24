/// Zählt die Eingriffe in ein Terminal
final class Clock { var time: UInt64 = 0; func next() -> UInt64 { time &+= 1; return time } }

/// Eine Zeile des Puffers, übertragen aus common/buffer/BufferLine.ts. Der Speicher ist von Hand verwaltet:
/// Bei Ausgabe am Stück geht jedes Zeichen hier durch, und jede Prüfung eines Swift-Felds kostet dort sichtbar Zeit.
public final class Line {
  private(set) var cells: UnsafeMutablePointer<Cell>
  /// Zellen, für die Speicher da ist. Kleiner als `length`, wenn die Zeile im Verlauf liegt: Der Rest ist leer und steht nirgends.
  private var stored: Int
  public private(set) var length: Int
  public internal(set) var isWrapped: Bool { didSet { if isWrapped != oldValue { touch() } } }
  private(set) var combined: [Int: String] = [:]
  private(set) var ext: [Int: Extended] = [:]
  /// Ändert sich mit jedem Eingriff und ist über alle Zeilen eines Terminals eindeutig; daran erkennt die Ansicht, was sie neu zeichnen muss.
  public private(set) var stamp: UInt64
  private let clock: Clock

  init(_ cols: Int, _ clock: Clock, fill: Cell = Cell(), isWrapped: Bool = false) {
    self.clock = clock; stamp = clock.next()
    cells = .allocate(capacity: max(1, cols)); stored = cols; length = cols; self.isWrapped = isWrapped
    cells.initialize(repeating: fill, count: cols)
  }
  deinit { cells.deallocate() }

  @inline(__always) func touch() { stamp = clock.next() }

  // MARK: Lesen

  @inline(__always) public subscript(_ i: Int) -> Cell { i < stored ? cells[i] : Cell() }
  @inline(__always) func width(_ i: Int) -> Int { self[i].width }
  @inline(__always) func hasContent(_ i: Int) -> Bool { self[i].hasContent }
  public func text(_ i: Int) -> String {
    let c = self[i]
    if c.isCombined { return combined[i] ?? "" }
    return c.code == 0 ? "" : String(Character(Unicode.Scalar(c.code) ?? "\u{FFFD}"))
  }
  public func extended(_ i: Int) -> Extended? { self[i].bg & Cell.extended != 0 ? ext[i] : nil }
  /// Abschrift zum Zeichnen: So ist die Sperre frei, bevor gemalt wird
  public func copy() -> (cells: [Cell], combined: [Int: String], ext: [Int: Extended]) {
    var n = min(stored, length)
    while n > 0, cells[n - 1] == Cell() { n -= 1 }
    return (Array(UnsafeBufferPointer(start: cells, count: n)), combined, ext)
  }
  public var trimmedLength: Int {
    var i = min(stored, length) - 1
    while i >= 0 { if cells[i].hasContent { return i + cells[i].width }; i -= 1 }
    return 0
  }
  /// Text der Zeile. `columns` bekommt zu jeder UTF-16-Einheit die Spalte, damit sich Fundstellen zurückrechnen lassen.
  public func string(from: Int = 0, to: Int? = nil, trimmed: Bool = true, columns: UnsafeMutablePointer<[Int]>? = nil) -> String {
    var res = "", x = from, end = to ?? length
    if trimmed { end = min(end, trimmedLength) }
    while x < end {
      let c = self[x], t = c.isCombined ? combined[x] ?? "" : c.code == 0 ? " " : String(Character(Unicode.Scalar(c.code) ?? "\u{FFFD}"))
      res += t
      if let columns { for _ in 0..<t.utf16.count { columns.pointee.append(x) } }
      x += max(1, c.width)
    }
    columns?.pointee.append(x)
    return res
  }

  // MARK: Schreiben

  @inline(__always) func put(_ i: Int, _ code: UInt32, _ width: Int, _ a: borrowing Attributes) {
    if a.bg & Cell.extended != 0 { ext[i] = a.ext }
    cells[i] = Cell(content: code | UInt32(width) << Cell.widthShift, fg: a.fg, bg: a.bg)
  }
  @inline(__always) func put(_ i: Int, _ c: Cell) { cells[i] = c }
  /// Vor jedem Schreiben: Eine Zeile aus dem Verlauf bekommt ihren vollen Speicher zurück.
  @inline(__always) func open() { if stored < length { grow() }; touch() }
  private func grow() { store(length) }
  private func store(_ n: Int) {
    let p = UnsafeMutablePointer<Cell>.allocate(capacity: max(1, n)), keep = min(n, stored)
    p.initialize(from: cells, count: keep)
    if n > keep { (p + keep).initialize(repeating: Cell(), count: n - keep) }
    cells.deallocate(); cells = p; stored = n
  }
  /// Zeile wandert in den Verlauf: Leere Zellen am Ende geben ihren Speicher frei. Bei 12 000 Zeilen macht das gut die Hälfte aus.
  func pack() {
    var n = stored
    while n > 0, cells[n - 1] == Cell() { n -= 1 }
    if n < stored - 8 { store(n) }
  }
  var bytes: Int { max(1, stored) * MemoryLayout<Cell>.stride }

  /// Verschiebt samt Anhang; nur für Zellen, die schon da sind
  private func move(_ from: Int, _ to: Int) {
    let c = cells[from]
    if c.isCombined { combined[to] = combined[from] }
    if c.bg & Cell.extended != 0 { ext[to] = ext[from] }
    cells[to] = c
  }
  func add(_ i: Int, _ code: UInt32, _ width: Int) {
    if i < 0 || i >= length { return }
    var c = cells[i].content
    let s = String(Character(Unicode.Scalar(code) ?? "\u{FFFD}"))
    if c & Cell.combined != 0 {
      // Eine Zelle nimmt nicht beliebig viele Zeichen auf: Sonst wüchse sie mit einer böswilligen Ausgabe ohne Grenze
      if let t = combined[i], t.unicodeScalars.count < 32 { combined[i] = t + s }
    } else if c & Cell.codeMask != 0 {
      combined[i] = text(i) + s
      c = c & ~Cell.codeMask | Cell.combined
    } else { c = code | Cell.empty }
    if width > 0 { c = c & ~Cell.widthMask | UInt32(width) << Cell.widthShift }
    cells[i].content = c
  }

  func insert(_ at: Int, _ n: Int, _ fill: Cell, _ e: Extended = Extended()) {
    open()
    let pos = at % length
    func set(_ i: Int) { cells[i] = fill; if fill.bg & Cell.extended != 0 { ext[i] = e } }
    if pos > 0, width(pos - 1) == 2 { set(pos - 1) }
    var i = length - pos - n - 1
    while i >= 0 { move(pos + i, pos + n + i); i -= 1 }
    for i in pos..<min(length, pos + n) { set(i) }
    if width(length - 1) == 2 { set(length - 1) }
  }
  func delete(_ at: Int, _ n: Int, _ fill: Cell) {
    open()
    let pos = at % length, blank = Cell(fg: fill.fg, bg: fill.bg)
    if n < length - pos {
      for i in 0..<(length - pos - n) { move(pos + n + i, pos + i) }
      for i in (length - n)..<length { cells[i] = fill }
    } else { for i in pos..<length { cells[i] = fill } }
    if pos > 0, width(pos - 1) == 2 { cells[pos - 1] = blank }
    if width(pos) == 0, !hasContent(pos) { cells[pos] = blank }
  }
  func replace(_ from: Int, _ to: Int, _ fill: Cell, keepProtected: Bool = false) {
    open()
    var i = from
    let blank = Cell(fg: fill.fg, bg: fill.bg)
    func free(_ x: Int) -> Bool { !keepProtected || cells[x].bg & Cell.protected == 0 }
    if from > 0, from <= length, width(from - 1) == 2, free(from - 1) { cells[from - 1] = blank }
    if to > 0, to < length, width(to - 1) == 2, free(to) { cells[to] = blank }
    while i < to, i < length { if free(i) { cells[i] = fill }; i += 1 }
  }
  func fill(_ c: Cell, keepProtected: Bool = false) {
    open()
    if keepProtected { for i in 0..<length where cells[i].bg & Cell.protected == 0 { cells[i] = c }; return }
    combined = [:]; ext = [:]
    cells.update(repeating: c, count: length)
  }
  func resize(_ cols: Int, _ fill: Cell) {
    if cols == length { return }
    touch()
    if cols > length {
      if fill == Cell(), stored < length { length = cols; return } // Verlauf: leere Zellen stehen nirgends
      let old = length
      if stored < cols { store(cols) } else { stored = cols }
      for i in old..<cols { cells[i] = fill }
    } else {
      if stored > cols { store(cols) }
      if !combined.isEmpty { combined = combined.filter { $0.key < cols } }
      if !ext.isEmpty { ext = ext.filter { $0.key < cols } }
    }
    length = cols
  }
  /// Füllt eine wiederverwendete Zeile neu, ohne sie neu anzulegen
  func recycle(_ cols: Int, _ c: Cell, isWrapped wrapped: Bool) {
    if stored != cols { cells.deallocate(); cells = .allocate(capacity: max(1, cols)); stored = cols }
    length = cols
    cells.initialize(repeating: c, count: cols)
    if !combined.isEmpty { combined = [:] }
    if !ext.isEmpty { ext = [:] }
    isWrapped = wrapped; touch()
  }
  func copy(_ src: Line, _ from: Int, _ to: Int, _ n: Int, reverse: Bool) {
    open()
    func one(_ i: Int) {
      // Hinter dem Zeilenende liegt die abgeschnittene Hälfte eines breiten Zeichens, keine leere Spalte
      let c = from + i < src.length ? src[from + i] : Cell(content: 0)
      cells[to + i] = c
      if c.bg & Cell.extended != 0 { ext[to + i] = src.ext[from + i] }
    }
    if reverse { var i = n - 1; while i >= 0 { one(i); i -= 1 } } else { for i in 0..<max(0, n) { one(i) } }
    if !src.combined.isEmpty { for (k, v) in src.combined where k >= from && k < from + n { combined[k - from + to] = v } }
  }
}
