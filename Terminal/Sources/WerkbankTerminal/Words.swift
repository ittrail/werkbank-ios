import Foundation

/// Texte der Bedienung aus `Texte/<sprache>.json`. Die Sprache stellt die App ein, nicht das System; darum kein Katalog von Apple.
struct Words {
  let language: String
  private let table: [String: String]

  private static let all: [String: [String: String]] = Dictionary(uniqueKeysWithValues: ["de", "en"].map { l in
    guard let url = Bundle.module.url(forResource: l, withExtension: "json", subdirectory: "Texte"), let d = try? Data(contentsOf: url), let t = try? JSONDecoder().decode([String: String].self, from: d) else {
      preconditionFailure("Texte \(l) fehlen im Paket")
    }
    return (l, t)
  })
  init(_ language: String?) {
    let l = language ?? Locale.preferredLanguages.first ?? "de"
    self.language = l.hasPrefix("de") ? "de" : "en"
    table = Words.all[self.language]!
  }
  subscript(_ key: String, _ fill: [String: String] = [:]) -> String {
    guard var s = table[key] else { assertionFailure("Text \(key) fehlt"); return key }
    for (k, v) in fill { s = s.replacingOccurrences(of: "{\(k)}", with: v) }
    return s
  }
}
