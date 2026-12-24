import Foundation
import Testing
@testable import Werkbank

/// Jeder Text gibt es in beiden Sprachen, mit denselben Platzhaltern
struct TextsTests {
  let de = Texts(.de, system: ["de-AT"]), en = Texts(.en, system: ["en-GB"])

  @Test func bothLanguagesHoldTheSameKeys() { #expect(de.keys.count > 500); #expect(de.keys.symmetricDifference(en.keys) == []) }
  @Test func placeholdersMatch() {
    func holes(_ e: Texts.Entry?) -> Set<String> {
      let all: [String] = switch e { case .plain(let s): [s]; case .plural(let p): [p["other"] ?? ""]; case nil: [] }
      return Set(all.flatMap { $0.matches(of: /\{(\w+)\}/).map { String($0.1) } })
    }
    for k in de.keys { #expect(holes(de.entry(k)) == holes(en.entry(k)), "\(k)") }
  }
  @Test func pluralAndNumbers() {
    #expect(de.text("common.sessions", ["n": 1]) == "1 Sitzung")
    #expect(de.text("common.sessions", ["n": 3000]) == "3000 Sitzungen" || de.text("common.sessions", ["n": 3000]).contains("000 Sitzungen"))
    // Aus dem Kern kommen Zahlen als Ziffernfolge
    #expect(en.text("common.sessions", ["n": "1"]) == "1 session")
  }
  @Test func foreignBracesStayText() { #expect(de.text("app.plain", ["text": "C:\\{x}\\{n}"]) == "C:\\{x}\\{n}") }
  @Test func picksTheFirstKnownLanguage() {
    #expect(Lang.pick(nil, system: ["fr-FR", "de-CH"]) == .de); #expect(Lang.pick(nil, system: ["fr-FR"]) == .en); #expect(Lang.pick("de", system: ["en-US"]) == .de); #expect(Lang.pick("xx", system: ["en-US"]) == .en)
  }
  @Test func noDashesAndNoEmojiInOwnTexts() {
    for t in [de, en] { for k in t.keys where k.hasPrefix("app.") {
      let all: [String] = switch t.entry(k) { case .plain(let s): [s]; case .plural(let p): Array(p.values); case nil: [] }
      for s in all { #expect(!s.contains(" – ") && !s.contains(" — ") && !s.unicodeScalars.contains { $0.properties.isEmojiPresentation }, "\(k)") }
    } }
  }
}

struct HyphenTests {
  @Test func longWordsMayBreakWhereTheLanguageAllows() {
    let de = Locale(identifier: "de_AT"), s = "Zugangscode eintragen".hyphenated(de), parts = s.split(separator: "\u{AD}").map(String.init)
    #expect(parts.count > 2); #expect(s.replacing("\u{AD}", with: "") == "Zugangscode eintragen"); #expect(s.contains("gangs\u{AD}code"))
    #expect("PC verbinden".hyphenated(de).replacing("\u{AD}", with: "") == "PC verbinden"); #expect("Tafel".hyphenated(de) == "Tafel"); #expect("".hyphenated(de).isEmpty)
    #expect("🔧 Verbindungen".hyphenated(de).replacing("\u{AD}", with: "") == "🔧 Verbindungen", "Zeichen aus zwei Teilen verschieben nichts")
  }
}
