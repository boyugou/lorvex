import Foundation
import LorvexCore
import Testing

@testable import LorvexSystemIntents

/// A saved shortcut keeps the id of one occurrence of a repeating task.
@Suite("Shortcuts that act on a repeating task")
struct AppIntentRepeatingTaskTests {
  /// The core's clock, which a test moves to the next day.
  private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var instant = seedMorningWallClock()()
    var now: Date { lock.withLock { instant } }
    func sleepOneNight() { lock.withLock { instant.addTimeInterval(24 * 3600) } }
  }

  /// A daily task due on the core's today.
  private func dailyTask(core: any LorvexCoreServicing) async throws -> LorvexTask {
    let today = try await core.getSessionContext().date
    return try await core.createTask(
      TaskCreateDraft(
        title: "Water plants", dueDate: LorvexDateFormatters.ymdUTC.date(from: today),
        recurrence: TaskRecurrenceRule(freq: .daily, interval: 1)))
  }

  @Test("the id of yesterday's occurrence completes today's, and tomorrow's stays open")
  func completingFollowsTheSeries() async throws {
    let clock = Clock()
    let core = try await makeSeededInMemoryCore(wallClock: { clock.now })
    let stored = try await dailyTask(core: core)
    _ = try await core.completeTask(id: stored.id)
    let sameDay = try await LorvexTaskIntentRunner.currentOccurrence(
      of: stored.id, dueOnly: true, core: core)
    #expect(sameDay.id == stored.id, "a second run on the same day leaves tomorrow's alone")

    clock.sleepOneNight()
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
    let stored = try await dailyTask(core: core)
    _ = try await core.completeTask(id: stored.id)

    let next = try await LorvexTaskIntentRunner.currentOccurrence(
      of: stored.id, dueOnly: false, core: core)
    #expect(next.id != stored.id)
    #expect(LorvexTaskIntentRunner.finishedReply(for: next) == nil)
  }

  @Test("an occurrence started ahead of its day is the one a shortcut completes")
  func aStartedOccurrenceCounts() async throws {
    let core = try await makeSeededInMemoryCore()
    let stored = try await dailyTask(core: core)
    _ = try await core.completeTask(id: stored.id)
    let tomorrow = try #require(try await core.openOccurrence(inSeriesOf: stored.id))
    _ = try await LorvexTaskIntentRunner.startTask(id: tomorrow.id, core: core)

    let current = try await LorvexTaskIntentRunner.currentOccurrence(
      of: stored.id, dueOnly: true, core: core)
    #expect(current.id == tomorrow.id)
    #expect(LorvexTaskIntentRunner.finishedReply(for: current) == nil)
  }

  /// Notes, a checklist item or a change of details written to the finished
  /// occurrence were confirmed and seen nowhere.
  @Test("an action that changes a task goes through the occurrence it stands for now")
  func everyWritingActionFollowsTheSeries() throws {
    let folder = URL(filePath: #filePath).deletingLastPathComponent()
      .appending(path: "../../Sources/LorvexSystemIntents").standardizedFileURL
    // Reading and opening show the occurrence that was chosen, and reopening is about the finished one.
    let namesTheStoredOne = [
      "OpenLorvexTaskIntent.swift", "ReadLorvexTaskIntent.swift",
      "ReadLorvexLinkedEventsForTaskIntent.swift", "ReopenLorvexTaskIntent.swift",
    ]
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
      .filter { $0.hasSuffix("Intent.swift") && !namesTheStoredOne.contains($0) }
    var followed = 0
    for file in files {
      let source = try String(contentsOf: folder.appending(path: file), encoding: .utf8)
      let uses = source.components(separatedBy: "task.id").count - 1
      guard uses > 0 else { continue }
      #expect(uses == 1 && source.contains("currentOccurrence(of: task.id, dueOnly:"), "\(file)")
      // A finished task with no next occurrence has nothing left to repeat, and was answered as if it did.
      if file.contains("Recurrence") { #expect(source.contains("finishedReply(for: current)"), "\(file)") }
      followed += 1
    }
    #expect(followed >= 14)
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
    let clock = Clock()
    let core = try await makeSeededInMemoryCore(wallClock: { clock.now })
    let repeating = try await dailyTask(core: core)
    _ = try await core.completeTask(id: repeating.id)
    clock.sleepOneNight()
    let today = try #require(try await core.openOccurrence(inSeriesOf: repeating.id))
    let once = try await core.createTask(title: "Post the letter", notes: "")
    let missing = "0192f3a1-7c4b-7def-9abc-1234567890ab"

    let result = try await LorvexTaskIntentRunner.batchCompleteTasks(
      taskIDs: [repeating.id, once.id, missing], core: core)
    #expect(result.changedIDs == [today.id, once.id])
    #expect(result.skipped == [missing])
  }

  @Test("a saved selection moves the occurrences that are still open")
  func batchMoveFollowsTheSeries() async throws {
    let core = try await makeSeededInMemoryCore()
    let garden = try await core.createList(name: "Garden", description: nil)
    let stored = try await dailyTask(core: core)
    _ = try await core.completeTask(id: stored.id)

    let moved = try await LorvexTaskIntentRunner.batchMoveTasks(
      taskIDs: [stored.id], listID: garden.id, core: core)
    let next = try #require(try await core.openOccurrence(inSeriesOf: stored.id))
    #expect(moved.map(\.id) == [next.id])
    #expect(next.listID == garden.id)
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
