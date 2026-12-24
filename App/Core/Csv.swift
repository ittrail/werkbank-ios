import Foundation

/// Liest CSV: Trennzeichen aus der ersten Zeile erraten, Anführungszeichen beachten, auch mit Umbruch darin
struct Csv: Equatable, Sendable {
  var head: [String] = [], rows: [[String]] = []
  /// Zeichen je Spalte, höchstens 44: Längeres bricht um
  var widths: [Int] = []
  var numeric: [Bool] = []

  init(_ source: String) {
    let s = source.hasPrefix("\u{FEFF}") ? source.dropFirst() : source[...]
    let first = s.prefix { !$0.isNewline }
    let mark = ([";", "\t", ","] as [Character]).max { a, b in first.count { $0 == a } < first.count { $0 == b } }!
    var all: [[String]] = [], row: [String] = [], cell = "", quoted = false, i = s.startIndex
    while i < s.endIndex {
      let c = s[i], next = s.index(after: i)
      if quoted {
        if c == "\"" { if next < s.endIndex, s[next] == "\"" { cell.append(c); i = s.index(after: next); continue }; quoted = false } else { cell.append(c) }
      } else if c == "\"", cell.isEmpty { quoted = true }
      else if c == mark { row.append(cell); cell = "" }
      else if c.isNewline { row.append(cell); cell = ""; if row != [""] { all.append(row) }; row = [] }
      else { cell.append(c) }
      i = next
    }
    if !cell.isEmpty || !row.isEmpty { row.append(cell); all.append(row) }
    guard !all.isEmpty else { return }
    head = all.removeFirst(); rows = all
    let n = max(head.count, rows.map(\.count).max() ?? 0)
    widths = (0..<n).map { k in min(44, max(3, head[safe: k]?.count ?? 0, rows.prefix(500).map { $0[safe: k]?.count ?? 0 }.max() ?? 0)) }
    numeric = (0..<n).map { k in let v = rows.prefix(200).compactMap { $0[safe: k]?.nonEmpty }; return !v.isEmpty && v.allSatisfy { $0.wholeMatch(of: /[-+−]?[\d., ]+ ?[%€$]?/) != nil } }
  }
}
