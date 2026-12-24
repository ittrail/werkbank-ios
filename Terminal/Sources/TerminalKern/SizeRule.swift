/// Wer die Größe bestimmt. Eigene Größe: sofort einpassen und melden. Bestimmt sie jemand anderes, gilt sein Bild; der eigene Wunsch
/// geht trotzdem hinaus, damit er beim Übernehmen gleich stimmt, aber jeder nur einmal, denn auf jeden kommt eine Antwort.
public struct SizeRule: Sendable, Equatable {
  public struct Size: Sendable, Equatable {
    public var cols: Int, rows: Int
    public init(_ cols: Int, _ rows: Int) { self.cols = cols; self.rows = rows }
  }
  public private(set) var by: String?
  private var fit: Size?, told: Size?
  public init() {}

  /// Ergebnis: Größe, auf die das Terminal hier springt, und Größe, die gemeldet wird
  public struct Step: Equatable, Sendable { public var apply: Size?, tell: Size? }

  /// In die Ansicht passen jetzt so viele Zeichen
  public mutating func fits(_ s: Size) -> Step {
    fit = s
    let new = told != s
    told = s
    return Step(apply: by == nil ? s : nil, tell: new ? s : nil)
  }
  /// Der Rechner meldet die Größe
  public mutating func size(_ s: Size, mine: Bool, by name: String) -> Step {
    if !mine { by = name; return Step(apply: s) }
    let was = by
    by = nil
    // Ohne Ansicht gilt, was gemeldet wurde; mit Ansicht zählt, was hineinpasst
    guard let fit else { return Step(apply: s) }
    if was == nil { return Step() }
    told = fit
    return Step(apply: fit, tell: fit == s ? nil : fit)
  }
}
