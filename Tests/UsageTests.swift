import Foundation
import Testing
@testable import Werkbank

/// Dieselben Fälle wie werkbank/test/verbrauch.test.ts
struct UsageTests {
  private let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Vienna")!; c.firstWeekday = 1; return c }()
  private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))! }
  private func ms(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Int64 { at(y, m, d, h).ms }
  private func on(_ p: Period, since: Int64 = 0, _ free: (Date, Date)? = nil) -> [Int64] { let r = p.range(now: at(2026, 12, 25, 14, 20), since: since, free: free, cal); return [r.from, r.to] }

  @Test func periodsBeginAndEndWithTheLocalDay() {
    #expect(on(.hour) == [ms(2026, 12, 25, 14), ms(2026, 12, 25, 15)]); #expect(on(.today) == [ms(2026, 12, 25), ms(2026, 12, 26)]); #expect(on(.yesterday) == [ms(2026, 12, 24), ms(2026, 12, 25)])
    // Freitag: Die Woche beginnt am Montag davor, auch wenn sie am Gerät mit dem Sonntag beginnt
    #expect(on(.week) == [ms(2026, 12, 21), ms(2026, 12, 28)]); #expect(on(.month) == [ms(2026, 12, 1), ms(2027, 1, 1)])
    #expect(on(.days7) == [ms(2026, 12, 19), ms(2026, 12, 26)]); #expect(on(.days30) == [ms(2026, 11, 26), ms(2026, 12, 26)])
    #expect(on(.all, since: ms(2026, 7, 11, 9)) == [ms(2026, 7, 11), ms(2026, 12, 26)]); #expect(on(.all) == on(.today))
    // Verkehrt herum gewählt zählt trotzdem, beide Tage ganz
    #expect(on(.free, (at(2026, 12, 5, 12), at(2026, 12, 3, 12))) == [ms(2026, 12, 3), ms(2026, 12, 6)])
  }
  @Test func daysKeepTheirOwnEdgesWhenTheClocksChange() {
    let e = Step.day.edges(ms(2026, 3, 28), ms(2026, 3, 31), cal)!
    #expect(e == [ms(2026, 3, 28), ms(2026, 3, 29), ms(2026, 3, 30), ms(2026, 3, 31)]); #expect(e[2] - e[1] == 23 * 3_600_000); #expect(Step.hour.edges(ms(2026, 3, 29), ms(2026, 3, 30), cal)?.count == 24)
  }
  @Test func weeksAndMonthsAreCutAtTheEnds() {
    #expect(Step.week.edges(ms(2026, 12, 1), ms(2027, 1, 1), cal) == [ms(2026, 12, 1), ms(2026, 12, 7), ms(2026, 12, 14), ms(2026, 12, 21), ms(2026, 12, 28), ms(2027, 1, 1)])
    #expect(Step.month.edges(ms(2026, 11, 26), ms(2026, 12, 26), cal) == [ms(2026, 11, 26), ms(2026, 12, 1), ms(2026, 12, 26)])
    #expect(Step.hour.edges(ms(2026, 11, 26), ms(2026, 12, 26), cal) == nil); #expect(Step.day.edges(ms(2026, 11, 26), ms(2026, 12, 26), most: 20, cal) == nil)
  }
  @Test func ticksAreSmoothAndReachTheTop() {
    #expect(ticks(0) == [0, 1]); #expect(ticks(2) == [0, 1, 2]); #expect(ticks(100) == [0, 50, 100]); #expect(ticks(41_300_000) == [0, 20_000_000, 40_000_000, 60_000_000])
  }
}
