import Foundation

/// Stelle im Text: bleibende Zeilennummer (`trimmed + Index`) und Spalte
public struct Spot: Hashable, Comparable, Sendable {
  public var row: Int, col: Int
  public init(row: Int, col: Int) { self.row = row; self.col = col }
  public static func < (a: Spot, b: Spot) -> Bool { (a.row, a.col) < (b.row, b.col) }
}
/// Bereich im Text; `end` gehört nicht mehr dazu
public struct Span: Hashable, Sendable {
  public var start: Spot, end: Spot
  public init(_ start: Spot, _ end: Spot) { self.start = min(start, end); self.end = max(start, end) }
  public var isEmpty: Bool { start == end }
  /// Spalten, die in dieser Zeile dazugehören
  public func columns(_ row: Int, _ cols: Int) -> Range<Int>? {
    if row < start.row || row > end.row { return nil }
    let a = row == start.row ? min(start.col, cols) : 0, b = row == end.row ? min(end.col, cols) : cols
    return a < b ? a..<b : nil
  }
}
public struct Found: Sendable, Equatable { public let uri: String, span: Span }

/// Was man mit dem Text macht: auswählen, suchen, Links finden. Zeilen, die nur der Rand umgebrochen hat, zählen als eine.
extension Emulator {
  private func at(_ row: Int) -> Line? { line(row - trimmed) }
  public var firstRow: Int { trimmed }
  public var lastRow: Int { trimmed + lineCount - 1 }

  public func text(_ s: Span) -> String {
    var res: [String] = []
    for row in max(s.start.row, firstRow)...max(firstRow, min(s.end.row, lastRow)) {
      guard let l = at(row) else { continue }
      let part = l.string(from: row == s.start.row ? s.start.col : 0, to: row == s.end.row ? min(s.end.col, l.length) : nil)
      if l.isWrapped, row > s.start.row, !res.isEmpty { res[res.count - 1] += part } else { res.append(part) }
    }
    // Claude Code füllt Zeilen bis zum Rand mit Leerzeichen auf; beim Einfügen woanders stören sie nur
    return res.map { l in String(l.replacingOccurrences(of: "\u{A0}", with: " ").reversed().drop { $0 == " " }.reversed()) }.joined(separator: "\n")
  }

  private static let separators = Set(" ()[]{}',\"`│┃║╎┆┊".unicodeScalars.map(\.value))
  /// Das Wort unter dem Finger, auch über den Umbruch hinweg. Auf einer leeren Stelle: nichts.
  public func word(_ s: Spot) -> Span? {
    func part(_ p: Spot) -> Bool { guard let c = at(p.row)?[p.col] else { return false }; return c.hasContent || c.width == 0 ? !Emulator.separators.contains(c.isCombined ? 0 : c.code) || c.width == 0 : false }
    func before(_ p: Spot) -> Spot? { p.col > 0 ? Spot(row: p.row, col: p.col - 1) : at(p.row)?.isWrapped == true && at(p.row - 1) != nil ? Spot(row: p.row - 1, col: cols - 1) : nil }
    func after(_ p: Spot) -> Spot? { p.col < cols - 1 ? Spot(row: p.row, col: p.col + 1) : at(p.row + 1)?.isWrapped == true ? Spot(row: p.row + 1, col: 0) : nil }
    if s.col < 0 || s.col >= cols || !part(s) { return nil }
    var a = s, b = s, steps = 0
    while let p = before(a), part(p), steps < 4096 { a = p; steps += 1 }
    while let p = after(b), part(p), steps < 8192 { b = p; steps += 1 }
    return Span(a, Spot(row: b.row, col: b.col + 1))
  }
  /// Die ganze Zeile samt Umbruch
  public func wholeLine(_ row: Int) -> Span? {
    guard at(row) != nil else { return nil }
    var a = row, b = row
    while at(a)?.isWrapped == true, at(a - 1) != nil { a -= 1 }
    while at(b + 1)?.isWrapped == true { b += 1 }
    return Span(Spot(row: a, col: 0), Spot(row: b, col: max(1, at(b)!.trimmedLength)))
  }
  public var everything: Span? {
    var b = lastRow
    while b > firstRow, at(b)!.trimmedLength == 0 { b -= 1 }
    let n = at(b)!.trimmedLength
    return n == 0 && b == firstRow ? nil : Span(Spot(row: firstRow, col: 0), Spot(row: b, col: n))
  }

  /// Zusammengehörige Zeilen als ein Text; `spots` sagt zu jeder UTF-16-Einheit, wo sie steht, und am Ende, wo es aufhört
  private func joined(_ first: Int, _ last: Int) -> (text: String, spots: [Spot]) {
    var text = "", spots: [Spot] = []
    for row in first...last {
      guard let l = at(row) else { break }
      var columns: [Int] = []
      // Vor einem Umbruch zählt die Zeile ganz, sonst fehlte ein Leerzeichen am Rand; ein freier Platz vor einem breiten Zeichen zählt nicht
      let whole = row < last, cut = whole && !l.hasContent(cols - 1) && l.width(cols - 1) == 1 && at(row + 1)?.width(0) == 2
      text += l.string(to: cut ? cols - 1 : nil, trimmed: !whole, columns: &columns)
      spots += columns.dropLast().map { Spot(row: row, col: $0) }
      if row == last { spots.append(Spot(row: row, col: columns.last ?? 0)) }
    }
    return (text, spots)
  }

  /// Fundstellen von oben nach unten; Groß und klein zählt gleich wie am Desktop. Sucht ab `row` in etwa so vielen Zeilen und
  /// sagt, wo es weitergeht: So steht das Bild bei langem Verlauf nicht, bis alles durchsucht ist.
  public func find(_ term: String, from: Int, lines: Int, most: Int = 20000) -> (found: [Span], next: Int?) {
    if term.isEmpty { return ([], nil) }
    var res: [Span] = [], row = max(from, firstRow)
    let end = row + lines
    while row <= lastRow, row < end, res.count < most {
      var last = row
      while at(last + 1)?.isWrapped == true { last += 1 }
      if at(row)!.trimmedLength > 0 || last > row {
        let (text, spots) = joined(row, last), ns = text as NSString
        var from = 0
        while from < ns.length, res.count < most {
          let r = ns.range(of: term, options: [.caseInsensitive, .literal], range: NSRange(location: from, length: ns.length - from))
          if r.location == NSNotFound || r.length == 0 { break }
          res.append(Span(spots[r.location], after(spots, r)))
          from = r.location + r.length
        }
      }
      row = last + 1
    }
    return (res, row <= lastRow && res.count < most ? row : nil)
  }
  /// Ende einer Fundstelle: hinter ihrem letzten Zeichen, nicht am Anfang der nächsten Zeile
  private func after(_ spots: [Spot], _ r: NSRange) -> Spot {
    let last = spots[r.location + r.length - 1]
    return Spot(row: last.row, col: last.col + max(1, at(last.row)?.width(last.col) ?? 1))
  }

  private static let urls = try! NSRegularExpression(pattern: #"(https?|HTTPS?):/{2}[^\s"'!*(){}|\\^<>`]*[^\s"':,.!?{}|\\^~\[\]`()<>]"#)
  /// Links einer Zeile: vom Programm benannte (OSC 8) und Adressen im Text, beide auch über den Umbruch hinweg
  public func links(_ row: Int) -> [Found] {
    guard at(row) != nil else { return [] }
    var res: [Found] = [], x = 0
    while x < cols {
      guard let l = at(row)!.extended(x)?.link else { x += 1; continue }
      var a = Spot(row: row, col: x), b = a
      func same(_ s: Spot) -> Bool { at(s.row)?.extended(s.col)?.link?.same(as: l) == true }
      while x < cols, same(Spot(row: row, col: x)) { b.col = x; x += 1 }
      var n = 0
      while a.col == 0, at(a.row)?.isWrapped == true, same(Spot(row: a.row - 1, col: cols - 1)), n < 64 {
        a = Spot(row: a.row - 1, col: cols - 1); while a.col > 0, same(Spot(row: a.row, col: a.col - 1)) { a.col -= 1 }
        n += 1
      }
      while b.col == cols - 1, at(b.row + 1)?.isWrapped == true, same(Spot(row: b.row + 1, col: 0)), n < 128 {
        b = Spot(row: b.row + 1, col: 0); while b.col < cols - 1, same(Spot(row: b.row, col: b.col + 1)) { b.col += 1 }
        n += 1
      }
      res.append(Found(uri: l.uri, span: Span(a, Spot(row: b.row, col: b.col + 1))))
    }
    var first = row, last = row
    while at(first)?.isWrapped == true, at(first - 1) != nil, row - first < 32 { first -= 1 }
    while at(last + 1)?.isWrapped == true, last - row < 32 { last += 1 }
    let (text, spots) = joined(first, last)
    if text.contains("://") {
      for m in Emulator.urls.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)) {
        let uri = (text as NSString).substring(with: m.range)
        guard let u = URL(string: uri), u.host() != nil else { continue }
        let span = Span(spots[m.range.location], after(spots, m.range))
        if span.start.row <= row, span.end.row >= row, !res.contains(where: { $0.span.start < span.end && span.start < $0.span.end }) { res.append(Found(uri: uri, span: span)) }
      }
    }
    return res
  }
  public func link(_ s: Spot) -> Found? { links(s.row).first { $0.span.columns(s.row, cols)?.contains(s.col) == true } }
}
