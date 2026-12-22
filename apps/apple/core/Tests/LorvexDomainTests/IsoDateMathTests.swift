import Foundation
import XCTest

@testable import LorvexDomain

/// `IsoDate` and `SyncTimestamp` compute with integers what a UTC Gregorian
/// `Calendar` answers. The calendar is the reference here.
final class IsoDateMathTests: XCTestCase {
  private let calendar = IsoDate.calendar

  func testDaysMatchTheCalendar() {
    let first = IsoDate.dayNumber(IsoDate.YMD(year: 1600, month: 1, day: 1))
    let last = IsoDate.dayNumber(IsoDate.YMD(year: 9999, month: 12, day: 31))
    XCTAssertEqual(IsoDate.computedDays, first...last)
    let everyRecentDay = 9_000...50_000
    // Days on both sides of the range go through the calendar itself.
    let sample = Array(everyRecentDay) + stride(from: first - 3_000, through: last + 3_000, by: 97) + [first, last]
    for day in sample {
      let date = Date(timeIntervalSince1970: Double(day) * 86_400)
      let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
      let ymd = IsoDate.ymdFromDayNumber(day)
      XCTAssertEqual(ymd, IsoDate.YMD(year: parts.year!, month: parts.month!, day: parts.day!))
      XCTAssertEqual(IsoDate.dayNumber(ymd), day)
      XCTAssertEqual(IsoDate.ymdToDate(ymd), date)
      XCTAssertEqual(IsoDate.daysFromMonday(day), (parts.weekday! + 5) % 7)
      if ymd.year <= 9999 { XCTAssertEqual(IsoDate.parse(ymd.canonicalString), ymd) }
    }
  }

  func testOnlyDatesThatExistParse() {
    for year in [1500, 1582, 1600, 1700, 1900, 2000, 2023, 2024, 2100, 9999] {
      for month in 0...13 {
        for day in 0...32 {
          let text = String(format: "%04d-%02d-%02d", year, month, day)
          let date = calendar.date(from: DateComponents(year: year, month: month, day: day))!
          let parts = calendar.dateComponents([.year, .month, .day], from: date)
          let exists = parts == DateComponents(year: year, month: month, day: day)
          XCTAssertEqual(IsoDate.parse(text) != nil, exists, text)
        }
      }
    }
    for text in ["2026-1-05", "2026-01-05 ", "2026/01/05", "２026-01-05", "2026-01-0\u{301}", ""] {
      XCTAssertNil(IsoDate.parse(text), text)
    }
  }

  func testADateThatDoesNotExistCountsFromTheOneItNormalizesTo() {
    XCTAssertEqual(
      IsoDate.dayNumber(IsoDate.YMD(year: 2026, month: 2, day: 30)),
      IsoDate.dayNumber(IsoDate.YMD(year: 2026, month: 3, day: 2)))
    XCTAssertEqual(
      IsoDate.dayNumber(IsoDate.YMD(year: 2026, month: 13, day: 1)),
      IsoDate.dayNumber(IsoDate.YMD(year: 2027, month: 1, day: 1)))
  }

  func testTimestampsMatchTheCalendar() {
    let reference = DateFormatter()
    reference.calendar = calendar
    reference.locale = calendar.locale
    reference.timeZone = calendar.timeZone
    reference.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    // An odd step, so the times of day and milliseconds vary; it starts in 1550.
    for step in 0..<20_000 {
      let milliseconds = -13_254_000_000_000 + Int64(step) * 987_654_321
      let text = SyncTimestampFormat.format(epochMilliseconds: milliseconds)
      let seconds = SyncTimestampFormat.floorDiv(milliseconds, 1000)
      let whole = reference.string(from: Date(timeIntervalSince1970: Double(seconds)))
      XCTAssertEqual(text, whole + String(format: ".%03dZ", Int(milliseconds - seconds * 1000)))
      XCTAssertEqual(SyncTimestampFormat.parseRfc3339(text)?.epochMilliseconds, milliseconds)
    }
  }

  func testTimestampForms() {
    func milliseconds(_ text: String) -> Int64? { SyncTimestampFormat.parseRfc3339(text)?.epochMilliseconds }
    let nine = milliseconds("2026-06-01T09:00:00Z")
    XCTAssertNotNil(nine)
    for text in [
      "2026-06-01t09:00:00z", "2026-06-01 09:00:00.0Z", "2026-06-01T11:00:00+02:00", "2026-06-01T03:30:00-05:30",
      "2026-06-01T08:59:60Z", "2026-06-01T09:00:00.0009999Z",
    ] { XCTAssertEqual(milliseconds(text), nine, text) }
    for text in [
      "2026-06-01T09:00:00", "2026-06-01T09:00:00.Z", "2026-06-01T09:00:00+0200", "2026-06-01T09:00:00+24:00",
      "2026-06-01T09:00:00Z ", "2026-06-01T24:00:00Z", "2026-06-31T09:00:00Z", "2026-06-01T23:59:60Z",
      "2026-06-01T09:00:00.٣Z",
    ] { XCTAssertNil(milliseconds(text), text) }
  }

  /// 2026 has 53 ISO weeks, and its last one ends on 3 January 2027.
  func testWeekStreaksRunAcrossTheEndOfAYearWithFiftyThreeWeeks() {
    func day(_ text: String) -> LorvexDate { LorvexDate(ymd: IsoDate.parse(text)!) }
    let mondays = ["2026-12-14", "2026-12-21", "2026-12-28", "2027-01-04", "2027-01-11"].map(day)
    XCTAssertEqual(
      computeHabitCurrentStreak(dates: mondays, today: day("2027-01-17"), frequency: .weekly, targetCount: 1), 5)
    XCTAssertEqual(computeHabitLongestStreak(dates: mondays, frequency: .weekly, targetCount: 1), 5)
    let withoutTheLastWeek = mondays.filter { $0 != day("2026-12-28") }
    XCTAssertEqual(computeHabitLongestStreak(dates: withoutTheLastWeek, frequency: .weekly, targetCount: 1), 2)
    XCTAssertEqual(
      habitScheduledOccurrencesDue(
        .timesPerWeek(count: 3), targetCount: 1, from: day("2026-12-28"), to: day("2027-01-03")), 3)
    XCTAssertEqual(
      habitScheduledOccurrencesDue(
        .timesPerWeek(count: 3), targetCount: 1, from: day("2026-12-27"), to: day("2027-01-04")), 9)
  }
}
