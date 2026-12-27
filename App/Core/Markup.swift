import SwiftUI
import WerkbankKern

/// Setzt Markdown aus Verläufen und Dokumenten. Zerlegt wird mit Apples eigenem Leser (CommonMark mit Tabellen); hier wird daraus eine flache Folge
/// von Stücken, die eine lange Liste einzeln laden kann. Der Text ist fremder Inhalt: Bilder werden nicht nachgeladen, Links gelten nur mit http und https.
struct Piece: Identifiable, Equatable, Sendable {
  enum Kind: Equatable, Sendable {
    case text(AttributedString), heading(Int, AttributedString), code(String, language: String?), table(Table), rule
  }
  struct Table: Equatable, Sendable { var head: [AttributedString], rows: [[AttributedString]], trailing: [Bool] }
  let id: Int
  var kind: Kind
  /// Einrückung in Listen, 0 = keine
  var depth = 0
  /// Punkt oder Nummer, nur am ersten Stück eines Listenpunkts
  var marker: String?
  var quote = 0
  /// Was darin zu lesen ist, eine Tabelle Zeile für Zeile
  var plain: String {
    switch kind {
    case .text(let s), .heading(_, let s): String(s.characters)
    case .code(let s, _): s
    case .table(let t): ([t.head] + t.rows).map { $0.map { String($0.characters) }.joined(separator: " ") }.joined(separator: "\n")
    case .rule: ""
    }
  }
}

enum Markup {
  /// Darüber lohnt das Setzen nicht mehr, der Text kommt dann, wie er ist
  static let tooLong = 30_000

  static func pieces(_ source: String) -> [Piece] {
    guard source.count <= tooLong else { return plain(source) }
    let options = AttributedString.MarkdownParsingOptions(allowsExtendedAttributes: false, interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
    guard let all = try? AttributedString(markdown: source, options: options) else { return plain(source) }
    var out: [Piece] = [], table: (id: Int, value: Piece.Table, quote: Int)?, lastItem: Int?
    func flush() { if let t = table { out.append(Piece(id: out.count, kind: .table(t.value), quote: t.quote)); table = nil } }

    for (intent, range) in all.runs[\.presentationIntent] {
      let parts = intent?.components ?? []
      var text = clean(AttributedString(all[range]))
      var quote = 0, depth = 0, item: (id: Int, ordinal: Int)?, ordered = false, heading: Int?, code: String??, rule = false, tab: (id: Int, trailing: [Bool])?, row: Int?, column = 0
      for c in parts { // Von innen nach außen
        switch c.kind {
        case .header(let n): heading = n
        case .codeBlock(let hint): code = .some(hint)
        case .thematicBreak: rule = true
        case .blockQuote: quote += 1
        case .listItem(let n): if item == nil { item = (c.identity, n) }
        case .orderedList: if depth == 0 { ordered = true }; depth += 1
        case .unorderedList: depth += 1
        case .table(let columns): tab = (c.identity, columns.map { $0.alignment == .right })
        case .tableHeaderRow: row = 0
        case .tableRow(let n): row = n
        case .tableCell(let n): column = n
        default: break
        }
      }
      if let tab, let row {
        if table?.id != tab.id { flush(); table = (tab.id, .init(head: [], rows: [], trailing: tab.trailing), quote) }
        func put(_ line: inout [AttributedString]) { while line.count <= column { line.append(AttributedString()) }; line[column].append(text) }
        if row == 0 { put(&table!.value.head) } else { while table!.value.rows.count < row { table!.value.rows.append([]) }; put(&table!.value.rows[row - 1]) }
        continue
      }
      flush()
      let kind: Piece.Kind
      if rule { kind = .rule }
      else if let code { var s = String(all[range].characters); if s.hasSuffix("\n") { s.removeLast() }; kind = .code(s, language: code?.nonEmpty) }
      else if let heading { kind = .heading(heading, text) }
      else { trim(&text); if text.characters.isEmpty { continue }; kind = .text(text) }
      let first = item != nil && item!.id != lastItem
      if let item { lastItem = item.id }
      out.append(Piece(id: out.count, kind: kind, depth: depth, marker: first ? (ordered ? "\(item!.ordinal)." : "•") : nil, quote: quote))
    }
    flush()
    return out.isEmpty && !source.isEmpty ? plain(source) : out
  }

  /// Reiner Text in Stücken von höchstens 60 Zeilen, damit auch ein Protokoll mit zehntausend Zeilen rollt
  static func plain(_ source: String) -> [Piece] {
    let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
    return stride(from: 0, to: max(1, lines.count), by: 60).enumerated().map { i, a in
      Piece(id: i, kind: .text(AttributedString(lines[a..<min(a + 60, lines.count)].joined(separator: "\n"))))
    }
  }

  private static func clean(_ s: AttributedString) -> AttributedString {
    var out = AttributedString()
    for run in s.runs {
      var part = AttributedString(s[run.range])
      part.presentationIntent = nil; part.imageURL = nil; part.alternateDescription = nil
      if let inline = run.inlinePresentationIntent {
        // Ein Zeilenende im Text ist auch am Desktop eines
        if inline.contains(.softBreak) || inline.contains(.lineBreak) { out.append(AttributedString("\n")); continue }
        if inline.contains(.code) { part.isInlineCode = true }
      }
      if let url = run.link { if ["http", "https"].contains(url.scheme?.lowercased() ?? "") { part.underlineStyle = .single } else { part.link = nil } }
      out.append(part)
    }
    return out
  }
  private static func trim(_ s: inout AttributedString) {
    while let c = s.characters.last, c.isNewline { s.characters.removeLast() }
    while let c = s.characters.first, c.isNewline { s.characters.removeFirst() }
  }
}

/// Merkt sich, was Code war: Schrift und Grund bekommt er erst in der Ansicht, passend zu Thema und Schriftgröße
enum InlineCode: AttributedStringKey { typealias Value = Bool; static let name = "werkbank.code" }
extension AttributedString {
  var isInlineCode: Bool? { get { self[InlineCode.self] } set { self[InlineCode.self] = newValue } }
  /// Für die Anzeige: Code in der Terminalschrift auf leisem Grund
  @MainActor func styled(_ style: Font.TextStyle = .body, size: CGFloat = 16) -> AttributedString {
    var s = self
    for run in s.runs where run[InlineCode.self] == true {
      s[run.range].font = .mono(size * 0.86, style); s[run.range].backgroundColor = .tisch3; s[run.range].inlinePresentationIntent = nil
    }
    for run in s.runs where run.link != nil { s[run.range].foregroundColor = .gruen }
    return s.whole
  }
  /// Passt ein Pfad oder eine Adresse nicht in die Zeile, trennt iOS wie bei einem deutschen Wort und setzt einen Bindestrich, der nicht dazugehört: „C:\Pro-jects“.
  /// Als etwas, das keine Sprache ist (`zxx`), bricht es ohne Strich um. Das gilt nur für den ganzen Absatz, ein einzelnes Stück darin beachtet iOS nicht. Der Text bleibt unverändert, auch beim Kopieren.
  var whole: AttributedString {
    let long = 12
    guard String(characters).split(whereSeparator: \.isWhitespace).contains(where: { $0.count > long && $0.contains { "\\/_@".contains($0) } }) || runs.contains(where: { $0[InlineCode.self] == true && characters[$0.range].count > long }) else { return self }
    var s = self; s.languageIdentifier = "zxx"; return s
  }
}

// MARK: Gesuchtes

extension String {
  /// Was davon in diesen Texten anzustreichen ist: Steht es irgendwo genau so da, nur das. Sonst jedes Wort, wo immer es steht.
  func sought(in texts: [String]) -> [String] {
    let whole = split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return whole.contains(" ") && texts.contains { $0.holds(whole) != nil } ? [whole] : sought
  }
  /// Groß und Klein und Akzente zählen nicht
  func holds(_ s: String) -> Range<String.Index>? { range(of: s, options: [.caseInsensitive, .diacriticInsensitive]) }
  /// Die gesuchten Wörter, jedes einmal. Einzelne Buchstaben strichen die halbe Seite an und zählen darum nur, wenn sonst nichts da ist
  var sought: [String] {
    let all = split(whereSeparator: \.isWhitespace).map(String.init), long = all.filter { $0.count > 1 }
    return (long.isEmpty ? all : long).reduce(into: []) { l, w in if !l.contains(where: { $0.caseInsensitiveCompare(w) == .orderedSame }) { l.append(w) } }
  }
}
extension AttributedString {
  /// Streicht jedes Vorkommen an, Groß und Klein und Akzente zählen nicht. Gelb kommt nicht in Frage, das heißt „braucht dich“; `strong` ist für eine Stelle, die man auf einer ganzen Seite finden soll.
  func marked(_ words: [String], strong: Bool = false, on back: Color = .gruenHell) -> AttributedString {
    guard !words.isEmpty else { return self }
    var s = self
    for w in words {
      var from = startIndex
      while from < endIndex, let r = self[from...].range(of: w, options: [.caseInsensitive, .diacriticInsensitive]), !r.isEmpty {
        if strong { s[r].backgroundColor = .gruen; s[r].foregroundColor = .aufGruen } else { s[r].backgroundColor = back; s[r].font = .body.weight(.semibold) }
        from = r.upperBound
      }
    }
    return s
  }
}
