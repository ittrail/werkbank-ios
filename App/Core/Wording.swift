import SwiftUI
import WerkbankKern

/// Zeiten, Größen und Zustände in Worten. Grenzen und Formen wie `renderer/format.ts`.
/// 0 heißt am PC „weiß ich nicht“, etwa bei einem angelegten Projekt ohne Sitzung. Dann steht nichts da statt 1970.
@MainActor enum Wording {
  static func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }
  /// Alter in einer Zeile: „jetzt“, „12 min“, „3 h“, „gestern“, „Montag“, „13. Dez.“
  static func ago(_ ms: Int64, now: Date = .now) -> String {
    guard ms > 0 else { return "" }
    let d = date(ms), s = now.timeIntervalSince(d), cal = Calendar.current
    if s < 60 { return t("time.now") }
    if s < 3600 { return t("time.minutes", ["n": Int(s / 60)]) }
    if cal.isDate(d, inSameDayAs: now) { return t("time.hours", ["n": Int(s / 3600)]) }
    let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: now)).day ?? 0
    if days == 1 { return t("time.yesterday") }
    if days < 7 { return d.formatted(.dateTime.weekday(.wide).locale(Texts.current.locale)) }
    let near = cal.isDate(d, equalTo: now, toGranularity: .year)
    return d.formatted(near ? .dateTime.day().month(.abbreviated).locale(Texts.current.locale) : .dateTime.day().month(.abbreviated).year().locale(Texts.current.locale))
  }
  /// Dasselbe zum Vorlesen: „vor 4 Minuten“
  static func agoSpoken(_ ms: Int64) -> String { ms <= 0 ? "" : date(ms).formatted(.relative(presentation: .named, unitsStyle: .wide).locale(Texts.current.locale)) }
  static func when(_ ms: Int64) -> String { ms <= 0 ? "" : date(ms).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute().locale(Texts.current.locale)) }
  static func clock(_ ms: Int64) -> String {
    let d = date(ms), style = Date.FormatStyle.dateTime.hour().minute().locale(Texts.current.locale)
    return Calendar.current.isDateInToday(d) ? d.formatted(style) : "\(ago(ms)), \(d.formatted(style))"
  }
  enum Bucket: Int, CaseIterable { case today, yesterday, week, month, older
    @MainActor var title: String { t(["time.groupToday", "time.groupYesterday", "time.groupWeek", "time.groupMonth", "time.groupOlder"][rawValue]) }
  }
  static func bucket(_ ms: Int64, now: Date = .now) -> Bucket {
    let cal = Calendar.current, days = cal.dateComponents([.day], from: cal.startOfDay(for: date(ms)), to: cal.startOfDay(for: now)).day ?? 0
    return days <= 0 ? .today : days == 1 ? .yesterday : days < 7 ? .week : days < 30 ? .month : .older
  }
  static func bytes(_ n: UInt64) -> String { Int64(clamping: n).formatted(.byteCount(style: .file).locale(Texts.current.locale)) }
  static func length(_ s: Double) -> String {
    let n = Int(s.rounded(.down)), h = n / 3600, m = n / 60 % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, n % 60) : String(format: "%d:%02d", m, n % 60)
  }
  /// Wie lange etwas gedauert hat: „41 s“, „5 min“, „1 h 12 min“
  static func span(_ ms: Int64) -> String {
    let s = Int(max(0, (Double(ms) / 1000).rounded())), m = s / 60
    if s < 60 { return t("session.seconds", ["n": s]) }
    if m < 60 { return t("time.minutes", ["n": m]) }
    return [t("time.hours", ["n": m / 60]), m % 60 > 0 ? t("time.minutes", ["n": m % 60]) : ""].filter { !$0.isEmpty }.joined(separator: " ")
  }
  static func state(_ s: AgentStatus) -> String { switch s { case .running: t("session.agentRuns"); case .done: t("session.agentDone"); case .stopped: t("session.agentStopped") } }
  static func state(_ s: Session) -> String {
    switch s.state {
    case .done: t("common.statusDone"); case .waitingPermission: t("common.waitingPermission"); case .waitingDialog: t("common.waitingDialog"); case .waitingAnswer: t("common.waitingAnswer")
    case .starting: t("common.statusStarting"); case .busy: t("common.statusBusy"); case .shell: t("common.statusShell"); case .ready: t("common.statusReady"); case .readyElsewhere: t("common.statusReadyElsewhere"); case .parked: t("common.statusParked")
    case .atLimit: t("common.statusLimit", ["when": near(s.limit?.resets ?? 0)]); case .limitOver: t("common.statusLimitOver"); case .goesOn: t("common.statusGoesOn", ["when": near(s.limit?.again ?? 0)])
    }
  }
  /// Eine Zeile als ganzer Satz für VoiceOver
  static func spoken(_ s: Session, project: String?) -> String { [s.title, project, state(s), agoSpoken(s.lastActivity)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ") }
  /// Zweite Zeile in einer Liste. Fragt oder startet sie oder steht sie am Limit, steht das da: Hat es am PC schon jemand gesehen, ist sie sonst nirgends mehr zu erkennen. Der letzte Prompt sagt dann weniger.
  static func line(_ s: Session) -> String {
    switch s.state { case .waitingPermission, .waitingDialog, .waitingAnswer, .starting, .shell, .atLimit, .limitOver, .goesOn: state(s); default: s.lastPrompt.nonEmpty ?? state(s) }
  }
  static func kind(_ k: AssetKind) -> Glyph { switch k { case .image, .model: .assets; case .video: .video; case .audio: .sound; case .html: .sitebin; default: .doc } }
}

extension Session {
  /// Claude fragt etwas, das man mit einer Ziffer oder Enter beantwortet. Beim Starten gehört dazu die Frage, ob es dem Ordner trauen darf;
  /// davon weiß der Stand noch nichts, darum liegen die Tasten schon bereit.
  var wantsKeys: Bool { state == .waitingPermission || state == .waitingDialog || state == .starting }
  /// Wartet auf einen Menschen, auch wenn es schon einer gesehen hat
  var asks: Bool { state == .waitingPermission || state == .waitingDialog || state == .waitingAnswer }
  var look: AgentSign.Look {
    if attention != nil || asks { return .needs }
    switch state { case .busy, .starting, .shell: return .busy; case .parked: return .parked
    // Am Limit kann sie offen sein oder geparkt
    case .atLimit, .limitOver, .goesOn: return live == nil ? .parked : .ready
    default: return .ready }
  }
}
extension String { var nonEmpty: String? { isEmpty ? nil : self } }
