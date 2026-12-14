import Foundation
import LorvexStore
import LorvexCore
import Testing

@testable import LorvexApple

/// Creates an editable Lorvex-owned event inside the store's calendar window
/// (which spans around today, so the fixed 2026-05-22 seed event is outside
/// it) and returns the stored event.
private func seedTimelineEvent(
  _ core: SwiftLorvexCoreService, title: String = "Window review",
  startTime: String = "15:00", endTime: String = "15:45"
) async throws -> CalendarTimelineEvent {
  try await core.createCalendarEvent(
    title: title, startDate: seedToday(), endDate: nil,
    startTime: startTime, endTime: endTime, allDay: false, location: "Conference Room B",
    notes: nil)
}

@MainActor
private func makeCoordinator(
  access: FakeEventKitAccess = FakeEventKitAccess(),
  provider: FakeEventKitProvider = FakeEventKitProvider(),
  enabled: Bool = true,
  calendarFilter: EventKitCalendarFilter = .all
) -> EventKitCoordinator {
  EventKitCoordinator(
    access: access,
    provider: provider,
    loadAccessMode: { .busyOnly },
    loadCalendarFilter: { calendarFilter },
    isEnabled: { enabled })
}

private let calendarReadFailure = CalendarIntegrationReport.failed(
  operation: "eventkit-import", error: LorvexCoreError.unsupportedOperation("Calendar unavailable"))
private let calendarWriteFailure = CalendarIntegrationReport.failed(
  operation: "eventkit-export", error: LorvexCoreError.unsupportedOperation("Calendar unavailable"))

@Test
func calendarSettingsNoticesStaySilentWhileAllIsWell() {
  #expect(
    SettingsCalendarNotice.notices(
      needsAccessRecovery: false, isSyncEnabled: true,
      importReport: .succeeded(operation: "eventkit-import", eventCount: 12),
      exportReport: .notStarted
    ).isEmpty)
  #expect(
    SettingsCalendarNotice.notices(
      needsAccessRecovery: false, isSyncEnabled: false,
      importReport: .notStarted, exportReport: .notStarted
    ).isEmpty)
}

@Test
func calendarSettingsNoticesReportEachFailureWhileSyncIsOn() {
  #expect(
    SettingsCalendarNotice.notices(
      needsAccessRecovery: false, isSyncEnabled: true,
      importReport: calendarReadFailure, exportReport: calendarWriteFailure
    ) == [.readFailed, .writeFailed])
  #expect(
    SettingsCalendarNotice.notices(
      needsAccessRecovery: false, isSyncEnabled: true,
      importReport: .succeeded(operation: "eventkit-import", eventCount: 3),
      exportReport: calendarWriteFailure
    ) == [.writeFailed])
}

/// A failure recorded before the user turned two-way sync off describes
/// nothing current, so the page does not report it.
@Test
func calendarSettingsNoticesIgnoreFailuresWhileSyncIsOff() {
  #expect(
    SettingsCalendarNotice.notices(
      needsAccessRecovery: false, isSyncEnabled: false,
      importReport: calendarReadFailure, exportReport: calendarWriteFailure
    ).isEmpty)
}

/// Denied access explains a failed read or write, so the page shows only the
/// way back to System Settings, whether or not sync is on.
@Test
func calendarSettingsNoticesLetDeniedAccessStandAlone() {
  #expect(
    SettingsCalendarNotice.notices(
      needsAccessRecovery: true, isSyncEnabled: true,
      importReport: calendarReadFailure, exportReport: calendarWriteFailure
    ) == [.accessDenied])
  #expect(
    SettingsCalendarNotice.notices(
      needsAccessRecovery: true, isSyncEnabled: false,
      importReport: .notStarted, exportReport: .notStarted
    ) == [.accessDenied])
}

@MainActor
@Test
func calendarEventSourceResolvesProviderEventLiveFromEventKit() async throws {
  let access = FakeEventKitAccess()
  await access.setEventSourceResult(
    EventKitEventSource(
      calendarTitle: "Holidays in United States",
      accountTitle: "iCloud"))
  let store = AppStore(
    core: try await makeSeededInMemoryCore(),
    eventKitCoordinator: makeCoordinator(access: access))

  // A provider (system-calendar) event: id is the "kind:scope:key" composite,
  // and the cache only knows the opaque "provider" sentinel — so the fine-grained
  // calendar identity must come back live from EventKit.
  let providerEvent = CalendarTimelineEvent(
    id: "eventkit:device:evt-1", title: "Standup", source: "provider", editable: false,
    startDate: "2026-06-23", startTime: "09:00", endDate: "2026-06-23", endTime: "09:30",
    allDay: false, location: nil, color: nil, eventType: "event", timezone: nil,
    isRecurring: false)
  let resolved = await store.calendarEventSource(for: providerEvent)
  #expect(resolved?.calendarTitle == "Holidays in United States")
  #expect(resolved?.accountTitle == "iCloud")

  // Lorvex-owned (editable) events never resolve through the provider path.
  let ownedEvent = CalendarTimelineEvent(
    id: "owned-uuid", title: "1111", source: "canonical", editable: true,
    startDate: "2026-06-24", startTime: "12:00", endDate: "2026-06-24", endTime: "13:00",
    allDay: false, location: nil, color: nil, eventType: "event", timezone: nil,
    isRecurring: false)
  #expect(await store.calendarEventSource(for: ownedEvent) == nil)
}

@MainActor
@Test
func recurringProviderOccurrenceResolvesSourceWithStableEventAddress() async throws {
  let access = FakeEventKitAccess()
  await access.setEventSourceResult(
    EventKitEventSource(calendarTitle: "Work", accountTitle: "iCloud"))
  let store = AppStore(
    core: try await makeSeededInMemoryCore(),
    eventKitCoordinator: makeCoordinator(access: access))
  let occurrence = CalendarTimelineEvent(
    id: "eventkit:device:opaque:key:occurrence:2026-06-24",
    eventID: "eventkit:device:opaque:key",
    title: "Recurring standup", source: "provider", editable: false,
    startDate: "2026-06-24", startTime: "09:00", endDate: "2026-06-24",
    endTime: "09:30", allDay: false, location: nil, color: nil,
    eventType: "event", timezone: "UTC", isRecurring: true)

  let resolved = await store.calendarEventSource(for: occurrence)

  #expect(resolved?.calendarTitle == "Work")
  #expect(await access.recordedEventSourceLookups() == ["opaque:key"])
}

@Test
func eventKitCoordinatorRebindsProviderAfterCoreStorageSwitch() async throws {
  let oldProvider = FakeEventKitProvider()
  let newProvider = FakeEventKitProvider()
  let coordinator = EventKitCoordinator(
    access: FakeEventKitAccess(),
    provider: oldProvider,
    loadAccessMode: { .fullDetails },
    isEnabled: { true }
  )
  let start = Date(timeIntervalSince1970: 1_779_465_600)
  let end = start.addingTimeInterval(1_800)

  _ = try await coordinator.writeBack(
    taskID: "task-old",
    existingKey: nil,
    lorvexEventID: "calendar-old",
    title: "Before storage switch",
    start: start,
    end: end,
    isAllDay: false,
    location: nil,
    notes: nil
  )
  await coordinator.updateProvider(newProvider)
  _ = try await coordinator.writeBack(
    taskID: "task-new",
    existingKey: nil,
    lorvexEventID: "calendar-new",
    title: "After storage switch",
    start: start,
    end: end,
    isAllDay: false,
    location: nil,
    notes: nil
  )

  #expect(oldProvider.recordedLinks().map(\.taskID) == ["task-old"])
  #expect(newProvider.recordedLinks().map(\.taskID) == ["task-new"])
}

@Test
func eventKitIngestClearsMirrorWhenReadAccessIsRevoked() async throws {
  let access = FakeEventKitAccess()
  await access.setReadAuthorizationState(.unavailable)
  let provider = FakeEventKitProvider()
  let coordinator = EventKitCoordinator(
    access: access,
    provider: provider,
    loadAccessMode: { .fullDetails },
    isEnabled: { true }
  )

  await #expect(throws: EventKitAccessError.readAccessDenied) {
    try await coordinator.ingest(
      from: Date(timeIntervalSince1970: 1_779_465_600),
      to: Date(timeIntervalSince1970: 1_779_552_000))
  }
  #expect(provider.clearCount == 1)
}

@Test
func eventKitIngestKeepsMirrorForStalePostGrantNotDeterminedRead() async throws {
  let access = FakeEventKitAccess()
  await access.setReadAuthorizationState(.staleNotDeterminedGrant)
  let provider = FakeEventKitProvider()
  let coordinator = EventKitCoordinator(
    access: access,
    provider: provider,
    loadAccessMode: { .fullDetails },
    isEnabled: { true }
  )

  _ = try await coordinator.ingest(
    from: Date(timeIntervalSince1970: 1_779_465_600),
    to: Date(timeIntervalSince1970: 1_779_552_000))
  #expect(provider.clearCount == 0)
}

@Test
func eventKitIngestPreservesExplicitProductDayWindowLabels() async throws {
  let access = FakeEventKitAccess()
  let provider = FakeEventKitProvider()
  let coordinator = EventKitCoordinator(
    access: access,
    provider: provider,
    loadAccessMode: { .fullDetails },
    isEnabled: { true }
  )

  _ = try await coordinator.ingest(
    from: Date(timeIntervalSince1970: 1_779_465_600),
    to: Date(timeIntervalSince1970: 1_779_552_000),
    windowStart: "2026-05-22",
    windowEnd: "2026-06-05")

  #expect(provider.ingestedWindows.count == 1)
  #expect(provider.ingestedWindows.first?.start == "2026-05-22")
  #expect(provider.ingestedWindows.first?.end == "2026-06-05")
  #expect(await access.recordedFetchWindowEndDays() == ["2026-06-05"])
}

@Test
func eventKitWriteBackDoesNotWriteWhenIntegrationDisabled() async throws {
  let access = FakeEventKitAccess()
  let provider = FakeEventKitProvider()
  let coordinator = EventKitCoordinator(
    access: access,
    provider: provider,
    loadAccessMode: { .fullDetails },
    isEnabled: { false }
  )
  let start = Date(timeIntervalSince1970: 1_779_465_600)

  await #expect(throws: EventKitAccessError.integrationDisabled) {
    try await coordinator.writeBack(
      taskID: "task-disabled",
      existingKey: nil,
      lorvexEventID: "calendar-disabled",
      title: "Disabled write",
      start: start,
      end: start.addingTimeInterval(1_800),
      isAllDay: false,
      location: nil,
      notes: nil)
  }

  #expect(await access.recordedWrites().isEmpty)
  #expect(provider.recordedLinks().isEmpty)
}

@MainActor
@Test
func appStoreCreatesPreviewCalendarEvent() async throws {
  let access = FakeEventKitAccess()
  let store = AppStore(
    core: try await makeSeededInMemoryCore(),
    eventKitCoordinator: makeCoordinator(access: access))
  await store.refresh()
  try await store.refreshCalendarTimeline(
    anchorDate: try gridDate(on: "2026-05-22", hour: 10), dayCount: 1)
  store.draftCalendarTitle = "Native planning block"
  // The form's controls hand back instants read in the draft's zone.
  store.draftCalendarTiming = CalendarEventTiming(
    start: try seedInstant(on: "2026-05-22", hour: 10),
    end: try seedInstant(on: "2026-05-22", hour: 10, minute: 30),
    allDay: false, calendar: store.draftCalendarTiming.calendar)
  store.draftCalendarLocation = "Studio"
  store.draftCalendarNotes = "Created from the Apple app."
  await store.createDraftCalendarEvent()

  // The event landed in the canonical timeline + was written back into the
  // dedicated Lorvex calendar via the coordinator.
  #expect(store.calendarTimeline?.events.contains { $0.title == "Native planning block" } == true)
  let writes = await access.recordedWrites()
  #expect(writes.contains { $0.title == "Native planning block" })
  #expect(store.lastCalendarExportReport.status == .succeeded)
  #expect(store.lastCalendarExportReport.eventCount == 1)
  // The draft keeps what the closing sheet shows; the next sheet sets it up again.
  #expect(store.draftCalendarTitle == "Native planning block")
  #expect(store.selection == .calendar)
  #expect(store.errorMessage == nil)
}

@MainActor
@Test
func appStoreUpdatesEditableCalendarEventThroughCore() async throws {
  let core = try await makeSeededInMemoryCore()
  let seeded = try await seedTimelineEvent(core)
  let store = AppStore(core: core, eventKitCoordinator: makeCoordinator())
  await store.refresh()
  let event = try #require(store.calendarTimeline?.events.first { $0.id == seeded.id })
  store.prepareCalendarDraft(for: event)
  store.draftCalendarTitle = "  Native calendar review  "
  // The form's controls are bound to the draft's zone and hand back instants
  // read in it.
  let calendar = store.draftCalendarTiming.calendar
  let day = calendar.startOfDay(for: store.draftCalendarTiming.start)
  store.draftCalendarTiming = CalendarEventTiming(
    start: try #require(calendar.date(bySettingHour: 9, minute: 15, second: 0, of: day)),
    end: try #require(calendar.date(bySettingHour: 10, minute: 0, second: 0, of: day)),
    allDay: false, calendar: calendar)
  store.draftCalendarLocation = "  Design Studio  "

  await store.updateCalendarEvent(event)

  let updated = try #require(store.calendarTimeline?.events.first { $0.id == event.id })
  #expect(updated.title == "Native calendar review")
  #expect(updated.startDate == seedToday())
  #expect(updated.startTime == "09:15")
  #expect(updated.endTime == "10:00")
  #expect(updated.location == "Design Studio")
  // The draft keeps what the closing sheet shows; the next sheet sets it up again.
  #expect(store.draftCalendarTitle == "  Native calendar review  ")
  #expect(store.selection == .calendar)
  #expect(store.errorMessage == nil)
}

// An edit can run an event past midnight: an end time before the start time
// lands on the next day, and the update sends that day as the end date, so
// 22:00 to 01:00 saves instead of failing "end before start".
@MainActor
@Test
func appStoreSavesAnEditThatRunsAnEventOvernight() async throws {
  let core = try await makeSeededInMemoryCore()
  let seeded = try await seedTimelineEvent(core)
  let store = AppStore(core: core, eventKitCoordinator: makeCoordinator())
  await store.refresh()
  let event = try #require(store.calendarTimeline?.events.first { $0.id == seeded.id })
  store.prepareCalendarDraft(for: event)
  let calendar = store.draftCalendarTiming.calendar
  let today = calendar.startOfDay(for: Date())
  store.draftCalendarTiming.setStartTime(
    try #require(calendar.date(bySettingHour: 22, minute: 0, second: 0, of: today)))
  store.draftCalendarTiming.setEndTime(
    try #require(calendar.date(bySettingHour: 1, minute: 0, second: 0, of: today)))
  #expect(store.draftCalendarTiming.isValid)

  await store.updateCalendarEvent(event)

  #expect(store.errorMessage == nil)
  let updated = try #require(store.calendarTimeline?.events.first { $0.id == event.id })
  #expect(updated.startDate == seedToday())
  #expect(updated.startTime == "22:00")
  #expect(updated.endDate == seedToday(addingDays: 1))
  #expect(updated.endTime == "01:00")
}

@MainActor
@Test
func appStoreFullCalendarEditorCanClearOptionalFields() async throws {
  let core = try await makeSeededInMemoryCore()
  let seeded = try await core.createCalendarEvent(
    title: "Fields to clear", startDate: seedToday(),
    endDate: nil, startTime: "09:00", endTime: "09:30", allDay: false,
    location: "Room 4", notes: "Bring the draft", recurrence: nil,
    timezone: nil, url: nil, color: "#336699", eventType: nil,
    personName: nil, attendees: nil)
  let store = AppStore(core: core, eventKitCoordinator: makeCoordinator())
  await store.refresh()
  let event = try #require(store.calendarTimeline?.events.first { $0.id == seeded.id })
  store.prepareCalendarDraft(for: event)
  store.draftCalendarLocation = "   "
  store.draftCalendarNotes = "\n  "
  store.draftCalendarColor = nil

  await store.updateCalendarEvent(event)

  let updated = try #require(await core.getCalendarEvent(id: event.id))
  #expect(updated.location?.isEmpty == true)
  #expect(updated.notes?.isEmpty == true)
  #expect(updated.color == nil)
}

@MainActor
@Test
func prepareCalendarDraftKeepsExistingDraftWhenEventDatesAreInvalid() async throws {
  let store = AppStore(core: try await makeSeededInMemoryCore())
  let startTime = Date(timeIntervalSince1970: 1_779_530_400)
  let endTime = Date(timeIntervalSince1970: 1_779_534_000)
  store.draftCalendarTiming = CalendarEventTiming(start: startTime, end: endTime, allDay: false)

  store.prepareCalendarDraft(
    for: CalendarTimelineEvent(
      id: "bad-calendar-date",
      title: "Imported malformed event",
      source: "eventkit",
      editable: true,
      startDate: "not-a-date",
      startTime: "not-a-time",
      endDate: nil,
      endTime: "also-not-a-time",
      allDay: false,
      location: nil,
      color: nil,
      eventType: "event",
      timezone: nil,
      isRecurring: false
    ))

  #expect(store.draftCalendarTitle == "Imported malformed event")
  // An unreadable start date falls back to the day the draft already showed,
  // and unreadable clock times to the hour from 09:00.
  let timing = store.draftCalendarTiming
  #expect(timing.calendar.isDate(timing.start, inSameDayAs: startTime))
  #expect(timing.calendar.dateComponents([.hour, .minute], from: timing.start)
    == DateComponents(hour: 9, minute: 0))
  #expect(timing.end.timeIntervalSince(timing.start) == 60 * 60)
  #expect(timing.allDay == false)
}

@Test
func prepareCalendarDraftDoesNotFallbackToDateNow() throws {
  let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
  let source = try String(
    contentsOf: root.appending(path: "Sources/LorvexApple/Stores/AppStoreCalendarActions.swift"),
    encoding: .utf8)

  #expect(source.contains("func prepareCalendarDraft(for event: CalendarTimelineEvent)"))
  #expect(source.contains("event: event, fallbackDay: draftCalendarTiming.start, fallbackTimeZone: logicalTimeZone"))
  #expect(!source.contains("fallbackDay: Date()"))
}

@MainActor
@Test
func appStoreDeletesEditableCalendarEventThroughCore() async throws {
  let access = FakeEventKitAccess()
  let core = try await makeSeededInMemoryCore()
  let seeded = try await seedTimelineEvent(core)
  let store = AppStore(core: core, eventKitCoordinator: makeCoordinator(access: access))

  await store.refresh()
  let event = try #require(store.calendarTimeline?.events.first { $0.id == seeded.id })

  await store.deleteCalendarEvent(event)

  #expect(store.calendarTimeline?.events.contains { $0.id == event.id } == false)
  let deletes = await access.recordedDeletes()
  #expect(deletes.contains(event.id))
  #expect(store.errorMessage == nil)
}

@MainActor
@Test
func appStoreCalendarScheduledTasksUseFullTaskCorpus() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = AppStore(core: core, eventKitCoordinator: makeCoordinator())

  await store.refresh()
  let scheduledDate = try #require(LorvexDateFormatters.ymdUTC.date(from: "2026-06-19"))
  let task = try await core.importRemoteTask(
    id: UUID().uuidString.lowercased(),
    title: "Prepare flight day plan",
    notes: "",
    aiNotes: nil,
    priority: .p2,
    status: .open,
    estimatedMinutes: nil,
    plannedDate: scheduledDate,
    tags: [],
    dependsOn: []
  )

  #expect(store.today.tasks.contains { $0.id == task.id } == false)

  try await store.refreshCalendarTimeline(anchorDate: try gridDate(on: "2026-06-19", hour: 0))

  #expect(store.calendarScheduledTasks?.contains { $0.id == task.id } == true)
  #expect(store.scheduledTasks.contains { $0.id == task.id })
}

@MainActor
@Test
func appStoreAddTaskToCalendarBindsLinkRow() async throws {
  let access = FakeEventKitAccess()
  let provider = FakeEventKitProvider()
  let store = AppStore(
    core: try await makeSeededInMemoryCore(),
    eventKitCoordinator: makeCoordinator(access: access, provider: provider))
  let taskDate = try #require(
    Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 6, day: 20)))
  let task = try await store.core.importRemoteTask(
    id: UUID().uuidString.lowercased(),
    title: "Dated calendar task",
    notes: "",
    aiNotes: nil,
    priority: .p2,
    status: .open,
    estimatedMinutes: nil,
    plannedDate: taskDate,
    tags: [],
    dependsOn: []
  )

  #expect(store.canAddTaskToCalendar)
  #expect(store.canAddTaskToCalendar(task))
  await store.addTaskToCalendar(task)

  // The task was written into the Lorvex calendar and bound via a link row.
  let writes = await access.recordedWrites()
  #expect(writes.contains { $0.lorvexID != "" })
  let links = provider.recordedLinks()
  #expect(links.contains { $0.taskID == task.id })
  #expect(store.lastCalendarExportReport.status == .succeeded)
}

@MainActor
@Test
func appStoreAddsATaskToCalendarAtItsOwnTime() async throws {
  let access = FakeEventKitAccess()
  let provider = FakeEventKitProvider()
  let core = try await makeSeededInMemoryCore()
  let store = AppStore(
    core: core,
    eventKitCoordinator: makeCoordinator(access: access, provider: provider))
  let day = try #require(LorvexDateFormatters.ymdUTC.date(from: "2026-06-20"))
  #expect(await store.saveWorkingHoursPreference(start: "08:30", end: "17:00"))

  let timed = try await core.updateTask(
    TaskUpdateDraft(
      id: try await core.createTask(title: "Timed calendar task", notes: "").id,
      plannedDate: .set(day), plannedTime: .set(870..<930)))
  let untimed = try await core.updateTask(
    TaskUpdateDraft(
      id: try await core.createTask(title: "Untimed calendar task", notes: "").id,
      estimatedMinutes: .set(45), plannedDate: .set(day)))
  await store.addTaskToCalendar(timed)
  await store.addTaskToCalendar(untimed)

  // The timed task keeps its planned time; the untimed one starts with the
  // working day and lasts its estimate. Both stay on the planned day.
  var events: [String: CalendarTimelineEvent] = [:]
  for write in await access.recordedWrites() {
    let event = try #require(try await core.getCalendarEvent(id: write.lorvexID))
    events[event.title] = event
  }
  let timedEvent = try #require(events["Timed calendar task"])
  #expect(timedEvent.startDate == "2026-06-20")
  #expect(timedEvent.startTime == "14:30")
  #expect(timedEvent.endTime == "15:30")
  let untimedEvent = try #require(events["Untimed calendar task"])
  #expect(untimedEvent.startDate == "2026-06-20")
  #expect(untimedEvent.startTime == "08:30")
  #expect(untimedEvent.endTime == "09:15")
}

@MainActor
@Test
func appStoreDoesNotAddUndatedTaskToCalendarAsToday() async throws {
  let access = FakeEventKitAccess()
  let provider = FakeEventKitProvider()
  let core = try await makeSeededInMemoryCore()
  let store = AppStore(
    core: core,
    eventKitCoordinator: makeCoordinator(access: access, provider: provider))
  let task = try await core.importRemoteTask(
    id: UUID().uuidString.lowercased(),
    title: "Undated calendar task",
    notes: "",
    aiNotes: nil,
    priority: .p2,
    status: .open,
    estimatedMinutes: nil,
    plannedDate: nil,
    tags: [],
    dependsOn: []
  )

  #expect(!store.canAddTaskToCalendar(task))
  await store.addTaskToCalendar(task)

  #expect((await access.recordedWrites()).isEmpty)
  #expect(provider.recordedLinks().isEmpty)
  #expect(store.lastCalendarExportReport.status == .skipped)
  #expect(store.errorMessage?.contains("planned date") == true)
}

@MainActor
@Test
func appStoreDoesNotAddTaskToCalendarWhenExistingLinkLookupFails() async throws {
  let access = FakeEventKitAccess()
  let provider = FakeEventKitProvider()
  provider.eventKitLinksForTaskError = LorvexCoreError.unsupportedOperation("Link lookup failed.")
  let core = try await makeSeededInMemoryCore()
  let store = AppStore(
    core: core,
    eventKitCoordinator: makeCoordinator(access: access, provider: provider))
  let taskDate = try #require(
    Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 6, day: 20)))
  let task = try await core.importRemoteTask(
    id: UUID().uuidString.lowercased(),
    title: "Link lookup failure task",
    notes: "",
    aiNotes: nil,
    priority: .p2,
    status: .open,
    estimatedMinutes: nil,
    plannedDate: taskDate,
    tags: [],
    dependsOn: []
  )

  await store.addTaskToCalendar(task)

  #expect((await access.recordedWrites()).isEmpty)
  #expect(provider.recordedLinks().isEmpty)
  #expect(store.lastCalendarExportReport.status == .failed)
  #expect(store.errorMessage?.contains("Link lookup failed") == true)
}

@Test
func addTaskToCalendarDoesNotFallbackToDateNow() throws {
  let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
  let source = try String(
    contentsOf: root.appending(path: "Sources/LorvexApple/Stores/AppStoreCalendarWriteBack.swift"),
    encoding: .utf8)

  #expect(source.contains("guard let day = task.plannedDate"))
  #expect(!source.contains("task.plannedDate ?? Date()"))
}

@MainActor
@Test
func eventKitCoordinatorPassesCalendarFilterToAccessLayer() async throws {
  let access = FakeEventKitAccess()
  let filter = EventKitCalendarFilter(
    includedCalendarIDs: ["work-calendar"],
    excludedCalendarIDs: ["private-calendar"])
  let coordinator = makeCoordinator(access: access, calendarFilter: filter)

  _ = try await coordinator.ingest(from: Date(), to: Date().addingTimeInterval(3600))

  let recorded = await access.fetchCalendarFilters
  #expect(recorded == [filter])
}

@MainActor
@Test
func eventKitCoordinatorIngestDoesNotPromptByDefault() async throws {
  let access = FakeEventKitAccess()
  let coordinator = makeCoordinator(access: access)

  _ = try await coordinator.ingest(from: Date(), to: Date().addingTimeInterval(3600))

  let requestCount = await access.recordedRequestAccessCount()
  #expect(requestCount == 0)
}

@MainActor
@Test
func eventKitCoordinatorIngestCanRequestAccessForUserInitiatedSettingsActions() async throws {
  let access = FakeEventKitAccess()
  let coordinator = makeCoordinator(access: access)

  _ = try await coordinator.ingest(
    from: Date(), to: Date().addingTimeInterval(3600), requestAccess: true)

  let requestCount = await access.recordedRequestAccessCount()
  #expect(requestCount == 1)
}

@MainActor
@Test
func appStoreLoadsEventKitCalendarsThroughCoordinator() async throws {
  let access = FakeEventKitAccess()
  await access.setAvailableCalendars([
    EventKitCalendarDescriptor(id: "work", title: "Work", sourceTitle: "iCloud")
  ])
  let store = AppStore(
    core: try await makeSeededInMemoryCore(),
    eventKitCoordinator: makeCoordinator(access: access))

  let calendars = try await store.loadEventKitCalendars()

  #expect(calendars == [
    EventKitCalendarDescriptor(id: "work", title: "Work", sourceTitle: "iCloud")
  ])
}

@MainActor
@Test
func appStoreLoadsWritableEventKitCalendarsThroughCoordinator() async throws {
  let access = FakeEventKitAccess()
  await access.setWritableCalendars([
    EventKitCalendarDescriptor(id: "work", title: "Work", sourceTitle: "iCloud", colorHex: "#00FF00")
  ])
  let store = AppStore(
    core: try await makeSeededInMemoryCore(),
    eventKitCoordinator: makeCoordinator(access: access))

  let calendars = try await store.loadWritableEventKitCalendars()

  #expect(calendars.map(\.id) == ["work"])
  #expect(calendars.first?.colorHex == "#00FF00")
}

@MainActor
@Test
func appStoreCreateCalendarEventTargetsChosenCalendar() async throws {
  let access = FakeEventKitAccess()
  let store = AppStore(
    core: try await makeSeededInMemoryCore(),
    eventKitCoordinator: makeCoordinator(access: access))
  await store.refresh()
  store.draftCalendarTitle = "Filed elsewhere"
  store.draftCalendarTiming.allDay = true
  store.draftCalendarTargetCalendarID = "work"

  await store.createDraftCalendarEvent()

  // The user's calendar choice reaches the EventKit write-back as an explicit
  // target rather than the Lorvex default.
  let targets = await access.recordedWriteTargets()
  #expect(targets == [.calendar(id: "work")])
  #expect(store.errorMessage == nil)
}

@MainActor
@Test
func appStoreResolvesEditDraftTargetCalendarFromMirror() async throws {
  let access = FakeEventKitAccess()
  await access.setLorvexEventCalendarID("work")
  let store = AppStore(
    core: try await makeSeededInMemoryCore(),
    eventKitCoordinator: makeCoordinator(access: access))
  let event = CalendarTimelineEvent(
    id: "evt-edit", title: "Standup", source: "lorvex", editable: true,
    startDate: "2030-01-02", startTime: "09:00", endDate: nil, endTime: "09:30",
    allDay: false, location: nil, color: nil, eventType: "event", timezone: nil,
    isRecurring: false)
  store.selectCalendarEvent(event)

  await store.resolveDraftTargetCalendar(for: event).value

  #expect(store.draftCalendarTargetCalendarID == "work")

  // A late mirror lookup cannot overwrite a menu choice, even a tap on the
  // already-selected Lorvex default, or a freshly opened draft for this event.
  for choice: String? in ["home", nil] {
    store.prepareCalendarDraft(for: event)
    let pending = store.resolveDraftTargetCalendar(for: event)
    store.draftCalendarTargetCalendarID = choice
    await pending.value
    #expect(store.draftCalendarTargetCalendarID == choice)
  }
  let previousDraft = store.resolveDraftTargetCalendar(for: event)
  store.prepareCalendarDraft(for: event)
  await previousDraft.value
  #expect(store.draftCalendarTargetCalendarID == nil)
}

// MARK: - CalendarEventExport mapping (pure)

@Test
func calendarEventExportMapsAllDayAndTimedEvents() throws {
  let timed = CalendarTimelineEvent(
    id: "event-timed", title: "Native planning block", source: "lorvex", editable: true,
    startDate: "2030-05-23", startTime: "10:00", endDate: nil, endTime: "10:30",
    allDay: false, location: "Studio", color: nil, eventType: "event", timezone: nil,
    isRecurring: false)
  let timedExport = try #require(CalendarEventExport(event: timed, notes: "Prepare"))
  #expect(timedExport.title == "Native planning block")
  #expect(timedExport.isAllDay == false)
  #expect(timedExport.location == "Studio")
  #expect(timedExport.notes == "Prepare")
  #expect(timedExport.endDate > timedExport.startDate)

  let allDay = CalendarTimelineEvent(
    id: "event-all-day", title: "Design review", source: "lorvex", editable: true,
    startDate: "2030-05-24", startTime: nil, endDate: nil, endTime: nil,
    allDay: true, location: "  ", color: nil, eventType: "event", timezone: nil,
    isRecurring: false)
  let allDayExport = try #require(CalendarEventExport(event: allDay, notes: "  "))
  #expect(allDayExport.isAllDay)
  #expect(allDayExport.location == nil)
  #expect(allDayExport.notes == nil)
  // EventKit's all-day end: the last occupied day at 23:59:59.
  #expect(allDayExport.endDate.timeIntervalSince(allDayExport.startDate) == 24 * 60 * 60 - 1)

  let multiDay = CalendarTimelineEvent(
    id: "event-all-day-span", title: "Conference", source: "lorvex", editable: true,
    startDate: "2030-05-24", startTime: nil, endDate: "2030-05-26", endTime: nil,
    allDay: true, location: nil, color: nil, eventType: "event", timezone: nil,
    isRecurring: false)
  let multiDayExport = try #require(CalendarEventExport(event: multiDay, notes: nil))
  #expect(multiDayExport.endDate.timeIntervalSince(multiDayExport.startDate) == 3 * 24 * 60 * 60 - 1)
}

@Test("Calendar export uses the exact end when present and a default only for an open end")
func calendarEventExportPreservesShortAndPointEvents() throws {
  let start = Date(timeIntervalSince1970: 1_904_979_600)
  for (endTime, seconds) in [("09:00" as String?, 0), ("09:02", 120), (nil, 1800)] {
    var event = CalendarTimelineEvent(
      id: "brief-event", title: "Brief event", source: "lorvex", editable: true,
      startDate: "2030-05-23", startTime: "09:00", endDate: nil, endTime: endTime,
      allDay: false, location: nil, color: nil, eventType: "event", timezone: nil,
      isRecurring: false)
    let civil = try #require(CalendarEventExport(event: event, notes: nil))
    #expect(civil.endDate.timeIntervalSince(civil.startDate) == Double(seconds))
    event.endDate = event.startDate
    let explicitDay = try #require(CalendarEventExport(event: event, notes: nil))
    #expect(explicitDay.endDate == civil.endDate)
    event.projection = CalendarEventProjection(
      timezone: "UTC", start: start,
      end: endTime.map { _ in start.addingTimeInterval(Double(seconds)) })
    let projected = try #require(CalendarEventExport(event: event, notes: nil))
    #expect(projected.startDate == start)
    #expect(projected.endDate == start.addingTimeInterval(Double(seconds)))
  }
}

@Test
func calendarEventExportRollsCrossMidnightNilEndDateToNextDay() throws {
  // An earlier end clock in a legacy span with no end day crosses midnight.
  let crossMidnight = CalendarTimelineEvent(
    id: "event-cross-midnight", title: "Late session", source: "lorvex", editable: true,
    startDate: "2030-05-23", startTime: "22:00", endDate: nil, endTime: "00:00",
    allDay: false, location: nil, color: nil, eventType: "event", timezone: nil,
    isRecurring: false)
  let export = try #require(CalendarEventExport(event: crossMidnight, notes: nil))
  #expect(export.endDate.timeIntervalSince(export.startDate) == 2 * 60 * 60)
}

// MARK: - Drag-to-reschedule (week-grid drag-to-move / drag-to-resize)

@MainActor
@Test
func rescheduleCalendarEventShiftsStartAndEndTimes() async throws {
  let core = try await makeSeededInMemoryCore()
  let seeded = try await seedTimelineEvent(core)
  let store = AppStore(core: core, eventKitCoordinator: makeCoordinator())
  await store.refresh()
  let original = try #require(
    store.calendarTimeline?.events.first { $0.id == seeded.id })

  let newStart = try gridDate(on: seedToday(), hour: 11, minute: 30)
  let newEnd = try gridDate(on: seedToday(), hour: 13)

  await store.rescheduleCalendarEvent(original, newStart: newStart, newEnd: newEnd)

  let updated = try #require(store.calendarTimeline?.events.first { $0.id == original.id })
  #expect(updated.startDate == seedToday())
  #expect(updated.startTime == "11:30")
  #expect(updated.endTime == "13:00")
  #expect(updated.title == original.title)
  #expect(store.errorMessage == nil)
}

@MainActor
@Test
func rescheduleCalendarEventIgnoresNonEditableEvent() async throws {
  let store = AppStore(
    core: try await makeSeededInMemoryCore(), eventKitCoordinator: makeCoordinator())
  await store.refresh()
  let frozen = CalendarTimelineEvent(
    id: "external-mirror", title: "Vendor sync", source: "eventkit", editable: false,
    startDate: "2026-05-22", startTime: "10:00", endDate: nil, endTime: "11:00",
    allDay: false, location: nil, color: nil, eventType: "event",
    timezone: nil, isRecurring: false)
  var comps = DateComponents()
  comps.calendar = Calendar(identifier: .gregorian); comps.timeZone = .current
  comps.year = 2026; comps.month = 5; comps.day = 22; comps.hour = 14; comps.minute = 0
  let newStart = try #require(comps.date)
  comps.hour = 15
  let newEnd = try #require(comps.date)

  await store.rescheduleCalendarEvent(frozen, newStart: newStart, newEnd: newEnd)
  #expect(store.errorMessage == nil)
}

@MainActor
@Test
func rescheduleCalendarEventSkipsMultiDayEvents() async throws {
  // Multi-day events (e.g. Mon 23:00 → Tue 01:00) render as per-day clips
  // in the week grid; the drag-gesture math operates on the clip, not the
  // event, so applying a reschedule would write garbage start/end. The
  // store-side guard is defense in depth around the view-side gesture skip.
  let store = AppStore(
    core: try await makeSeededInMemoryCore(), eventKitCoordinator: makeCoordinator())
  await store.refresh()
  let multiDay = CalendarTimelineEvent(
    id: "overnight", title: "Late session", source: "lorvex", editable: true,
    startDate: "2026-05-22", startTime: "23:00", endDate: "2026-05-23", endTime: "01:00",
    allDay: false, location: nil, color: nil, eventType: "event",
    timezone: nil, isRecurring: false)
  var comps = DateComponents()
  comps.calendar = Calendar(identifier: .gregorian); comps.timeZone = .current
  comps.year = 2026; comps.month = 5; comps.day = 23; comps.hour = 11; comps.minute = 0
  let newStart = try #require(comps.date)
  comps.hour = 12; comps.minute = 0
  let newEnd = try #require(comps.date)

  await store.rescheduleCalendarEvent(multiDay, newStart: newStart, newEnd: newEnd)
  // No-op: store leaves errorMessage alone and never calls update.
  #expect(store.errorMessage == nil)
}

// An event that ends at midnight is a one-day block, so the grid drags it.
// Moved up to 20:00–23:00 it ends on its start day: the update writes that day
// as the end date, since nil would keep the stored next-day end and stretch
// the event to 23:00 the following day. Moved to the next day's evening it
// ends at midnight again, one day later.
@MainActor
@Test
func rescheduleCalendarEventMovesAnEventThatEndsAtMidnight() async throws {
  let core = try await makeSeededInMemoryCore()
  let today = seedToday()
  let tomorrow = seedToday(addingDays: 1)
  let dayAfter = seedToday(addingDays: 2)
  let seeded = try await core.createCalendarEvent(
    title: "Late session", startDate: today, endDate: tomorrow, startTime: "21:00",
    endTime: "00:00", allDay: false, location: nil, notes: nil)
  let store = AppStore(core: core, eventKitCoordinator: makeCoordinator())
  await store.refresh()
  let event = try #require(store.calendarTimeline?.events.first { $0.id == seeded.id })
  #expect(!event.isMultiDay)
  let earlierStart = try gridDate(on: today, hour: 20)
  let earlierEnd = try gridDate(on: today, hour: 23)

  await store.rescheduleCalendarEvent(event, newStart: earlierStart, newEnd: earlierEnd)

  #expect(store.errorMessage == nil)
  let movedUp = try #require(await core.getCalendarEvent(id: event.id))
  #expect(movedUp.startDate == today)
  #expect(movedUp.endDate == nil)
  #expect(movedUp.startTime == "20:00")
  #expect(movedUp.endTime == "23:00")

  await store.rescheduleCalendarEvent(
    movedUp, newStart: try gridDate(on: tomorrow, hour: 21),
    newEnd: try gridDate(on: dayAfter, hour: 0))

  #expect(store.errorMessage == nil)
  let movedOn = try #require(await core.getCalendarEvent(id: event.id))
  #expect(movedOn.startDate == tomorrow)
  #expect(movedOn.startTime == "21:00")
  #expect(movedOn.endDate == dayAfter)
  #expect(movedOn.endTime == "00:00")
}

@MainActor
@Test
func rescheduleCalendarEventSkipsRecurringEvents() async throws {
  let store = AppStore(
    core: try await makeSeededInMemoryCore(), eventKitCoordinator: makeCoordinator())
  await store.refresh()
  let recurring = CalendarTimelineEvent(
    id: "weekly-standup", title: "Standup", source: "lorvex", editable: true,
    startDate: "2026-05-22", startTime: "09:00", endDate: nil, endTime: "09:30",
    allDay: false, location: nil, color: nil, eventType: "event",
    timezone: nil, isRecurring: true)
  var comps = DateComponents()
  comps.calendar = Calendar(identifier: .gregorian); comps.timeZone = .current
  comps.year = 2026; comps.month = 5; comps.day = 22; comps.hour = 11; comps.minute = 0
  let newStart = try #require(comps.date)
  comps.hour = 11; comps.minute = 30
  let newEnd = try #require(comps.date)

  await store.rescheduleCalendarEvent(recurring, newStart: newStart, newEnd: newEnd)
  // Recurring drag-edits route through the sheet (this-instance vs series).
  #expect(store.errorMessage == nil)
}

/// A repeating series this fetch did not return is looked up in Calendar and
/// removed only when Calendar no longer has it; one-off rows and series this
/// fetch returned are not looked up.
@MainActor
@Test
func eventKitIngestRemovesOnlyTheSeriesCalendarNoLongerHas() async throws {
  let access = FakeEventKitAccess()
  await access.setFetchResultForTesting([
    EventKitFetchedEvent(
      key: "series-returned", title: "Standup", notes: nil, startDate: "2026-06-01",
      startTime: "09:00", endDate: "2026-06-01", endTime: "09:15", allDay: false,
      location: nil, timezone: nil, recurrence: #"{"FREQ":"DAILY"}"#)
  ])
  await access.setMissingKeys(["series-deleted"])
  let provider = FakeEventKitProvider()
  provider.recurringKeys = ["series-deleted", "series-kept", "series-returned"]
  let coordinator = makeCoordinator(access: access, provider: provider)

  _ = try await coordinator.ingest(
    from: Date(timeIntervalSince1970: 1_780_272_000),
    to: Date(timeIntervalSince1970: 1_780_876_800),
    windowStart: "2026-06-01", windowEnd: "2026-06-07")

  #expect(await access.missingKeyQueries == [["series-deleted", "series-kept"]])
  #expect(provider.removedKeys == [["series-deleted"]])
}

