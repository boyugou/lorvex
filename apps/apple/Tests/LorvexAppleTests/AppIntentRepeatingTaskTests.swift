import Foundation
import LorvexCore
import Testing

@testable import LorvexSystemIntents

/// A saved shortcut keeps the id of one occurrence of a repeating task.
@Suite("Shortcuts that act on a repeating task")
struct AppIntentRepeatingTaskTests {
  /// A daily task whose first occurrence is due `days` from today.
  private func dailyTask(
    dueIn days: Int, core: any LorvexCoreServicing
  ) async throws -> LorvexTask {
    let today = try await core.getSessionContext().date
    let due = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: days))
    return try await core.createTask(
      TaskCreateDraft(
        title: "Water plants", dueDate: LorvexDateFormatters.ymdUTC.date(from: due),
        recurrence: TaskRecurrenceRule(freq: .daily, interval: 1)))
  }

  @Test("the id of yesterday's occurrence completes today's, and tomorrow's stays open")
  func completingFollowsTheSeries() async throws {
    let core = try await makeSeededInMemoryCore()
    let stored = try await dailyTask(dueIn: -1, core: core)
    _ = try await core.completeTask(id: stored.id)

    let today = try await LorvexTaskIntentRunner.currentOccurrence(
      of: stored.id, dueOnly: true, core: core)
    #expect(today.id != stored.id)
    #expect(today.status == .open)
    _ = try await LorvexTaskIntentRunner.completeTask(id: today.id, core: core)

    let again = try await LorvexTaskIntentRunner.currentOccurrence(
      of: stored.id, dueOnly: true, core: core)
    #expect(again.id == stored.id)
    let reply = try #require(LorvexTaskIntentRunner.finishedReply(for: again))
    #expect(String(localized: reply) == "“Water plants” is already done.")

    let tomorrow = try #require(try await core.openOccurrence(inSeriesOf: stored.id))
    #expect(tomorrow.status == .open)
  }

  @Test("a plan or a reminder goes to the next occurrence, whatever its day")
  func planningReachesALaterOccurrence() async throws {
    let core = try await makeSeededInMemoryCore()
    let stored = try await dailyTask(dueIn: 0, core: core)
    _ = try await core.completeTask(id: stored.id)

    let next = try await LorvexTaskIntentRunner.currentOccurrence(
      of: stored.id, dueOnly: false, core: core)
    #expect(next.id != stored.id)
    #expect(LorvexTaskIntentRunner.finishedReply(for: next) == nil)
  }

  @Test("a finished task that does not repeat is answered as finished")
  func finishedTasksAreNamed() async throws {
    let core = try await makeSeededInMemoryCore()
    let done = try await core.createTask(title: "Post the letter", notes: "")
    _ = try await core.completeTask(id: done.id)
    let canceled = try await core.createTask(title: "Book the flight", notes: "")
    _ = try await core.cancelTask(id: canceled.id)

    var replies: [String] = []
    for id in [done.id, canceled.id] {
      let task = try await LorvexTaskIntentRunner.currentOccurrence(
        of: id, dueOnly: false, core: core)
      #expect(task.id == id)
      replies.append(String(localized: try #require(LorvexTaskIntentRunner.finishedReply(for: task))))
    }
    #expect(replies == ["“Post the letter” is already done.", "“Book the flight” was cancelled."])
  }

  @Test("a saved selection completes what its tasks have become")
  func batchCompletionFollowsTheSeries() async throws {
    let core = try await makeSeededInMemoryCore()
    let repeating = try await dailyTask(dueIn: -1, core: core)
    _ = try await core.completeTask(id: repeating.id)
    let today = try #require(try await core.openOccurrence(inSeriesOf: repeating.id))
    let once = try await core.createTask(title: "Post the letter", notes: "")
    let missing = "0192f3a1-7c4b-7def-9abc-1234567890ab"

    let result = try await LorvexTaskIntentRunner.batchCompleteTasks(
      taskIDs: [repeating.id, once.id, missing], core: core)
    #expect(result.changedIDs == [today.id, once.id])
    #expect(result.skipped == [missing])
  }

  @Test("checking in several habits reports which of them took a check-in")
  func habitBatchReportsItsReceipt() async throws {
    let core = try await makeSeededInMemoryCore()
    let water = try await core.createHabit(name: "Water", cue: nil, targetCount: 8)
    let stretch = try await core.createHabit(name: "Stretch", cue: nil, targetCount: 1)
    let today = try await core.getSessionContext().date
    _ = try await core.batchCompleteHabits(ids: [stretch.id], date: today)

    let receipt = try await LorvexTaskIntentRunner.batchCompleteHabits(
      habitIDs: [water.id, stretch.id], core: core)
    #expect(receipt.completedIDs == [water.id])
    #expect(receipt.alreadyCompleteIDs == [stretch.id])
  }
}
