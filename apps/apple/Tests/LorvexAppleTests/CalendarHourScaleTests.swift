import AppKit
import SwiftUI
import Testing

@testable import LorvexCore
@testable import LorvexMobile

@Suite("Calendar hour scale")
struct CalendarHourScaleTests {
  @Test func clockStaysOnItsMinuteExceptWhereItWouldClip() throws {
    for pitch: CGFloat in [48, 56, 72, 104] {
      for height: CGFloat in [18, 24] {
        for minute in 0..<1440 {
          let mark = try #require(
            CalendarClockPosition(
              minutes: minute, hourHeight: pitch, labelHeight: height))
          let exact = CGFloat(minute) / 60 * pitch
          let bottom = 24 * pitch - height / 2
          #expect(mark.center == max(height / 2, min(exact, bottom)))
          let near = minute / 60
          for hour in max(0, near - 1)...min(23, near + 1) {
            let distance = abs(mark.center - max(height / 2, CGFloat(hour) * pitch))
            if distance < height {
              #expect(mark.covers(hour: hour))
            } else if distance >= height + 2 {
              #expect(!mark.covers(hour: hour))
            }
          }
        }
      }
    }
  }

  @Test func ordinaryLabelsReturnAsTheClockMovesAway() throws {
    func position(_ minute: Int?) -> CalendarClockPosition? {
      CalendarClockPosition(minutes: minute, hourHeight: 48, labelHeight: 18)
    }
    for minute in [nil, -1, 1440] {
      #expect(position(minute) == nil)
    }
    let noon = try #require(position(720))
    #expect((0..<24).filter(noon.covers) == [12])
    let between = try #require(position(750))
    #expect((0..<24).filter(between.covers).isEmpty)
    let before = try #require(position(775))
    #expect((0..<24).filter(before.covers) == [13])
  }

  @MainActor @Test func labelHonorsTheSelectedClock() {
    let us = Locale(identifier: "en_US")
    let twelve = LorvexClockFormat.twelveHour.applied(to: us)
    let full = LorvexClockFormat.twentyFourHour.applied(to: us)
    #expect(LorvexCalendarHourScale.shortTime(minutes: 965, locale: twelve) == "4:05")
    #expect(LorvexCalendarHourScale.shortTime(minutes: 965, locale: full) == "16:05")
    #expect(LorvexCalendarHourScale.shortTime(minutes: 5, locale: twelve) == "12:05")
  }

  @MainActor @Test func liveAndOrdinaryScalesShareTheGridHeight() {
    let clock = LorvexProductDayClock(logicalDay: "2026-12-27", timeZone: .gmt)
    for live in [clock, nil] {
      let view = LorvexCalendarHourScale(
        labels: (0..<24).map(String.init), width: 52, inset: 6, hourHeight: 56,
        clock: live, anchorHour: 10)
      let size = NSHostingController(rootView: view).sizeThatFits(in: CGSize(width: 400, height: 3000))
      #expect(size == CGSize(width: 52, height: 24 * 56))
    }
  }

  @MainActor @Test func resizingTheIPadColumnKeepsThePickerAndArrows() {
    let now = Date()
    let header = MobileCalendarHeaderRow(
      title: "September 2027", compactTitle: "Sep 2027", selectedDay: now, today: now, choose: { _ in },
      paging: MobilePeriodPager(
        today: now, step: .month, identifier: "mobileCalendar", canGoBack: true, canGoForward: true,
        isOnToday: false, previous: {}, goToToday: {}, next: {}),
      modePicker: MobileCalendarModePicker(mode: .month, gridDayCount: 2, switchMode: { _ in })
    ) { EmptyView() }
    let controller = NSHostingController(rootView: header.dynamicTypeSize(.large))
    for width: CGFloat in [768, 440, 768] {
      let size = controller.sizeThatFits(in: CGSize(width: width, height: 400))
      #expect(size.width <= width)
      #expect(size.height == (width == 440 ? 88 : 44))
    }
  }

  @MainActor @Test func weekNavigationFitsBesideTheDateOrAboveLargeType() {
    for width: CGFloat in [375, 420, 768] {
      for agenda in [true, false] {
        for title in ["Dec 20–26", "Dec 27, 2026 – Jan 2, 2027", "2026年12月27日至2027年1月2日"] {
          let header = MobileCalendarWeekHeader(
            title: title, selectedDay: Date(), today: Date(), choose: { _ in },
            showsAgenda: agenda, offset: .constant(0),
            pageRange: -20...20, isOnToday: false, goToToday: {}, toggleLayout: {}
          )
          .environment(\.horizontalSizeClass, width < 600 ? .compact : .regular)
          let proposal = CGSize(width: width, height: 400)
          let normal = NSHostingController(rootView: header.dynamicTypeSize(.large)).sizeThatFits(in: proposal)
          #expect(normal.width <= width)
          #expect(normal.height == 44, "\(width) \(title)")
          let large = NSHostingController(rootView: header.dynamicTypeSize(.accessibility3)).sizeThatFits(in: proposal)
          #expect(large.width <= width)
          #expect(large.height > normal.height)
        }
      }
    }
  }
}
