#if os(macOS)
  import Foundation
  import LorvexCore
  import Testing
  @testable import LorvexApple

  @Suite("Calendar page title")
  struct CalendarPeriodTitleTests {
    private func title(
      _ mode: CalendarPresentationMode, on key: String, locale: String = "en_US"
    ) throws -> String {
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = .gmt
      calendar.firstWeekday = 1
      return mode.periodTitle(
        of: try #require(LorvexDateFormatters.ymdUTC.date(from: key)),
        today: try #require(LorvexDateFormatters.ymdUTC.date(from: "2026-12-22")),
        calendar: calendar, locale: Locale(identifier: locale))
    }

    @Test func aDayNamesItsYearOnlyOutsideThisOne() throws {
      #expect(try title(.day, on: "2026-12-22") == "Tuesday, December 22")
      #expect(try title(.day, on: "2027-01-05") == "Tuesday, January 5, 2027")
    }

    @Test func aWeekIsTitledByItsMonthOrBothItTouches() throws {
      #expect(try title(.week, on: "2026-12-22") == "December 2026")
      let acrossMonths = try title(.week, on: "2026-12-01")
      #expect(acrossMonths.contains("November") && acrossMonths.contains("December 2026"))
      let acrossYears = try title(.week, on: "2026-12-30")
      #expect(acrossYears.contains("December 2026") && acrossYears.contains("January 2027"))
    }

    @Test func aTitleOpensWithACapital() throws {
      #expect(try title(.month, on: "2026-12-22", locale: "es_ES") == "Diciembre de 2026")
      #expect(try title(.month, on: "2026-12-22", locale: "zh_Hans_CN") == "2026年12月")
    }
  }
#endif
