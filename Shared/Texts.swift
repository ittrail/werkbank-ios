import Foundation

/// Alle Texte. Dieselben Dateien und Schlüssel wie am Desktop (`shared/i18n`), Deutsch ist die Vorlage:
/// `t("bereich.schluessel", ["name": …])`, Mehrzahl über `one`/`other` und `n`.
/// Meldungen aus dem Kern kommen als Baustein (Schlüssel und Werte) und werden erst hier zu Text.
enum Lang: String, CaseIterable, Sendable {
  case de, en
  var name: String { self == .de ? "Deutsch" : "English" }
  fileprivate var fallbackLocale: String { self == .de ? "de-AT" : "en-GB" }

  /// Die gewünschte Sprache; ohne Wunsch die erste des Geräts, die es hier gibt, sonst Englisch
  static func pick(_ wish: String?, system: [String] = Locale.preferredLanguages) -> Lang {
    if let wish, let l = Lang(rawValue: wish) { return l }
    for s in system { if let l = Lang(rawValue: String(s.prefix(2)).lowercased()) { return l } }
    return .en
  }
}

struct Texts: Sendable {
  enum Entry: Sendable, Equatable { case plain(String), plural([String: String]) }
  let lang: Lang, locale: Locale
  private let table: [String: Entry]

  init(_ lang: Lang, bundle: Bundle = .main, system: [String] = Locale.preferredLanguages) {
    self.lang = lang
    // Region des Geräts behalten, wenn sie zur Sprache passt: en-US schreibt Daten anders als en-GB
    locale = Locale(identifier: system.first { $0.lowercased().hasPrefix(lang.rawValue) && $0.contains("-") } ?? lang.fallbackLocale)
    var all: [String: Entry] = [:]
    let files = bundle.url(forResource: "Texte/\(lang.rawValue)", withExtension: nil).flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
    for f in files where f.pathExtension == "json" {
      guard let data = try? Data(contentsOf: f), let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
      let area = f.deletingPathExtension().lastPathComponent
      for (k, v) in o { if let s = v as? String { all["\(area).\(k)"] = .plain(s) } else if let p = v as? [String: String] { all["\(area).\(k)"] = .plural(p) } }
    }
    table = all
  }
  var keys: Set<String> { Set(table.keys) }
  func has(_ key: String) -> Bool { table[key] != nil }
  func entry(_ key: String) -> Entry? { table[key] }

  func text(_ key: String, _ params: [String: any CustomStringConvertible & Sendable] = [:]) -> String {
    let raw: String
    switch table[key] {
    case .plain(let s): raw = s
    // Deutsch und Englisch kennen nur diese zwei Formen
    case .plural(let p): raw = p[number(params["n"]) == 1 ? "one" : "other"] ?? p["other"] ?? key
    case nil: return key
    }
    guard raw.contains("{") else { return raw }
    var out = "", rest = raw[...]
    while let a = rest.firstIndex(of: "{"), let b = rest[a...].firstIndex(of: "}") {
      out += rest[..<a]
      let name = String(rest[rest.index(after: a)..<b])
      if let v = params[name] { out += (v as? any BinaryInteger).map { format($0) } ?? v.description } else { out += rest[a...b] }
      rest = rest[rest.index(after: b)...]
    }
    return out + rest
  }
  private func number(_ v: Any?) -> Int? { (v as? any BinaryInteger).map { Int(clamping: $0) } ?? (v as? String).flatMap(Int.init) }
  private func format(_ n: any BinaryInteger) -> String { Int(clamping: n).formatted(.number.locale(locale)) }

  /// Die gerade gültigen Texte. Nur der Hauptfaden wechselt sie; danach baut sich die Oberfläche neu auf.
  @MainActor static var current = Texts(Lang.pick(nil))
}

/// Text in der eingestellten Sprache. Zahlen werden passend geschrieben.
@MainActor func t(_ key: String, _ params: [String: any CustomStringConvertible & Sendable] = [:]) -> String { Texts.current.text(key, params) }
