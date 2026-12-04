import Foundation
import LorvexDomain
import Testing

@testable import LorvexApple
@testable import LorvexCore
@testable import LorvexMobile

/// The reminder re-plan both app shells run (`ReminderReplan`): which kinds of
/// pending notifications a pass replaces, what a failed read leaves alone, and
/// which reports each shell keeps.
@Suite("Reminder re-plan")
struct ReminderReplanTests {
  private actor TaskSchedulerSpy: TaskReminderScheduling {
    private(set) var replacements: [[ScheduledTaskReminder]] = []
    let report: TaskReminderScheduleReport?

    init(report: TaskReminderScheduleReport? = nil) {
      self.report = report
    }

    func scheduleReminders(_ reminders: [ScheduledTaskReminder]) async -> TaskReminderScheduleReport {
      replacements.append(reminders)
      return report ?? .scheduled(reminders.count)
    }
  }

  private actor HabitSchedulerSpy: HabitReminderScheduling {
    private(set) var replacements: [[DueHabitReminderOccurrence]] = []
    func replaceScheduledHabitReminders(
      for occurrences: [DueHabitReminderOccurrence]
    ) async -> TaskReminderScheduleReport {
      replacements.append(occurrences)
      return .scheduled(occurrences.count)
    }
  }

  private actor PausingTaskScheduler: TaskReminderScheduling {
    let firstReplacement = ReviewGate()
    let now: Date
    private var beganFirstReplacement = false
    private(set) var appliedReminders: [[ScheduledTaskReminder]] = []

    init(now: Date) { self.now = now }

    nonisolated func candidates(for tasks: [LorvexTask], includeNotes: Bool) -> [ScheduledTaskReminder] {
      ScheduledTaskReminder.reminders(for: tasks, now: now, includeNotes: includeNotes)
    }

    func scheduleReminders(_ reminders: [ScheduledTaskReminder]) async -> TaskReminderScheduleReport {
      if !beganFirstReplacement {
        beganFirstReplacement = true
        await firstReplacement.hold()
      }
      appliedReminders.append(reminders)
      return .scheduled(reminders.count)
    }
  }

  private static let source = "test.reminders.schedule"

  /// A stub over a seeded core holding a habit with a daily 08:00 reminder, so
  /// a healthy habit read has occurrences to arm.
  private static func makeCore() async throws -> StubCoreService {
    let preview = try await makeSeededInMemoryCore()
    let habit = try await preview.createHabit(name: "Stretch", cue: nil, targetCount: 1)
    _ = try await preview.upsertHabitReminderPolicy(
      id: habit.id,
      policy: HabitReminderPolicy(
        id: "", habitID: habit.id, habitName: habit.name,
        reminderTime: "08:00", enabled: true, createdAt: "", updatedAt: ""))
    return StubCoreService(preview: preview)
  }

  private static func run(
    _ core: any LorvexCoreServicing, _ tasks: TaskSchedulerSpy, _ habits: HabitSchedulerSpy
  ) async -> ReminderReplan.Outcome {
    await ReminderReplan.run(
      core: core, taskScheduler: tasks, habitScheduler: habits, includeTaskNotes: false,
      setupCompleted: true, authorizationStatus: { .authorized }, now: { Date() },
      diagnosticSource: source)
  }

  private static func loggedFailures(_ core: StubCoreService, source: String) async throws -> Int {
    let logs = try await core.loadRecentLogs(
      limit: 50, offset: 0, since: nil, levels: nil, sources: nil, redact: false)
    return logs.entries.filter { $0.origin == source }.count
  }

  @Test("A healthy pass replaces both kinds and logs nothing")
  func healthyPass() async throws {
    let core = try await Self.makeCore()
    let tasks = TaskSchedulerSpy()
    let habits = HabitSchedulerSpy()

    let outcome = await Self.run(core, tasks, habits)

    #expect(await tasks.replacements.count == 1)
    let armed = try #require(await habits.replacements.first)
    #expect(!armed.isEmpty)
    #expect(outcome.taskReport.status == .scheduled)
    #expect(outcome.habitReport?.status == .scheduled)
    #expect(try await Self.loggedFailures(core, source: Self.source) == 0)
  }

  @Test("A retained request keeps its delivery receipt after an add failure")
  func retainedRequestStaysArmed() async throws {
    let now = Date()
    let core = try await makeSeededInMemoryCore(wallClock: { now })
    let fireDate = now.addingTimeInterval(3_600)
    let timestamp = LorvexDateFormatters.iso8601.string(from: fireDate)
    let retainedTask = try await core.createTask(title: "Retained", notes: "")
    let refusedTask = try await core.createTask(title: "Refused", notes: "")
    let retained = try #require(try await core.addTaskReminder(
      taskID: retainedTask.id, reminderAt: timestamp).reminders.first)
    let refused = try #require(try await core.addTaskReminder(
      taskID: refusedTask.id, reminderAt: timestamp).reminders.first)
    try await core.replaceArmedTaskReminders(reminderIDs: [retained.id], asOf: now)

    var report = TaskReminderScheduleReport.failed(
      scheduledCount: 0, requestedCount: 2, error: CancellationError())
    report.retainedRequestIDs = [ScheduledTaskReminder.identifierPrefix + retained.id]
    let tasks = TaskSchedulerSpy(report: report)
    _ = await Self.run(core, tasks, HabitSchedulerSpy())

    let afterFire = fireDate.addingTimeInterval(1)
    #expect(try await core.markDueTaskRemindersDelivered(asOf: afterFire) == 1)
    let due = try await core.getDueTaskReminders(
      asOf: LorvexDateFormatters.iso8601.string(from: afterFire), limit: 20)
    #expect(due.map(\.id) == [refused.id])
  }

  @Test("A failed task read stops the pass before either kind is replaced")
  func failedTaskRead() async throws {
    let core = try await Self.makeCore()
    core.upcomingReminderTasksError = .unsupportedOperation("task read boom")
    let tasks = TaskSchedulerSpy()
    let habits = HabitSchedulerSpy()

    let outcome = await Self.run(core, tasks, habits)

    // A partial or snapshot task list would cancel every reminder it leaves
    // out, so nothing is replaced at all.
    #expect(await tasks.replacements.isEmpty)
    #expect(await habits.replacements.isEmpty)
    #expect(outcome.taskReport.status == .failed)
    #expect(outcome.habitReport == nil)
    #expect(try await Self.loggedFailures(core, source: Self.source) == 1)
  }

  @Test("A failed habit read re-plans tasks and keeps the pending habit notifications")
  func failedHabitRead() async throws {
    let core = try await Self.makeCore()
    core.dueHabitReminderOccurrencesError = .unsupportedOperation("habit read boom")
    let tasks = TaskSchedulerSpy()
    let habits = HabitSchedulerSpy()

    let outcome = await Self.run(core, tasks, habits)

    #expect(await tasks.replacements.count == 1)
    #expect(await habits.replacements.isEmpty)
    #expect(outcome.taskReport.status == .scheduled)
    #expect(outcome.habitReport?.status == .failed)
    #expect(try await Self.loggedFailures(core, source: Self.source) == 1)
  }

  @MainActor
  @Test("The Mac keeps its habit notifications on a failed habit read and logs it")
  func macFailedHabitRead() async throws {
    let core = try await Self.makeCore()
    core.dueHabitReminderOccurrencesError = .unsupportedOperation("habit read boom")
    let habits = RecordingHabitReminderScheduler()
    let suiteName = "ReminderReplanTests.mac.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let store = AppStore(core: core, habitReminderScheduler: habits, defaults: defaults)

    await store.rescheduleReminders()

    #expect(await habits.replacements().isEmpty)
    #expect(store.lastHabitReminderScheduleReport.status == .failed)
    #expect(try await Self.loggedFailures(core, source: "macos.reminders.schedule") == 1)
  }

  @MainActor
  @Test("A Mac pass that stops at the task read keeps the previous habit report")
  func macFailedTaskReadKeepsHabitReport() async throws {
    let core = try await Self.makeCore()
    let suiteName = "ReminderReplanTests.macTask.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let store = AppStore(
      core: core, habitReminderScheduler: RecordingHabitReminderScheduler(), defaults: defaults)
    await store.rescheduleReminders()
    let habitReport = store.lastHabitReminderScheduleReport
    #expect(habitReport.status == .scheduled)

    core.upcomingReminderTasksError = .unsupportedOperation("task read boom")
    await store.rescheduleReminders()

    #expect(store.lastTaskReminderScheduleReport.status == .failed)
    #expect(store.lastHabitReminderScheduleReport == habitReport)
  }

  @MainActor
  @Test("The phone keeps its task reminders on a failed task read instead of re-planning from Today")
  func phoneFailedTaskRead() async throws {
    let core = try await Self.makeCore()
    core.upcomingReminderTasksError = .unsupportedOperation("task read boom")
    let tasks = TaskSchedulerSpy()
    let store = MobileStore(core: core, taskReminderScheduler: tasks)

    await store.rescheduleReminders()

    #expect(await tasks.replacements.isEmpty)
    #expect(store.lastTaskReminderScheduleReport.status == .failed)
    #expect(try await Self.loggedFailures(core, source: "ios.reminders.schedule") == 1)
  }

  @MainActor
  @Test("A later re-plan wins over stale cancellations and notification text", arguments: [false, true])
  func concurrentCancellationWins(mobile: Bool) async throws {
    let now = Date()
    let core = try SwiftLorvexCoreService.inMemory(wallClock: { now })
    _ = try await core.setPreference(key: "timezone", value: "America/Los_Angeles")
    let task = try await core.createTask(title: "Check the door", notes: "")
    let fireAt = LorvexDateFormatters.iso8601.string(from: now.addingTimeInterval(3_600))
    let reminder = try #require(try await core.addTaskReminder(
      taskID: task.id, reminderAt: fireAt).reminders.first)
    let privateNotes = "Private notes on the lock screen"
    let keptTask = try await core.createTask(title: "Check the mail", notes: privateNotes)
    let keptReminder = try #require(try await core.addTaskReminder(
      taskID: keptTask.id, reminderAt: fireAt).reminders.first)
    _ = try await core.setPreference(key: PreferenceKeys.prefNotificationShowTaskNotes, value: "true")
    let scheduler = PausingTaskScheduler(now: now)
    let suiteName = "ReminderReplanTests.concurrent.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let mac = AppStore(core: core, taskReminderScheduler: scheduler, now: { now }, defaults: defaults)
    let phone = MobileStore(core: core, taskReminderScheduler: scheduler, now: { now }, defaults: defaults)
    let flight = mobile ? phone.reminderReplanFlight : mac.reminderReplanFlight

    func replan() async {
      if mobile { await phone.rescheduleReminders() }
      else { await mac.rescheduleReminders() }
    }

    let first = Task { await replan() }
    await scheduler.firstReplacement.waitUntilHeld()
    // Release the first pass even if mutating the fixture throws.
    defer { Task { await scheduler.firstReplacement.release() } }
    _ = try await core.removeTaskReminder(taskID: task.id, reminderID: reminder.id)
    let later = Task {
      if mobile { return await phone.saveShowTaskNotesInNotificationsPreference(false) }
      return await mac.saveShowTaskNotesInNotificationsPreference(false)
    }
    for _ in 0..<300 {
      if flight.isPendingRerun { break }
      if await !scheduler.appliedReminders.isEmpty { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(flight.isPendingRerun)
    #expect(await scheduler.appliedReminders.isEmpty)

    await scheduler.firstReplacement.release()
    #expect(await later.value)
    await first.value

    let applied = await scheduler.appliedReminders
    #expect(applied.count == 2)
    #expect(Set(applied.first?.map(\.reminderID) ?? []) == [reminder.id, keptReminder.id])
    #expect(applied.first?.contains { $0.body == privateNotes } == true)
    #expect(applied.last?.map(\.reminderID) == [keptReminder.id])
    #expect(applied.last?.first?.body != privateNotes)
    let finalReport = mobile ? phone.lastTaskReminderScheduleReport : mac.lastTaskReminderScheduleReport
    #expect(finalReport == .scheduled(1))
  }
}
