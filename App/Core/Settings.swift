import SwiftUI
import WerkbankKern

/// Was dieses Gerät sich merkt. Nichts davon ist geheim; Schlüssel liegen in `SecureKeys`.
@MainActor @Observable final class Settings {
  enum Theme: String, CaseIterable { case auto, day, night; var scheme: ColorScheme? { switch self { case .auto: nil; case .day: .light; case .night: .dark } } }
  /// Nach so vielen Sekunden Abwesenheit wird gesperrt; -1 = nie
  static let lockSteps = [0, 60, 300, 3600]

  @ObservationIgnored private let d: UserDefaults
  var theme: Theme { didSet { d.set(theme.rawValue, forKey: "theme") } }
  var language: String? { didSet { d.set(language, forKey: "language"); Texts.current = Texts(Lang.pick(language)) } }
  var termFont: Double { didSet { d.set(termFont, forKey: "termFont") } }
  var speakTerm: Bool { didSet { d.set(speakTerm, forKey: "speakTerm") } }
  var notify: Bool { didSet { d.set(notify, forKey: "notify") } }
  /// Titel der Sitzung auch am Sperrbildschirm
  var notifyNames: Bool { didSet { d.set(notifyNames, forKey: "notifyNames") } }
  /// nil = noch nicht entschieden: Die Sperre geht an, sobald eine Verbindung „Arbeiten“ erlaubt
  var lock: Bool? { didSet { d.set(lock, forKey: "lock") } }
  var lockAfter: Int { didSet { d.set(lockAfter, forKey: "lockAfter") } }
  var saveData: Bool { didSet { d.set(saveData, forKey: "saveData") } }

  init(_ d: UserDefaults = .standard) {
    self.d = d
    theme = Theme(rawValue: d.string(forKey: "theme") ?? "") ?? .auto
    language = d.string(forKey: "language")
    termFont = d.object(forKey: "termFont") as? Double ?? 13
    speakTerm = d.bool(forKey: "speakTerm"); notify = d.bool(forKey: "notify"); notifyNames = d.object(forKey: "notifyNames") as? Bool ?? false
    lock = d.object(forKey: "lock") as? Bool
    lockAfter = d.object(forKey: "lockAfter") as? Int ?? 60
    saveData = d.bool(forKey: "saveData")
    Texts.current = Texts(Lang.pick(language))
  }
}
