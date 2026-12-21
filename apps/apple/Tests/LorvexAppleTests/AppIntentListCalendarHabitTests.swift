import AppIntents
import Foundation
import LorvexCore
import LorvexSystemIntents
import Testing
import UniformTypeIdentifiers

@testable import LorvexApple
@testable import LorvexSystemIntents

@Test
func createListIntentPerformThrowsOnBlankName() async throws {
  let intent = CreateLorvexListIntent(name: "   ")
  await #expect(throws: AppIntentError.self) {
    _ = try await intent.perform()
  }
}

@Test
func updateListIntentPerformThrowsOnBlankListID() async throws {
  let intent = UpdateLorvexListIntent(
    list: LorvexListEntity(id: "   ", name: "", openCount: 0, totalCount: 0),
    name: "Inbox"
  )
  await #expect(throws: LorvexIntentFailure.self) {
    _ = try await intent.perform()
  }
}

@Test
func updateCalendarEventIntentPerformThrowsOnBlankEventID() async throws {
  let intent = UpdateLorvexCalendarEventIntent(
    event: LorvexCalendarEventEntity(
      id: "   ", title: "", startDate: "", startTime: nil, endTime: nil, allDay: false),
    title: "Planning"
  )
  await #expect(throws: LorvexIntentFailure.self) {
    _ = try await intent.perform()
  }
}

@Test
func calendarExtendedIntentPerformThrowsOnInvalidInputs() async throws {
  let blankTask = LorvexTaskEntity(id: "   ", title: "", status: "")
  let blankEvent = LorvexCalendarEventEntity(
    id: "   ", title: "", startDate: "", startTime: nil, endTime: nil, allDay: false)
  await #expect(throws: AppIntentError.self) {
    _ = try await SearchLorvexCalendarEventsIntent(query: "   ").perform()
  }
  await #expect(throws: LorvexIntentFailure.self) {
    _ = try await ReadLorvexLinkedEventsForTaskIntent(task: blankTask).perform()
  }
  await #expect(throws: LorvexIntentFailure.self) {
    _ = try await ReadLorvexLinkedTasksForEventIntent(event: blankEvent).perform()
  }
}

@Test
func deleteCalendarEventIntentPerformThrowsOnBlankEventID() async throws {
  // DeleteLorvexCalendarEventIntent confirms before validating, so perform()
  // surfaces the confirmation gate rather than a core error in a unit test.
  let intent = DeleteLorvexCalendarEventIntent(
    event: LorvexCalendarEventEntity(
      id: "   ", title: "", startDate: "", startTime: nil, endTime: nil, allDay: false)
  )
  await #expect(throws: (any Error).self) {
    _ = try await intent.perform()
  }
}

@Test
func completeHabitIntentPerformThrowsOnBlankHabitID() async throws {
  let intent = CompleteLorvexHabitIntent(
    habit: LorvexHabitEntity(id: "   ", name: "", completionsToday: 0, targetCount: 1))
  await #expect(throws: LorvexIntentFailure.self) {
    _ = try await intent.perform()
  }
}

@Test("A check-in short of the day's target is answered with the count, the last one as completed")
func completeHabitReplyNamesAPartialCheckIn() async throws {
  let core = try makeInMemoryCore()
  var habit = try await core.createHabit(name: "Stretch", cue: nil, targetCount: 2)
  habit.completionsToday = 1
  let partial = String(localized: CompleteLorvexHabitIntent.reply(for: habit, isToday: true))
  #expect(partial.contains("1/2"))

  let otherDay = String(localized: CompleteLorvexHabitIntent.reply(for: habit, isToday: false))
  habit.completionsToday = 2
  let done = String(localized: CompleteLorvexHabitIntent.reply(for: habit, isToday: true))
  #expect(done == otherDay)
  #expect(done.contains(habit.name))
}

@Test
func habitExtendedIntentPerformThrowsOnInvalidInputs() async throws {
  let blankHabit = LorvexHabitEntity(
    id: "   ", name: "", completionsToday: 0, targetCount: 1)
  await #expect(throws: LorvexIntentFailure.self) {
    _ = try await ReadLorvexHabitCompletionsIntent(habit: blankHabit).perform()
  }
  await #expect(throws: LorvexIntentFailure.self) {
    _ = try await ReadLorvexHabitStatsIntent(habit: blankHabit).perform()
  }
  await #expect(throws: LorvexIntentFailure.self) {
    _ = try await BatchCompleteLorvexHabitsIntent(habits: []).perform()
  }
  await #expect(throws: LorvexIntentFailure.self) {
    _ = try await ReadLorvexHabitRemindersIntent(habit: blankHabit).perform()
  }
  await #expect(throws: LorvexIntentFailure.self) {
    _ = try await AddLorvexHabitReminderIntent(habit: blankHabit, reminderTime: .now).perform()
  }
  let blankReminder = LorvexHabitReminderEntity(
    id: "   ", habitID: "   ", habitName: "", reminderTime: "09:00", enabled: true)
  await #expect(throws: AppIntentError.self) {
    _ = try await UpdateLorvexHabitReminderIntent(reminder: blankReminder).perform()
  }
  await #expect(throws: LorvexIntentFailure.self) {
    _ = try await UpdateLorvexHabitReminderIntent(reminder: blankReminder, enabled: false).perform()
  }
}

@Test
func updateHabitIntentPerformThrowsOnBlankHabitID() async throws {
  let intent = UpdateLorvexHabitIntent(
    habit: LorvexHabitEntity(
      id: "   ", name: "", completionsToday: 0, targetCount: 1),
    name: "Read"
  )
  await #expect(throws: LorvexIntentFailure.self) {
    _ = try await intent.perform()
  }
}

@Test
func deleteHabitIntentPerformThrowsOnBlankHabitID() async throws {
  // DeleteLorvexHabitIntent confirms before validating, so perform() surfaces the
  // confirmation gate rather than a core error in a unit test.
  let intent = DeleteLorvexHabitIntent(
    habit: LorvexHabitEntity(
      id: "   ", name: "", completionsToday: 0, targetCount: 1)
  )
  await #expect(throws: (any Error).self) {
    _ = try await intent.perform()
  }
}
