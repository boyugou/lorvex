import GRDB
import LorvexDomain
import XCTest

@testable import LorvexStore

final class FreeTimeQueryTests: XCTestCase {
  private static let monday = "2026-06-01"
  private static let tuesday = "2026-06-02"

  func testOpeningsAreWhatOverlappingUnorderedRangesLeave() {
    func open(_ occupied: [Range<Int64>]) -> [Range<Int64>] {
      FreeTimeQuery.openings(from: 540, until: 1080, around: occupied)
    }
    XCTAssertEqual(open([]), [540..<1080])
    XCTAssertEqual(open([700..<760, 600..<720]), [540..<600, 760..<1080])
    XCTAssertEqual(open([600..<900, 700..<800]), [540..<600, 900..<1080])
    XCTAssertEqual(open([0..<600, 1000..<1440]), [600..<1000])
    XCTAssertEqual(open([0..<100, 1200..<1300]), [540..<1080])
    XCTAssertEqual(open([0..<1440, 1100..<1200]), [])
    XCTAssertEqual(open([540..<540]), [540..<1080])
    XCTAssertEqual(FreeTimeQuery.openings(from: 1100, until: 1080, around: []), [])
  }

  func testEventsAndUnfinishedTimedTasksOccupyTheirOwnDay() throws {
    let result = try read(
      events: [
        event("standup", Self.monday, "09:00", "10:00"),
        event("declined", Self.monday, "11:00", "12:00", free: true),
        event("offsite", Self.tuesday, nil, nil),
      ],
      tasks: [
        (Self.monday, 780, 840, "open"), (Self.monday, 900, 960, "completed"),
        (Self.tuesday, 540, 600, "in_progress"),
      ])
    XCTAssertEqual(result.days.map(\.date), [Self.monday, Self.tuesday])
    XCTAssertEqual(result.days[0].free, [600..<780, 840..<1080])
    XCTAssertEqual(result.days[0].allDayEvents, [])
    XCTAssertEqual(result.days[1].free, [600..<1080])
    XCTAssertEqual(result.days[1].allDayEvents, ["offsite"])
  }

  func testShortOpeningsAreLeftOutAndTodayStartsNow() throws {
    let events = [
      event("a", Self.monday, "10:00", "11:00"), event("b", Self.monday, "11:20", "12:00"),
    ]
    let now = try TimeOfDay.parse("09:15").get()
    XCTAssertEqual(
      try read(events: events, minimum: 30, notBefore: now).days[0].free, [555..<600, 720..<1080])
    XCTAssertEqual(
      try read(events: events, minimum: 20, notBefore: now).days[0].free,
      [555..<600, 660..<680, 720..<1080])
    // The clock bounds only today.
    XCTAssertEqual(try read(events: events, notBefore: now).days[1].free, [540..<1080])
    let late = try TimeOfDay.parse("19:00").get()
    XCTAssertEqual(try read(events: events, notBefore: late).days[0].free, [])
  }

  func testWorkingHoursCanBeOverriddenOnEitherSide() throws {
    XCTAssertEqual(try read(hours: ("07:00", nil)).days[0].free, [420..<1080])
    XCTAssertEqual(try read(hours: (nil, "20:00")).days[0].free, [540..<1200])
    for refused in [("25:00", nil), (nil, "soon"), ("12:00", "10:00")] as [(String?, String?)] {
      XCTAssertThrowsError(try read(hours: refused)) { error in
        guard case StoreError.validation = error else { return XCTFail("\(error)") }
      }
    }
  }

  func testCalendarAccessBoundsWhatIsSaid() throws {
    let events = [
      event("Private", Self.monday, "09:00", "10:00"), event("Day off", Self.tuesday, nil, nil),
    ]
    let busy = try read(events: events, access: .busyOnly)
    XCTAssertEqual(busy.days[0].free, [600..<1080])
    XCTAssertEqual(busy.days[1].allDayEvents, ["Busy"])
    let off = try read(events: events, access: .off)
    XCTAssertEqual(off.days[0].free, [540..<1080])
    XCTAssertEqual(off.days[1].allDayEvents, [])
  }

  private func event(
    _ title: String, _ day: String, _ start: String?, _ end: String?, free: Bool = false
  ) -> EventKitFetchedEvent {
    EventKitFetchedEvent(
      key: title, title: title, notes: nil, startDate: day, startTime: start, endDate: day,
      endTime: end, allDay: start == nil, location: nil, timezone: start == nil ? nil : "UTC",
      leavesTimeFree: free)
  }

  private func read(
    events: [EventKitFetchedEvent] = [], tasks: [(String, Int, Int, String)] = [],
    minimum: Int64 = 30, notBefore: TimeOfDay? = nil, hours: (String?, String?) = (nil, nil),
    access: CalendarAiAccessMode = .fullDetails
  ) throws -> FreeTimeQuery.Result {
    let store = try TestSupport.freshStore()
    return try store.writer.write { db in
      let stamp = "2026-06-01T00:00:00Z"
      try db.execute(
        sql: """
          INSERT INTO preferences (key, value, version, updated_at)
          VALUES ('working_hours', '"09:00-18:00"', '0000000000000_0000_a0a0a0a0a0a0a0a0', ?)
          """, arguments: [stamp])
      for row in EventKitIngest.providerRows(from: events, scope: "device", accessMode: .fullDetails) {
        _ = try ProviderRepo.upsertProviderEvent(db, event: row, now: stamp)
      }
      try ProviderRepo.updateProviderScopeState(
        db, providerKind: ProviderKind.eventkit, providerScope: "device",
        transition: .refreshSuccess(now: stamp))
      for (index, task) in tasks.enumerated() {
        try db.execute(
          sql: """
            INSERT INTO tasks (id, title, status, list_id, planned_date, planned_start_minutes,
              planned_end_minutes, completed_at, version, created_at, updated_at)
            VALUES (?, 'Task', ?, 'inbox', ?, ?, ?, ?, '0000000000000_0000_a0a0a0a0a0a0a0a0', ?, ?)
            """,
          arguments: [
            "0190a1b2-0000-7000-8000-00000000000\(index)", task.3, task.0, task.1, task.2,
            task.3 == "completed" ? stamp : nil, stamp, stamp,
          ])
      }
      return try FreeTimeQuery.read(
        db, days: [Self.monday, Self.tuesday], minimumMinutes: minimum, today: Self.monday,
        notBefore: notBefore, anchorTimezone: "UTC", accessMode: access,
        workingHoursStart: hours.0, workingHoursEnd: hours.1)
    }
  }
}
