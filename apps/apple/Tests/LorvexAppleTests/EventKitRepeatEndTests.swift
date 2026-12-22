@preconcurrency import EventKit
import Foundation
import Testing

@testable import LorvexApple

@Suite("Repeat rules written to Apple Calendar")
struct EventKitRepeatEndTests {
  @Test(
    "The last day's event is inside the rule's end, and the next day's is not",
    arguments: ["Asia/Tokyo", "America/Los_Angeles"])
  func endCoversTheLastDay(zone: String) throws {
    let timeZone = try #require(TimeZone(identifier: zone))
    let rules = try EventKitRecurrenceBridge.rules(from: #"{"FREQ":"DAILY","UNTIL":"2026-06-30"}"#, timeZone: timeZone)
    let end = try #require(rules?.first?.recurrenceEnd?.endDate)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let last = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 30, hour: 23, minute: 30)))
    let next = try #require(calendar.date(from: DateComponents(year: 2026, month: 7, day: 1)))
    #expect(last <= end)
    #expect(end < next)
  }
}
