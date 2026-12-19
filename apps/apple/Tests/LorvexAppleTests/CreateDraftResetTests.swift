import Foundation
import LorvexCore
import Testing

@testable import LorvexApple
@testable import LorvexMobile

// The iPhone store's `beginCreate*Draft()` exists because a create sheet's
// draft outlives the sheet: an edit that shares the draft (an iOS list or
// habit edit), a cancelled create, or a save (which keeps the fields for the
// closing sheet) leaves fields behind, and the next create sheet must start
// clean rather than inherit them. The Mac event sheet owns its draft object,
// so each new sheet starts from a draft of its own.

@MainActor
@Test
func appStoreNewCalendarEventDraftStartsAsAnUntitledOneHourEvent() async throws {
  let store = AppStore(core: try await makeSeededInMemoryCore())

  // A draft that was edited and left behind does not reach the next one.
  let earlier = store.newCalendarEventDraft()
  earlier.title = "Edited event"
  earlier.timing.allDay = true
  earlier.location = "Office"
  earlier.color = "#3B82F6"

  let draft = store.newCalendarEventDraft()
  #expect(draft !== earlier)
  #expect(draft.trimmedTitle.isEmpty)
  #expect(draft.location.isEmpty)
  #expect(draft.timing.allDay == false)
  #expect(draft.color == nil)
  #expect(draft.timing.isValid)
  #expect(draft.timing.end.timeIntervalSince(draft.timing.start) == 60 * 60)
}

@MainActor
@Test
func mobileStoreBeginCreateListDraftClearsEditedFields() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core, todayString: { "2026-05-23" })
  let list = try #require(try await core.loadLists().lists.first)

  store.prepareListDraft(for: list)
  #expect(!store.listDraft.name.isEmpty)

  store.beginCreateListDraft()
  #expect(store.listDraft == MobileListDraft())
}

@MainActor
@Test
func mobileStoreBeginCreateHabitDraftResetsToDefaults() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core, todayString: { "2026-05-23" })
  let habit = try #require(try await core.loadHabits(date: "2026-05-23").habits.first)

  store.prepareHabitDraft(for: habit)
  #expect(!store.habitDraft.name.isEmpty)

  store.beginCreateHabitDraft()
  #expect(store.habitDraft == MobileHabitDraft())
}

@MainActor
@Test
func mobileStoreBeginCreateCalendarDraftClearsEditedTitle() async throws {
  let calendar = CalendarEventTiming.deviceCalendar
  let now = try #require(
    calendar.date(
      from: DateComponents(year: 2026, month: 5, day: 23, hour: 10, minute: 20)))
  let nextHour = try #require(
    calendar.date(
      from: DateComponents(year: 2026, month: 5, day: 23, hour: 11, minute: 0)))
  let store = MobileStore(core: try await makeSeededInMemoryCore(), todayString: { "2026-05-23" }, now: { now })
  store.calendarDraft.title = "Edited event"
  store.calendarDraft.location = "Office"

  store.beginCreateCalendarDraft()
  #expect(store.calendarDraft.trimmedTitle.isEmpty)
  #expect(store.calendarDraft.trimmedLocation.isEmpty)
  // The new event is the hour from the next full hour.
  #expect(store.calendarDraft.timing.allDay == false)
  #expect(store.calendarDraft.timing.start == nextHour)
  #expect(store.calendarDraft.timing.end.timeIntervalSince(nextHour) == 60 * 60)
}

// A new event's end comes from `CalendarEventTiming`, which keeps lengths in
// wall-clock minutes and lets the end run past midnight; the create paths
// never compute an end time themselves.
@Test
func createCalendarDraftsTakeTheirEndFromCalendarEventTiming() throws {
  let root = packageRoot()
  let creations = [
    "Sources/LorvexApple/Stores/AppStoreCalendarActions.swift":
      "CalendarEventDraft(timing: .nextHourBlock(",
    "Sources/LorvexApple/Views/CalendarWorkspaceCreateDraft.swift":
      "CalendarEventDraft(timing: .timed(",
    "Sources/LorvexMobile/MobileStoreCalendarActions.swift":
      "MobileCalendarDraft(timing: .nextHourBlock(",
    "Sources/LorvexMobile/MobileCalendarDayActions.swift":
      "MobileCalendarDraft(timing: .timed(",
  ]

  for (file, creation) in creations {
    let source = try String(contentsOf: root.appending(path: file), encoding: .utf8)
    #expect(
      source.containsSwiftFragment(creation),
      "\(file) should build its new-event draft through CalendarEventTiming")
    #expect(
      !source.containsSwiftFragment("date(byAdding: .hour"),
      "\(file) should leave draft end times to CalendarEventTiming")
    #expect(
      !source.containsSwiftFragment("date(byAdding: .minute"),
      "\(file) should leave draft end times to CalendarEventTiming")
  }
}

private func packageRoot() -> URL {
  var url = URL(fileURLWithPath: #filePath)
  while url.lastPathComponent != "apps" {
    url.deleteLastPathComponent()
  }
  return url.appending(path: "apple")
}
