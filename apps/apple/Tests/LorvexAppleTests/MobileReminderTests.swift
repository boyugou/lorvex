import Foundation
import LorvexCore
import Testing

@testable import LorvexMobile

/// The page says next to the choices why the reminder was not added, so no alert says it again.
@MainActor
@Test
func aRefusedReminderSaysWhyWithoutAnAlert() async throws {
  let store = MobileStore(core: try SwiftLorvexCoreService.inMemory())
  let refusal = await #expect(throws: MobileReminderRefusal.self) {
    try await store.addReminder(
      taskID: "01966a3f-7c8b-7d4e-8f3a-00000000ffff", date: Date().addingTimeInterval(3_600))
  }
  #expect(refusal?.reason == store.userFacingMessage(for: LorvexCoreError.taskNotFound))
  #expect(store.errorMessage == nil)
}

@MainActor
@Test
func mobileStoreAddsAndRemovesRemindersThroughCore() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core, todayString: { "2026-05-23" })

  await store.refresh()
  let task = try #require(store.snapshot.today.tasks.first)
  let reminderDate = Date(timeIntervalSince1970: 1_779_494_400)

  try await store.addReminder(taskID: task.id, date: reminderDate)
  let reminder = try #require(store.snapshot.today.tasks.first { $0.id == task.id }?.reminders.first)

  // Stored reminder instants carry millisecond precision; compare instants.
  let parser = ISO8601DateFormatter()
  parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
  #expect(parser.date(from: reminder.reminderAt) == reminderDate)

  let removed = await store.removeReminder(taskID: task.id, reminder: reminder)

  #expect(removed)
  #expect(store.snapshot.today.tasks.first { $0.id == task.id }?.reminders.isEmpty == true)
  #expect(store.errorMessage == nil)
}

@MainActor
@Test
func mobileStoreReminderMutationsDoNotReloadPlanningSnapshots() async throws {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  let store = MobileStore(core: core, todayString: { "2026-05-23" })

  await store.refresh()
  let listLoads = core.loadListsCallCount
  let habitLoads = core.loadHabitsCallCount
  let calendarLoads = core.loadCalendarTimelineCallCount
  let task = try #require(store.snapshot.today.tasks.first)
  let reminderDate = Date(timeIntervalSince1970: 1_779_494_400)

  try await store.addReminder(taskID: task.id, date: reminderDate)

  #expect(core.loadListsCallCount == listLoads)
  #expect(core.loadHabitsCallCount == habitLoads)
  #expect(core.loadCalendarTimelineCallCount == calendarLoads)
  let storedReminderAt = try #require(store.resolveTask(task.id)?.reminders.first?.reminderAt)
  let reminderParser = ISO8601DateFormatter()
  reminderParser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
  #expect(reminderParser.date(from: storedReminderAt) == reminderDate)
  #expect(store.errorMessage == nil)
}

@MainActor
@Test
func mobileStoreSchedulesTaskRemindersOutsideStaleTodaySnapshot() async throws {
  let scheduler = RecordingTaskReminderScheduler()
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(
    core: core,
    taskReminderScheduler: scheduler
  )

  await store.refresh()
  let created = try await core.createTask(title: "Mobile scheduled stale outside task", notes: "")
  let reminderAt = LorvexDateFormatters.iso8601.string(from: Date(timeIntervalSinceNow: 3600))
  _ = try await core.setTaskReminders(taskID: created.id, reminderAts: [reminderAt])
  #expect(store.snapshot.today.tasks.contains { $0.id == created.id } == false)

  await store.rescheduleReminders()

  #expect(await scheduler.lastScheduledIDs().contains(created.id))
}

@MainActor
@Test
func mobileStoreReminderSchedulingUsesReminderBoundedTaskQuery() async throws {
  let scheduler = RecordingTaskReminderScheduler()
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  let store = MobileStore(
    core: core,
    taskReminderScheduler: scheduler
  )

  await store.refresh()
  let created = try await core.preview.createTask(title: "Mobile reminder bounded query", notes: "")
  let reminderAt = LorvexDateFormatters.iso8601.string(from: Date(timeIntervalSinceNow: 3600))
  _ = try await core.preview.setTaskReminders(taskID: created.id, reminderAts: [reminderAt])
  core.listTasksCallCount = 0
  core.upcomingReminderTaskCallCount = 0

  await store.rescheduleReminders()

  #expect(core.upcomingReminderTaskCallCount == 1)
  #expect(core.listTasksCallCount == 0)
  #expect(await scheduler.lastScheduledIDs().contains(created.id))
}

@MainActor
@Test
func mobileStoreBadgeCountsTasksOutsideStaleTodaySnapshot() async throws {
  let recorder = RecordingBadgeSetter()
  let core = try await makeSeededInMemoryCore()
  let logicalDay = try #require(try await core.loadToday().logicalDay)
  let store = MobileStore(
    core: core,
    setBadge: { count in await recorder.set(count) },
    todayString: { logicalDay }
  )

  await store.refresh()
  var created = try await core.createTask(title: "Mobile badge stale outside task", notes: "")
  let today = try #require(PlannedDayBridge.storageDate(forLogicalDay: logicalDay))
  created = try await core.updateTask(
    id: created.id,
    title: created.title,
    notes: created.notes,
    priority: created.priority,
    estimatedMinutes: created.estimatedMinutes,
    plannedDate: today,
    tags: created.tags,
    dependsOn: created.dependsOn)
  #expect(store.snapshot.today.tasks.contains { $0.id == created.id } == false)

  await store.updateBadge()

  let actionableTasks = try await core.loadWidgetStatsSource().actionableTasks
  #expect(
    await recorder.lastCount()
      == BadgeCoordinator.badgeCount(
        tasks: actionableTasks,
        today: logicalDay))
  #expect(
    (await recorder.lastCount() ?? 0)
      > BadgeCoordinator.badgeCount(
        tasks: store.snapshot.today.tasks,
        today: logicalDay))
}

@MainActor
@Test
func mobileStorePostMutationBadgeUsesCanonicalUncappedCount() async throws {
  let recorder = RecordingBadgeSetter()
  let core = try makeInMemoryCore()
  let store = MobileStore(
    core: core,
    setBadge: { count in await recorder.set(count) },
    todayString: { "2026-05-23" }
  )

  // Seed 12 tasks planned today. The badge must come from the uncapped
  // actionable source rather than from the Today snapshot: the snapshot is the
  // day's plan, and only the uncapped source is a due-count of every task.
  let today = try #require(
    Calendar(identifier: .gregorian).date(
      from: DateComponents(
        timeZone: TimeZone(secondsFromGMT: 0), year: 2026, month: 5, day: 23)))
  var ids: [LorvexTask.ID] = []
  for index in 0..<12 {
    let created = try await core.createTask(title: "Badge task \(index)", notes: "")
    let planned = try await core.updateTask(
      id: created.id,
      title: created.title,
      notes: created.notes,
      priority: created.priority,
      estimatedMinutes: created.estimatedMinutes,
      plannedDate: today,
      tags: created.tags,
      dependsOn: created.dependsOn)
    ids.append(planned.id)
  }

  await store.refresh()
  #expect(store.snapshot.today.tasks.count == 12)  // the day pool is uncapped

  // Complete one task through the mutation path (`mutateTaskReturningToday`),
  // whose post-mutation badge update now routes through the canonical source.
  #expect(await store.completeTask(ids[0]))

  let actionable = try await core.loadWidgetStatsSource().actionableTasks
  let canonical = BadgeCoordinator.badgeCount(tasks: actionable, today: "2026-05-23")
  #expect(canonical == 11)  // 12 planned today, one now completed
  #expect(await recorder.lastCount() == canonical)
}

/// A reminder in the iPhone task detail is named the way the task's rows name
/// a day, in the product time zone; an unreadable stored time shows as stored.
@MainActor
@Test
func mobileReminderRowNamesTheDayAndTheTimeInTheProductZone() throws {
  let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
  // 00:30 UTC on Sunday, October 4 is 9:30 that morning in Tokyo.
  let reminder = TaskReminder(id: "r", reminderAt: "2026-10-04T00:30:00Z", status: nil)
  let instant = try #require(TaskReminderDateTime.instant(from: reminder.reminderAt))
  let time = TaskReminderDateTime.displayTimeString(from: instant, timeZone: tokyo)

  #expect(MobileReminderRow.title(reminder, logicalDay: "2026-10-03", timeZone: tokyo) == "Tomorrow, \(time)")
  #expect(MobileReminderRow.title(reminder, logicalDay: "2026-09-30", timeZone: tokyo) == "Sunday, \(time)")
  #expect(MobileReminderRow.title(reminder, logicalDay: "2026-08-01", timeZone: tokyo) == "Oct 4, \(time)")
  let unreadable = TaskReminder(id: "x", reminderAt: "not a time", status: nil)
  #expect(MobileReminderRow.title(unreadable, logicalDay: "2026-10-03", timeZone: tokyo) == "not a time")
}

@MainActor
@Test
func mobileReminderSubmissionKeepsThePickerOpenUntilItsFirstSuccessfulWrite() async {
  let submission = MobileReminderSubmission()
  let moment = Date(timeIntervalSince1970: 1_779_494_400)
  let choice = moment.addingTimeInterval(60)
  var attempts: [Date] = []
  var dismissals = 0

  await submission.submit(
    choice, now: moment,
    save: { date in
      attempts.append(date)
      #expect(submission.pending)
      // A second tap before the store has replied must not create a duplicate.
      await submission.submit(
        choice, now: moment,
        save: { duplicate in
          attempts.append(duplicate)
        }, dismiss: { dismissals += 1 })
      throw MobileReminderRefusal(reason: "The task is gone.")
    }, dismiss: { dismissals += 1 })
  #expect(attempts == [choice])
  #expect(dismissals == 0)
  #expect(submission.refusal == MobileReminderRefusal(reason: "The task is gone."))
  #expect(!submission.pending)

  await submission.submit(
    choice, now: moment,
    save: { attempts.append($0) }, dismiss: { dismissals += 1 })
  #expect(attempts == [choice, choice])
  #expect(submission.refusal == nil)
  #expect(dismissals == 1)
}

@MainActor
@Test
func mobileReminderSubmissionRejectsASelectionThatExpiredWhileEditing() async {
  let submission = MobileReminderSubmission()
  let date = Date(timeIntervalSince1970: 1_779_494_400)
  for delay in [0.0, 30.0] {
    await submission.submit(
      date, now: date.addingTimeInterval(delay),
      save: { _ in Issue.record("An expired reminder would never fire") },
      dismiss: { Issue.record("The user needs to pick a later time") })
    #expect(submission.refusal == MobileReminderRefusal())
    #expect(!submission.pending)
  }
}
