/// Wie das Bild in der Ansicht liegt. Nur Rechnung, damit sie ohne Ansicht prüfbar ist.
public enum Sheet {
  /// So viele Zeichen passen hinein. Unter 20 mal 5 zeichnet kein Programm mehr etwas Brauchbares; dann rollt das Bild eben.
  public static func fit(width: Double, height: Double, cellWidth: Double, cellHeight: Double) -> SizeRule.Size {
    .init(min(500, max(20, Int(width / cellWidth + 0.001))), min(300, max(5, Int(height / cellHeight + 0.001))))
  }

  /// Wie weit das Bild in Ruhe nach oben gerollt ist. Passt der Bildschirm nicht ganz in die Fläche (Tastatur eben aufgegangen,
  /// Freigabeleiste, Suche), bleibt unten sichtbar, was zählt: Leere Zeilen unter der Schreibmarke dürfen verdeckt sein.
  public static func home(base: Int, rows: Int, blank: Int, cellHeight: Double, height: Double) -> Double {
    Double(base) * cellHeight + max(0, Double(rows - blank) * cellHeight - height)
  }

  /// Schriftgröße, mit der ein fremdes Bild in die Breite passt, mit `rows` auch in die Höhe; höchstens die eigene. Gerechnet in
  /// ganzen Bildpunkten je Zelle, weil die Zelle darauf gerundet wird.
  public static func shrink(cols: Int, rows: Int?, width: Double, height: Double, scale: Double, advance: Double, line: Double, most: Double) -> Double {
    let w = max(1, (width * scale / Double(cols)).rounded(.down)) / scale / advance
    let h = rows.map { max(1, (height * scale / Double($0)).rounded(.down)) / scale / line } ?? most
    return max(1, min(most, w, h))
  }
}
