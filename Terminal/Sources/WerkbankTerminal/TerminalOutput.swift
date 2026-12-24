import Foundation

/// Was aus dem Terminal herauskommt. Die App reicht es an `Term` im Kern weiter.
/// Alles kommt auf dem Hauptfaden und in der Reihenfolge, in der es ankommen muss.
@MainActor public protocol TerminalOutput: AnyObject {
  /// Tasten, Text und Antworten des Terminals; immer gültiges UTF-8
  func write(_ text: String)
  /// Die Antwort auf eine offene Frage. Kehrt zurück, sobald sie am PC ausgeführt ist und das neue Bild hier steht, mit `false`, wenn sie nicht oder vielleicht nicht ankam.
  /// Geht höchstens einmal hinaus und wird nie nachgereicht. Bis dahin schreibt von Hand niemand mehr. Nach `false` muss ein `caughtUp` folgen, vorher zählt keine weitere Antwort.
  func answer(_ text: String) async -> Bool
  /// Eingefügter Text, schon gesäubert: Zeilenende `\r`, keine Steuerzeichen. `bracketed`: Das Programm verlangt Einfügeklammern.
  func paste(_ text: String, bracketed: Bool)
  /// So viele Zeilen davon führte das Programm beim Einfügen sofort aus; 0, wenn es sie in der Eingabe hält. Kommt nur für Text mit Umbruch. Was danach getippt wird, wartet so lange.
  func runsAtOnce(_ text: String) async -> Int
  /// Mindestens eine Zeile liefe sofort los: Darf der Text trotzdem hinein? Das fragt die App den Menschen. Bis dahin geht nichts Getipptes hinaus.
  func mayPaste(_ text: String, runs: Int) async -> Bool
  /// Wunschgröße dieses Geräts. Kommt auch, während jemand anderes bestimmt, und nie zweimal hintereinander gleich.
  func resize(cols: Int, rows: Int)
  /// Hier soll ab jetzt die Größe bestimmt werden, ohne dass jemand etwas getippt hat
  func takeSize()
  /// Ein Link wurde angetippt. Er stammt aus fremder Ausgabe; ob und womit er aufgeht, entscheidet die App.
  func open(link: String)
  /// Bilder oder Dateien aus Zwischenablage und Ziehen. Die App lädt sie hoch und setzt den Pfad mit `TerminalModel.insert` ein.
  func attach(_ items: [NSItemProvider])
  /// Zwei Finger haben die Schrift verstellt; die App merkt sich den Wert
  func fontSizeChanged(_ points: Double)
}

public extension TerminalOutput {
  func paste(_ text: String, bracketed: Bool) { write(bracketed ? "\u{1b}[200~\(text)\u{1b}[201~" : text) }
  func runsAtOnce(_ text: String) async -> Int { 0 }
  func mayPaste(_ text: String, runs: Int) async -> Bool { true }
}
