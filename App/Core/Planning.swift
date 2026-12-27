import Foundation
import WerkbankKern

/// Uhrzeit, Tage und Datum eines Zeitplans zwischen dem, wie sie reisen, und den Feldern des Systems. Sie gelten an der Uhr des PCs.
/// Gerechnet wird hier nichts: Wann er das nächste Mal dran ist, sagt nur `Plan.next`.
enum Planning {
  /// Immer der gregorianische Kalender, gleich welcher am Gerät eingestellt ist: Ein Datum reist als JJJJ-MM-TT. Jedes Mal neu, sonst gälte nach einer Reise noch die alte Zeitzone
  static var cal: Calendar { Calendar(identifier: .gregorian) }
  /// An einem Tag, an dem keine Stunde fehlt: Sonst ließe sich 02:30 im März nicht einstellen
  static func clock(_ s: String) -> Date? {
    let p = s.split(separator: ":").compactMap { Int($0) }
    return p.count == 2 ? cal.date(from: DateComponents(year: 2024, month: 1, day: 1, hour: p[0], minute: p[1])) : nil
  }
  static func time(_ d: Date) -> String { let c = cal.dateComponents([.hour, .minute], from: d); return pad(c.hour!) + ":" + pad(c.minute!) }
  static func day(_ s: String) -> Date? {
    let p = s.split(separator: "-").compactMap { Int($0) }
    return p.count == 3 ? cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) : nil
  }
  static func date(_ d: Date) -> String { let c = cal.dateComponents([.year, .month, .day], from: d); return "\(c.year!)-\(pad(c.month!))-\(pad(c.day!))" }
  static func tomorrow(_ now: Date = .now) -> Date { cal.date(byAdding: .day, value: 1, to: now)! }
  private static func pad(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

  /// 1 = Montag. Der 1. Jänner 2024 war einer
  @MainActor static func weekday(_ n: Int32, short: Bool = false) -> String {
    let d = cal.date(from: DateComponents(year: 2024, month: 1, day: Int(n), hour: 12))!, l = Texts.current.locale
    return short ? d.formatted(.dateTime.weekday(.abbreviated).locale(l)).replacing(".", with: "") : d.formatted(.dateTime.weekday(.wide).locale(l))
  }
  /// „Montag bis Freitag um 06:30“
  @MainActor static func rhythm(_ p: Plan) -> String {
    let l = Texts.current.locale, time = clock(p.time)?.formatted(.dateTime.hour().minute().locale(l)) ?? p.time
    return switch p.repeat {
    case .daily: t("plan.dailyAt", ["time": time])
    case .workdays: t("plan.workdaysAt", ["time": time])
    case .weekly: t("plan.weeklyAt", ["days": p.days.sorted().map { weekday($0) }.formatted(.list(type: .and).locale(l)), "time": time])
    case .once: t("plan.onceAt", ["day": day(p.date)?.formatted(.dateTime.weekday(.abbreviated).day().month(.wide).locale(l)) ?? p.date, "time": time])
    }
  }
  /// Wann er wieder dran ist, in der Zeit dieses Geräts. Bei einem einmaligen steht das schon in der Zeile davor, außer am PC gilt eine andere Uhr.
  @MainActor static func next(_ p: Plan) -> String? {
    guard p.on else { return t("plan.off") }
    guard let n = p.next, p.repeat != .once || time(Date(ms: n)) != p.time else { return nil }
    return t("plan.next", ["when": Wording.near(n)])
  }
}
