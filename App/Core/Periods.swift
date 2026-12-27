import Foundation

/// Zeiträume des Verbrauchs, wie `werkbank/src/shared/verbrauch.ts`, in der Zeitzone dessen, der hinsieht. Zeiten sind Millisekunden, wie überall im Kern.
enum Period: String, CaseIterable, Sendable {
  case hour = "usage.stunde", today = "usage.heute", yesterday = "usage.gestern", week = "usage.woche", days7 = "usage.tage7", month = "usage.monat", days30 = "usage.tage30", all = "usage.gesamt", free = "usage.frei"

  /// Anfang und Ende. since = älteste gezählte Antwort; free = zwei Tage, beide zählen ganz
  func range(now: Date, since: Int64 = 0, free: (Date, Date)? = nil, _ cal: Calendar = .current) -> (from: Int64, to: Int64) {
    let d = cal.startOfDay(for: now)
    func span(_ a: Date, _ b: Date) -> (from: Int64, to: Int64) { (a.ms, b.ms) }
    switch self {
    case .hour: let h = cal.dateInterval(of: .hour, for: now)!; return span(h.start, h.end)
    case .today: return span(d, cal.day(d, 1))
    case .yesterday: return span(cal.day(d, -1), d)
    case .week: let m = cal.day(d, -cal.sinceMonday(d)); return span(m, cal.day(m, 7))
    case .days7: return span(cal.day(d, -6), cal.day(d, 1))
    case .days30: return span(cal.day(d, -29), cal.day(d, 1))
    case .month: let m = cal.dateInterval(of: .month, for: now)!; return span(m.start, m.end)
    case .all: return span(since > 0 ? cal.startOfDay(for: Date(ms: since)) : d, cal.day(d, 1))
    case .free: let (a, b) = free ?? (now, now); return span(cal.startOfDay(for: min(a, b)), cal.day(cal.startOfDay(for: max(a, b)), 1))
    }
  }
}

enum Step: String, CaseIterable, Sendable {
  case hour = "usage.stepStunde", day = "usage.stepTag", week = "usage.stepWoche", month = "usage.stepMonat"
  /// Mehr Grenzen beantwortet kein PC
  static let most = 400

  private func next(_ t: Date, _ cal: Calendar) -> Date {
    let d = cal.startOfDay(for: t)
    switch self {
    case .hour: return cal.dateInterval(of: .hour, for: t)!.end
    case .day: return cal.day(d, 1)
    case .week: return cal.day(d, 7 - cal.sinceMonday(d))
    case .month: return cal.dateInterval(of: .month, for: t)!.end
    }
  }
  /// Grenzen der Abschnitte. Der erste und der letzte können kürzer sein. nil = zu viele
  func edges(_ from: Int64, _ to: Int64, most: Int = Step.most, _ cal: Calendar = .current) -> [Int64]? {
    var out = [from], t = next(Date(ms: from), cal)
    while t.ms < to { out.append(t.ms); if out.count >= most { return nil }; t = next(t, cal) }
    return out + [to]
  }
}

/// Glatte Marken: 1, 2 oder 5 mal eine Zehnerpotenz, zwei bis vier Stück über der Null
func ticks(_ max: Int64) -> [Int64] {
  guard max > 0 else { return [0, 1] }
  let raw = Double(max) / 3, p = pow(10, floor(log10(raw))), s = Swift.max(1, [1, 2, 5, 10].map { $0 * p }.first { $0 >= raw }!)
  return (0...Int(ceil(Double(max) / s - 1e-9))).map { Int64(Double($0) * s) }
}

extension Date {
  init(ms: Int64) { self.init(timeIntervalSince1970: Double(ms) / 1000) }
  var ms: Int64 { Int64((timeIntervalSince1970 * 1000).rounded()) }
}
private extension Calendar {
  func day(_ d: Date, _ n: Int) -> Date { startOfDay(for: date(byAdding: .day, value: n, to: d)!) }
  /// Montag = 0, gleich mit welchem Tag die Woche am Gerät beginnt
  func sinceMonday(_ d: Date) -> Int { (component(.weekday, from: d) + 5) % 7 }
}
