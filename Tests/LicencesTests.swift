import Foundation
import Testing
@testable import Werkbank

/// Was ausgeliefert wird, muss mit seinem Lizenztext auf der Lizenzseite stehen: Schriften, das Terminal aus seinem eigenen Paketbündel und jedes Rust-Paket des Kerns.
struct LicencesTests {
  private let fonts = LicencesScreen.readFonts(), crates = LicencesScreen.readCrates()

  @Test func fontsAndTerminalAreListed() {
    #expect(Dictionary(fonts.map { ($0.name, $0.licence) }, uniquingKeysWith: { a, _ in a }) == ["Cascadia Mono": "OFL-1.1", "D-DIN": "OFL-1.1", "Noto Sans Symbols": "OFL-1.1", "xterm.js": "MIT"])
  }
  /// Legt ein Bündel in der App einen Lizenztext dazu, den die Seite nicht kennt, fällt es hier auf. Unter `Texte` stehen die Wörter der App.
  @Test func everyLicenceFileOfTheBundlesIsShown() throws {
    let shown = Set((fonts + crates).map(\.url.lastPathComponent)), all = try #require(FileManager.default.enumerator(at: Bundle.main.bundleURL, includingPropertiesForKeys: nil))
    let files = all.compactMap { $0 as? URL }.filter { u in u.pathExtension == "txt" && !u.path.contains("/PlugIns/") && !u.path.contains("/Texte/") }.map(\.lastPathComponent)
    #expect(files.count > 50)
    for f in Set(files) { #expect(shown.contains(f), "fehlt auf der Seite: \(f)") }
  }
  @Test func coreListsItsCrates() throws {
    let list = try String(contentsOf: #require(Bundle.main.resourceURL).appending(path: "lizenzen/liste.tsv"), encoding: .utf8).split(whereSeparator: \.isNewline)
    #expect(crates.count == list.count)
    for n in ["ring", "rustls", "tokio", "h2", "uniffi", "subtle", "rust-standardbibliothek"] { #expect(crates.contains { $0.name == n }, "fehlt: \(n)") }
  }
  @Test func everyEntryHasItsText() throws {
    for e in fonts + crates { let s = try String(contentsOf: e.url, encoding: .utf8); #expect(s.count > 200, "leer: \(e.name)"); #expect(!e.licence.contains("GPL"), "\(e.name)") }
  }
}
