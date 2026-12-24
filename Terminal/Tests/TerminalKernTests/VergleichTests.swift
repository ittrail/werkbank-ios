import XCTest
@testable import TerminalKern

/// Jede Zelle, jeder Schalter und jede Antwort muss so ausfallen wie bei xterm.js mit denselben Bytes.
final class VergleichTests: XCTestCase {
  private func compare(_ dir: URL) throws {
    let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).filter { $0.pathExtension == "strom" }.sorted { $0.path < $1.path }
    XCTAssertFalse(files.isEmpty)
    var wrong = 0
    for f in files {
      let want = try String(contentsOf: f.deletingPathExtension().appendingPathExtension("abbild"), encoding: .utf8), got = abbild(try Strom(f))
      if want == got { continue }
      wrong += 1
      let a = want.split(separator: "\n"), b = got.split(separator: "\n"), i = zip(a, b).enumerated().first { $1.0 != $1.1 }?.offset ?? min(a.count, b.count)
      if wrong <= 5 { XCTFail("\(f.lastPathComponent), Zeile \(i + 1)\n  xterm: \(i < a.count ? a[i].prefix(600) : "fehlt")\n  hier:  \(i < b.count ? b[i].prefix(600) : "fehlt")") }
    }
    XCTAssertEqual(wrong, 0, "\(wrong) von \(files.count) Strömen weichen ab")
    print("\(files.count - wrong) von \(files.count) Strömen gleich")
  }
  func testVorlagen() throws { try compare(XCTUnwrap(Bundle.module.url(forResource: "Vorlagen", withExtension: nil))) }
  /// Zufällige Ströme legt `Pruefung/zufall.mjs` an; ohne den Ordner entfällt der Lauf.
  func testZufall() throws {
    guard let dir = ProcessInfo.processInfo.environment["WERKBANK_ZUFALL"] else { throw XCTSkip("WERKBANK_ZUFALL nicht gesetzt") }
    try compare(URL(fileURLWithPath: dir))
  }
}
