/// Ringliste der Zeilen mit fester Obergrenze, übertragen aus common/CircularList.ts.
struct Ring {
  private var slots: [Line?]
  private var start = 0
  private(set) var count = 0
  /// Zeilen, die oben hinausgefallen sind. Damit behält jede Zeile eine Nummer, auf die Blättern und Auswahl sich verlassen.
  private(set) var trimmed = 0

  init(_ max: Int) { slots = Array(repeating: nil, count: Swift.max(1, max)) }

  var max: Int {
    get { slots.count }
    set {
      if newValue == slots.count { return }
      var n = [Line?](repeating: nil, count: Swift.max(1, newValue))
      for i in 0..<Swift.min(newValue, count) { n[i] = self[i] }
      slots = n; start = 0
    }
  }
  var isFull: Bool { count == slots.count }
  @inline(__always) private func at(_ i: Int) -> Int { let k = start + i; return k < slots.count ? k : k % slots.count }
  @inline(__always) subscript(_ i: Int) -> Line? {
    get { slots[at(i)] }
    set { slots[at(i)] = newValue }
  }
  mutating func setCount(_ n: Int) {
    // Abweichung vom Vorbild: Es leert dort falsche Plätze, sobald der Ring umläuft; hier die, die dazukommen
    if n > count { for i in count..<n { self[i] = nil } } else { for i in n..<count { self[i] = nil } }
    count = n
  }
  mutating func push(_ l: Line) {
    self[count] = l
    if isFull { start = (start + 1) % slots.count; trimmed += 1 } else { count += 1 }
  }
  /// Nur bei vollem Ring: Die oberste Zeile wird zur untersten
  mutating func recycle() -> Line { start = (start + 1) % slots.count; trimmed += 1; return self[count - 1]! }
  /// Der Platz behält die Zeile: Beim Umordnen auf schmalere Breite wird sie noch gelesen
  mutating func pop() { count -= 1 }
  mutating func remove(_ i: Int) {
    if i >= count { return }
    for k in i..<(count - 1) { self[k] = self[k + 1] }
    count -= 1; self[count] = nil
  }
  mutating func insert(_ i: Int, _ l: Line) {
    let full = isFull // dann fällt die oberste Zeile hinaus
    var k = count - 1
    while k >= i { self[k + 1] = self[k]; k -= 1 }
    self[i] = l
    if full { start = (start + 1) % slots.count; trimmed += 1 } else { count += 1 }
  }
  mutating func trimStart(_ n: Int) {
    let n = Swift.min(n, count)
    for i in 0..<n { self[i] = nil }
    start = (start + n) % slots.count; count -= n; trimmed += n
  }
  /// Verschiebt `n` Zeilen ab `from` um eine nach oben oder unten
  mutating func shift(_ from: Int, _ n: Int, up: Bool) {
    if n <= 0 { return }
    if up { for i in 0..<n { self[from + i - 1] = self[from + i] } } else { var i = n - 1; while i >= 0 { self[from + i + 1] = self[from + i]; i -= 1 } }
  }
}
