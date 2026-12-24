import Foundation
import Testing
@testable import Werkbank

struct MarkupTests {
  private func text(_ p: Piece) -> String { switch p.kind { case .text(let s), .heading(_, let s): String(s.characters); case .code(let c, _): c; case .table: "tabelle"; case .rule: "linie" } }

  @Test func listsKeepNumbersAndDepth() {
    let p = Markup.pieces("Vorher\n\n1. eins\n2. zwei\n   - innen\n\nNachher")
    #expect(p.map(text) == ["Vorher", "eins", "zwei", "innen", "Nachher"])
    #expect(p.map(\.marker) == [nil, "1.", "2.", "•", nil]); #expect(p.map(\.depth) == [0, 1, 1, 2, 0])
  }
  @Test func secondParagraphOfAnItemHasNoMarker() { #expect(Markup.pieces("- a\n\n  b").map(\.marker) == ["•", nil]) }
  @Test func tableWithHeadAndEmptyCells() {
    guard case .table(let t)? = Markup.pieces("| Fall | Vorher |\n|---|--:|\n| a | 1 |\n| | 2 |").first?.kind else { Issue.record("keine Tabelle"); return }
    #expect(t.head.map { String($0.characters) } == ["Fall", "Vorher"]); #expect(t.trailing == [false, true]); #expect(t.rows.count == 2)
    #expect(t.rows[0].map { String($0.characters) } == ["a", "1"]); #expect(t.rows[1].last.map { String($0.characters) } == "2")
  }
  @Test func codeKeepsLinesAndSpaces() {
    let p = Markup.pieces("```swift\nlet a = 1\n\n  b\n```")
    #expect(p.count == 1); #expect(p[0].kind == .code("let a = 1\n\n  b", language: "swift"))
  }
  @Test func lineBreaksStay() { #expect(Markup.pieces("eins\nzwei").map(text) == ["eins\nzwei"]) }
  @Test func onlyWebLinksWork() {
    func links(_ s: String) -> [URL] { Markup.pieces(s).flatMap { p -> [URL] in if case .text(let a) = p.kind { return a.runs.compactMap(\.link) } else { return [] } } }
    #expect(links("[a](https://example.org)").count == 1)
    for bad in ["[a](javascript:alert(1))", "[a](file:///etc/passwd)", "[a](werkbank://koppeln/x)", "[a](tel:123)"] { #expect(links(bad).isEmpty, "\(bad)") }
  }
  @Test func picturesAreNotLoaded() { let p = Markup.pieces("![Plan](https://example.org/a.png)"); for x in p { if case .text(let a) = x.kind { #expect(a.runs.allSatisfy { $0.imageURL == nil }) } } }
  @Test func hugeTextComesPlainInParts() { let p = Markup.pieces(String(repeating: "zeile\n", count: 10_000)); #expect(p.count > 100); #expect(p.allSatisfy { if case .text = $0.kind { true } else { false } }) }
  @Test func nothingBreaksIt() { for s in ["", "|", "```", "***", "> ", "[](", "- \n- ", "\u{0}", "| a |\n|---|", "#"] { _ = Markup.pieces(s) } }
}

struct PathTests {
  @Test @MainActor func everyGlyphStaysInsideItsGrid() { for g in Glyph.allCases { let b = g.path.boundingRect; #expect(!g.path.isEmpty, "\(g)"); #expect(b.minX >= 0 && b.minY >= 0 && b.maxX <= 16.01 && b.maxY <= 16.01, "\(g) \(b)") } }
  @Test func arcsMeetTheirEnd() { let p = PathReader.path("M8 2a6 6 0 1 0 0 12A6 6 0 0 0 8 2Z"); let b = p.boundingRect; #expect(abs(b.width - 12) < 0.02 && abs(b.height - 12) < 0.02) }
  @Test func compactNumbersAndFlags() { #expect(PathReader.path("M1.5.5L-2-3").boundingRect.minY == -3); #expect(!PathReader.path("M0 0a1 1 0 012 0").isEmpty) }
}

struct CsvTests {
  @Test func guessesTheSeparator() { #expect(Csv("a;b,c\n1;2,5\n").rows == [["1", "2,5"]]); #expect(Csv("a,b\n1,2").head == ["a", "b"]); #expect(Csv("a\tb\r\n1\t2\r\n").rows == [["1", "2"]]) }
  @Test func quotesMayHoldSeparatorsAndBreaks() { let c = Csv("n;t\n1;\"a;b\nc \"\"d\"\"\"\n"); #expect(c.rows == [["1", "a;b\nc \"d\""]]) }
  @Test func numbersStandRight() { #expect(Csv("Name;Betrag\nA;1.200,50\nB;-3").numeric == [false, true]) }
  @Test func emptyAndRagged() { #expect(Csv("").head.isEmpty); let c = Csv("\u{FEFF}a;b\n1\n\n2;3;4"); #expect(c.head == ["a", "b"]); #expect(c.rows == [["1"], ["2", "3", "4"]]); #expect(c.widths.count == 3) }
}
