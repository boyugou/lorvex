import Foundation
import LorvexDomain
import XCTest

@testable import LorvexCore

final class DeviceTimezoneSetupTests: XCTestCase {
  // Run this suite with TZ=Etc/GMT+12 and TZ=GMT+0530 to exercise fixed offsets
  // in the same production paths that read the system zone on a fresh install.
  func testSetupAndTodayUseTheDeviceTimezoneUntilAZoneIsChosen() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let device = TimeZone.current.identifier
    let canonical = Timezone.normalizeProductTimezoneName(device)
    let preferences = try await core.completeSetup(
      workingHours: nil, defaultListID: nil, timezone: nil)
    XCTAssertEqual(preferences["setup_completed"], "true")
    XCTAssertEqual(preferences["timezone"], canonical.map { "\"\($0)\"" })

    let today = try await core.loadToday()
    let day = try XCTUnwrap(today.logicalDay)
    XCTAssertEqual(today.timezone, canonical ?? device)
    let task = try await core.createTask(TaskCreateDraft(title: "Finish a task"))
    _ = try await core.completeTask(id: task.id)
    _ = try await core.createCalendarEvent(
      title: "Today's meeting", startDate: day, endDate: nil, startTime: "09:30",
      endTime: "10:00", allDay: false, location: nil, notes: nil,
      recurrence: nil, timezone: nil, url: nil, color: nil, eventType: nil,
      personName: nil, attendees: nil)

    let widget = try await core.loadWidgetSnapshotSource(date: day)
    XCTAssertEqual(widget.logicalDay, day)
    XCTAssertEqual(widget.timezone, canonical ?? device)
    XCTAssertEqual(widget.stats?.completedTodayCount, 1)
    XCTAssertEqual(widget.events.map(\.title), ["Today's meeting"])

    _ = try await core.setPreference(key: "timezone", value: "Pacific/Kiritimati")
    let existing = try await core.completeSetup(
      workingHours: nil, defaultListID: nil, timezone: nil)
    XCTAssertEqual(existing["timezone"], #""Pacific/Kiritimati""#)
    let anchored = try await core.loadToday()
    XCTAssertEqual(anchored.timezone, "Pacific/Kiritimati")
  }
}
