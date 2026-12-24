/// Bildschirm samt Verlauf, übertragen aus common/buffer/Buffer.ts und BufferReflow.ts. Für Windows gilt, was der Desktop einstellt:
/// ConPTY ab Windows 11, dort ordnet das Terminal bei neuer Breite selbst um und holt beim Wachsen nichts aus dem Verlauf zurück.
final class Buffer {
  var lines: Ring
  var x = 0, y = 0, base = 0
  var scrollTop = 0, scrollBottom: Int
  var savedX = 0, savedY = 0, savedFg: UInt32 = 0, savedBg: UInt32 = 0, savedCharset: Charset?
  private var tabs: [Bool] = []
  private(set) var cols: Int, rows: Int
  let history: Int?
  private let clock: Clock

  init(cols: Int, rows: Int, history: Int?, clock: Clock) {
    self.cols = cols; self.rows = rows; self.history = history; self.clock = clock
    lines = Ring(rows + (history ?? 0)); scrollBottom = rows - 1
    resetTabs()
  }
  func blank(_ cols: Int, _ fill: Cell = Cell(), wrapped: Bool = false) -> Line { Line(cols, clock, fill: fill, isWrapped: wrapped) }
  func fillRows(_ fill: Cell = Cell()) { if lines.count == 0 { for _ in 0..<rows { lines.push(blank(cols, fill)) } } }
  func clear() {
    base = 0; x = 0; y = 0
    lines = Ring(rows + (history ?? 0)); scrollTop = 0; scrollBottom = rows - 1
    resetTabs()
  }

  // MARK: Tabulatoren

  private func resetTabs() { tabs = []; var i = 0; while i < cols { setTab(i, true); i += 8 } }
  func extendTabs(from: Int) {
    var i = hasTab(from) ? from : previousTab(from)
    while i < cols { setTab(i, true); i += 8 }
  }
  private func hasTab(_ i: Int) -> Bool { i >= 0 && i < tabs.count && tabs[i] }
  func setTab(_ i: Int, _ on: Bool) {
    if i >= tabs.count { if !on { return }; tabs += Array(repeating: false, count: i + 1 - tabs.count) }
    tabs[i] = on
  }
  func clearTabs() { tabs = [] }
  func previousTab(_ from: Int) -> Int { var i = from - 1; while !hasTab(i), i > 0 { i -= 1 }; return i >= cols ? cols - 1 : max(0, i) }
  func nextTab(_ from: Int) -> Int { var i = from + 1; while !hasTab(i), i < cols { i += 1 }; return i >= cols ? cols - 1 : max(0, i) }

  // MARK: Größe

  func resize(_ newCols: Int, _ newRows: Int, windows: Bool) {
    let newMax = newRows + (history ?? 0)
    var down = 0
    if newMax > lines.max || lines.count == 0 { lines.max = newMax }
    if lines.count > 0 {
      if cols < newCols { for i in 0..<lines.count { lines[i]!.resize(newCols, Cell()) } }
      if rows < newRows {
        for _ in rows..<newRows where lines.count < newRows + base {
          // ConPTY zeichnet den Schirm nach einem Wechsel selbst neu; sonst rückt der Verlauf herunter, solange unten nichts frei ist
          if !windows, base > 0, lines.count <= base + y + down + 1 { base -= 1; down += 1 } else { lines.push(blank(newCols)) }
        }
      } else {
        var r = rows
        while r > newRows {
          if lines.count > newRows + base { if lines.count > base + y + 1 { lines.pop() } else { base += 1 } }
          r -= 1
        }
      }
      if newMax < lines.max {
        let n = lines.count - newMax
        if n > 0 { lines.trimStart(n); base = max(base - n, 0); savedY = max(savedY - n, 0) }
        lines.max = newMax
      }
      x = min(x, newCols - 1); y = min(y, newRows - 1) + down; savedX = min(savedX, newCols - 1)
      scrollTop = 0
    }
    scrollBottom = newRows - 1
    if history != nil {
      if cols < newCols { reflowLarger(newCols, newRows) } else if cols > newCols { reflowSmaller(newCols, newRows) }
      if cols > newCols { for i in 0..<lines.count { lines[i]!.resize(newCols, Cell()) } }
    }
    cols = newCols; rows = newRows
    if lines.count > 0 {
      // Bei kurzem Verlauf rechnet das Vorbild beim Umordnen über das Ende hinaus. Der Bildschirm muss aber immer ganz da sein.
      base = max(0, min(base, lines.count - rows))
      while lines.count < rows { lines.push(blank(cols)) }
    }
    for i in 0..<min(base, lines.count) { lines[i]!.pack() }
  }

  /// Wird es breiter, rücken umbrochene Zeilen zusammen. Die Zeile, in der geschrieben wird, bleibt: Das Programm zeichnet sie selbst neu.
  private func reflowLarger(_ newCols: Int, _ newRows: Int) {
    let cursor = base + y
    var gone: [(at: Int, n: Int)] = [], top = 0
    while top < lines.count - 1 {
      var i = top + 1
      if !lines[i]!.isWrapped { top += 1; continue }
      var group = [lines[top]!]
      while i < lines.count, lines[i]!.isWrapped { group.append(lines[i]!); i += 1 }
      if cursor >= top, cursor < i { top += group.count; continue }
      var dst = 0, dstCol = Buffer.wrappedLength(group, 0, cols), src = 1, srcCol = 0
      while src < group.count {
        let len = Buffer.wrappedLength(group, src, cols), n = min(len - srcCol, newCols - dstCol)
        group[dst].copy(group[src], srcCol, dstCol, n, reverse: false)
        dstCol += n
        if dstCol == newCols { dst += 1; dstCol = 0 }
        srcCol += n
        if srcCol == len { src += 1; srcCol = 0 }
        // Ein breites Zeichen passt nicht auf die letzte Spalte: Es wandert mit in die nächste Zeile
        if dstCol == 0, dst != 0, group[dst - 1].width(newCols - 1) == 2 {
          group[dst].copy(group[dst - 1], newCols - 1, dstCol, 1, reverse: false); dstCol += 1
          group[dst - 1].open(); group[dst - 1].put(newCols - 1, Cell())
        }
      }
      if dst < group.count { group[dst].replace(dstCol, newCols, Cell()) }
      var n = 0
      for i in stride(from: group.count - 1, to: 0, by: -1) { if i > dst || group[i].trimmedLength == 0 { n += 1 } else { break } }
      if n > 0 { gone.append((top + group.count - n, n)) }
      top += group.count
    }
    if gone.isEmpty { return }
    var keep: [Line] = [], next = 0, i = 0, removed = 0
    keep.reserveCapacity(lines.count)
    while i < lines.count {
      if next < gone.count, gone[next].at == i { i += gone[next].n; removed += gone[next].n; next += 1 } else { keep.append(lines[i]!); i += 1 }
    }
    for (i, l) in keep.enumerated() { lines[i] = l }
    lines.setCount(keep.count)
    for _ in 0..<removed {
      if base == 0 {
        if y > 0 { y -= 1 }
        if lines.count < newRows { lines.push(blank(newCols)) }
      } else { base -= 1 }
    }
    savedY = max(savedY - removed, 0)
  }

  private func reflowSmaller(_ newCols: Int, _ newRows: Int) {
    var insert: [(start: Int, lines: [Line])] = [], added = 0, top = lines.count - 1
    while top >= 0 {
      defer { top -= 1 }
      var next = lines[top]!
      if !next.isWrapped, next.trimmedLength <= newCols { continue }
      var group = [next]
      while next.isWrapped, top > 0 { top -= 1; next = lines[top]!; group.append(next) }
      group.reverse()
      if base + y >= top, base + y < top + group.count { continue }
      let lastLength = group[group.count - 1].trimmedLength, lengths = Buffer.newLengths(group, cols, newCols), more = lengths.count - group.count
      let trimmed = base == 0 && y != lines.count - 1 ? max(0, y - lines.max + more) : max(0, lines.count - lines.max + more)
      let fresh = (0..<max(0, more)).map { _ in blank(newCols, wrapped: true) }
      if !fresh.isEmpty { insert.append((top + group.count + added, fresh)); added += fresh.count }
      group += fresh
      var dst = lengths.count - 1, dstCol = dst >= 0 ? lengths[dst] : 0
      if dstCol == 0 { dst -= 1; dstCol = dst >= 0 ? lengths[dst] : 0 }
      var src = group.count - more - 1, srcCol = lastLength
      while src >= 0, dst >= 0, dst < group.count {
        let n = min(srcCol, dstCol)
        group[dst].copy(group[src], srcCol - n, dstCol - n, n, reverse: true)
        dstCol -= n
        if dstCol == 0 { dst -= 1; dstCol = dst >= 0 ? lengths[dst] : 0 }
        srcCol -= n
        if srcCol == 0 { src -= 1; srcCol = Buffer.wrappedLength(group, max(src, 0), cols) }
      }
      for i in 0..<min(group.count, lengths.count) where lengths[i] < newCols { group[i].open(); group[i].put(lengths[i], Cell()) }
      for _ in 0..<max(0, more - trimmed) {
        if base == 0 {
          if y < newRows - 1 { y += 1; lines.pop() } else { base += 1 }
        } else if base < min(lines.max, lines.count + added) - newRows { base += 1 }
      }
      savedY = min(savedY + more, base + newRows - 1)
    }
    if insert.isEmpty { return }
    // Von unten her einsetzen; was über die Obergrenze geht, fällt oben hinaus
    var all: [Line] = []
    all.reserveCapacity(lines.count + added)
    var pending = insert.reversed().makeIterator(), next = pending.next(), done = 0
    for i in 0..<lines.count {
      while let n = next, n.start - (added - done - n.lines.count) <= i { all += n.lines; done += n.lines.count; next = pending.next() }
      all.append(lines[i]!)
    }
    while let n = next { all += n.lines; next = pending.next() }
    let over = max(0, all.count - lines.max)
    if over > 0 { lines.trimStart(over) }
    lines.setCount(all.count - over)
    for i in 0..<lines.count { lines[i] = all[i + over] }
  }

  private static func newLengths(_ group: [Line], _ old: Int, _ new: Int) -> [Int] {
    let need = group.indices.reduce(0) { $0 + wrappedLength(group, $1, old) }
    var res: [Int] = [], col = 0, line = 0, have = 0
    while have < need {
      if need - have < new { res.append(need - have); break }
      col += new
      let len = wrappedLength(group, line, old)
      if col > len { col -= len; line += 1 }
      let wide = line < group.count && col > 0 && group[line].width(col - 1) == 2
      if wide { col -= 1 }
      res.append(wide ? new - 1 : new); have += wide ? new - 1 : new
    }
    return res
  }
  private static func wrappedLength(_ group: [Line], _ i: Int, _ cols: Int) -> Int {
    if i == group.count - 1 { return group[i].trimmedLength }
    // Die letzte Spalte blieb frei, weil ein breites Zeichen nicht mehr hineinpasste
    return !group[i].hasContent(cols - 1) && group[i].width(cols - 1) == 1 && group[i + 1].width(0) == 2 ? cols - 1 : cols
  }
}
