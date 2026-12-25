import GRDB
import XCTest

@testable import LorvexCore

/// Undoing an assistant's update to a list, a habit or a memory follows the rule for tasks: a field
/// goes back to its earlier value as long as it still holds what the change set.
final class UndoAICatalogChangeTests: XCTestCase {
  private func assist<Value: Sendable>(
    _ tool: String, _ write: @Sendable () async throws -> Value
  ) async throws -> Value {
    try await SwiftLorvexCoreService.$currentInitiator.withValue(
      SwiftLorvexCoreService.ChangelogInitiator.assistant
    ) {
      try await SwiftLorvexCoreService.$currentMCPTool.withValue(tool) { try await write() }
    }
  }

  /// The newest assistant write, as Assistant Activity offers it for an undo.
  private func newestChangeID(_ service: SwiftLorvexCoreService) async throws -> String? {
    try await service.loadAssistantActivity(limit: 1).entries.first?.items.first?.changeID
  }

  private func assertRefuses(
    _ message: String, _ body: () async throws -> Void, line: UInt = #line
  ) async {
    do {
      try await body()
      XCTFail(message, line: line)
    } catch {}
  }

  func testAListGoesBackExceptWhatWasEditedSince() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let list = try await service.createList(
      name: "Garden", description: "Beds and pots", color: nil, icon: "leaf", aiNotes: nil)
    _ = try await assist("update_list") {
      try await service.updateList(
        id: list.id, name: "Garden 2027", description: .clear, color: "#22C55E", icon: "sun.max", aiNotes: nil)
    }
    let change = try await newestChangeID(service)
    let id = try XCTUnwrap(change)
    _ = try await service.updateList(
      id: list.id, name: "My garden", description: .unset, color: nil, icon: nil, aiNotes: nil)

    let review = try await service.previewAssistantEdit(id: id)
    XCTAssertEqual(review.fields, ["name", "description", "color", "icon"])
    XCTAssertEqual(review.protected, ["name"])
    XCTAssertEqual(review.before.list?.description, "Beds and pots")
    XCTAssertEqual(review.after.list?.color, "#22C55E")
    XCTAssertEqual(review.current.list?.name, "My garden")

    let result = try await service.undoAssistantEdit(review)
    XCTAssertEqual(result?.reverted, ["description", "color", "icon"])
    XCTAssertEqual(result?.kept, ["name"])
    let saved = try await service.getList(id: list.id)
    XCTAssertEqual(saved.name, "My garden")
    XCTAssertEqual(saved.description, "Beds and pots")
    XCTAssertNil(saved.color)
    XCTAssertEqual(saved.icon, "leaf")
  }

  func testAnOutdatedReviewOfAListWritesNothing() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let list = try await service.createList(name: "Trips", description: nil, color: nil, icon: nil, aiNotes: nil)
    _ = try await assist("update_list") {
      try await service.updateList(
        id: list.id, name: "Travel", description: .unset, color: "#3B82F6", icon: nil, aiNotes: nil)
    }
    let change = try await newestChangeID(service)
    let review = try await service.previewAssistantEdit(id: try XCTUnwrap(change))
    _ = try await service.updateList(
      id: list.id, name: "Holidays", description: .unset, color: nil, icon: nil, aiNotes: nil)
    let result = try await service.undoAssistantEdit(review)
    XCTAssertNil(result)
    let saved = try await service.getList(id: list.id)
    XCTAssertEqual(saved.name, "Holidays")
    XCTAssertEqual(saved.color, "#3B82F6")
  }

  func testAHabitsRhythmGoesBackAsOne() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let habit = try await service.createHabit(
      name: "Run", cue: "Shoes by the door", icon: nil, color: nil, targetCount: 1,
      cadence: HabitCadenceInput(frequencyType: "weekly", weekdays: [0, 2, 4]), milestoneTarget: nil)
    _ = try await assist("update_habit") {
      try await service.updateHabit(
        id: habit.id, name: nil, cue: .clear, color: nil, icon: nil, targetCount: 2, archived: true,
        cadence: HabitCadenceInput(frequencyType: "times_per_week", perPeriodTarget: 4), milestoneTarget: .set(30))
    }
    let change = try await newestChangeID(service)
    let id = try XCTUnwrap(change)
    let review = try await service.previewAssistantEdit(id: id)
    XCTAssertEqual(review.fields, ["cue", "rhythm", "milestone_target", "archived"])
    XCTAssertEqual(review.before.habit?.weekdays, [0, 2, 4])
    XCTAssertEqual(review.after.habit?.perPeriodTarget, 4)

    let result = try await service.undoAIChange(changelogID: id)
    XCTAssertEqual(result.reverted, ["cue", "rhythm", "milestone_target", "archived"])
    let habits = try await service.loadHabits(date: "2027-01-06").habits
    let saved = try XCTUnwrap(habits.first { $0.id == habit.id })
    XCTAssertEqual(saved.cue, "Shoes by the door")
    XCTAssertEqual(saved.frequencyType, "weekly")
    XCTAssertEqual(saved.weekdays, [0, 2, 4])
    XCTAssertEqual(saved.targetCount, 1)
    XCTAssertNil(saved.milestoneTarget)
    XCTAssertFalse(saved.archived)

    // A later change to the count alone keeps the whole rhythm.
    _ = try await assist("update_habit") {
      try await service.updateHabit(
        id: habit.id, name: nil, cue: .unset, color: nil, icon: nil, targetCount: nil, archived: nil,
        cadence: .daily, milestoneTarget: .unset)
    }
    let second = try await newestChangeID(service)
    _ = try await service.updateHabit(
      id: habit.id, name: nil, cue: .unset, color: nil, icon: nil, targetCount: 3, archived: nil,
      cadence: nil, milestoneTarget: .unset)
    let kept = try await service.undoAIChange(changelogID: try XCTUnwrap(second))
    XCTAssertEqual(kept.reverted, [])
    XCTAssertEqual(kept.kept, ["rhythm"])
    XCTAssertEqual(kept.subject.habit?.targetCount, 3)
  }

  func testAHabitStaysArchivedWhileAnotherHasItsName() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let habit = try await service.createHabit(name: "Read", cue: nil, targetCount: 1)
    _ = try await assist("update_habit") {
      try await service.updateHabit(
        id: habit.id, name: nil, cue: .unset, color: "#3B82F6", icon: nil, targetCount: nil, archived: true)
    }
    let change = try await newestChangeID(service)
    let id = try XCTUnwrap(change)
    let other = try await service.createHabit(name: "read", cue: nil, targetCount: 1)

    let review = try await service.previewAssistantEdit(id: id)
    XCTAssertEqual(review.fields, ["color", "archived"])
    XCTAssertEqual(review.protected, ["archived"])
    let result = try await service.undoAIChange(changelogID: id)
    XCTAssertEqual(result.reverted, ["color"])
    XCTAssertEqual(result.kept, ["archived"])

    // The name is free again.
    _ = try await service.deleteHabit(id: other.id)
    let again = try await service.undoAIChange(changelogID: id)
    XCTAssertEqual(again.reverted, ["archived"])
    XCTAssertEqual(again.subject.habit?.archived, false)
  }

  func testAHabitKeepsItsNewNameWhileAnotherHasTheEarlierOne() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let habit = try await service.createHabit(name: "Read", cue: nil, targetCount: 1)
    _ = try await assist("update_habit") {
      try await service.updateHabit(
        id: habit.id, name: "Read books", cue: .unset, color: "#3B82F6", icon: nil, targetCount: nil, archived: nil)
    }
    let change = try await newestChangeID(service)
    let id = try XCTUnwrap(change)
    _ = try await service.createHabit(name: "Read", cue: nil, targetCount: 1)

    let review = try await service.previewAssistantEdit(id: id)
    XCTAssertEqual(review.protected, ["name"])
    let result = try await service.undoAssistantEdit(review)
    XCTAssertEqual(result?.reverted, ["color"])
    XCTAssertEqual(result?.kept, ["name"])
    XCTAssertEqual(result?.subject.habit?.name, "Read books")
  }

  func testAMemoryGetsItsTextAndTitleBack() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let long = String(repeating: "Prefers mornings for deep work. ", count: 400)
    _ = try await service.upsertMemory(key: "routines", content: long)
    _ = try await assist("write_memory") {
      try await service.upsertMemory(key: "routines", content: "Prefers evenings.")
    }
    var change = try await newestChangeID(service)
    var result = try await service.undoAIChange(changelogID: try XCTUnwrap(change))
    XCTAssertEqual(result.reverted, ["content"])
    var entries = try await service.loadMemory().entries
    XCTAssertEqual(entries.map(\.content), [long])

    _ = try await assist("rename_memory") {
      try await service.renameMemory(oldKey: "routines", newKey: "work_hours", content: "Nine to five.")
    }
    change = try await newestChangeID(service)
    result = try await service.undoAIChange(changelogID: try XCTUnwrap(change))
    XCTAssertEqual(result.reverted, ["key", "content"])
    entries = try await service.loadMemory().entries
    XCTAssertEqual(entries.map(\.key), ["routines"])
    XCTAssertEqual(entries.map(\.content), [long])
  }

  func testAnEarlierTitleThatIsTakenStaysUnused() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    _ = try await service.upsertMemory(key: "routines", content: "Mornings.")
    _ = try await assist("rename_memory") {
      try await service.renameMemory(oldKey: "routines", newKey: "habits", content: "Evenings.")
    }
    let change = try await newestChangeID(service)
    let id = try XCTUnwrap(change)
    _ = try await service.upsertMemory(key: "routines", content: "Written later.")

    let review = try await service.previewAssistantEdit(id: id)
    XCTAssertEqual(review.restorable, ["content"])
    let result = try await service.undoAIChange(changelogID: id)
    XCTAssertEqual(result.reverted, ["content"])
    XCTAssertEqual(result.kept, ["key"])
    let entries = try await service.loadMemory().entries
    XCTAssertEqual(
      Dictionary(uniqueKeysWithValues: entries.map { ($0.key, $0.content) }),
      ["habits": "Mornings.", "routines": "Written later."])
  }

  func testADeletedMemoryLeavesNoTextBehind() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    _ = try await service.upsertMemory(key: "health", content: "First text")
    _ = try await service.upsertMemory(key: "routines", content: "Mornings")
    _ = try await assist("write_memory") { try await service.upsertMemory(key: "routines", content: "Evenings") }
    _ = try await assist("write_memory") { try await service.upsertMemory(key: "health", content: "Second text") }
    let change = try await newestChangeID(service)
    let id = try XCTUnwrap(change)
    _ = try await service.deleteMemory(key: "health")

    let recorded = try service.read { db in
      try String.fetchAll(
        db, sql: "SELECT COALESCE(before_json, '') || COALESCE(after_json, '') FROM ai_changelog")
    }
    XCTAssertFalse(recorded.contains { $0.contains("First text") || $0.contains("Second text") })
    XCTAssertTrue(recorded.contains { $0.contains("Mornings") && $0.contains("Evenings") })
    await assertRefuses("A deleted memory has nothing to go back to") {
      _ = try await service.undoAIChange(changelogID: id)
    }
  }

  func testOffersNoUndoWhereNothingWentBefore() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    _ = try await assist("write_memory") { try await service.upsertMemory(key: "routines", content: "Mornings") }
    var change = try await newestChangeID(service)
    XCTAssertNil(change)
    let log = try await service.loadAIChangelog(
      limit: 1, offset: nil, entityType: nil, operation: nil, entityID: nil, since: nil)
    XCTAssertEqual(log.entries.map(\.isUndoable), [false])

    let list = try await assist("create_list") {
      try await service.createList(name: "Trips", description: nil, color: nil, icon: nil, aiNotes: nil)
    }
    change = try await newestChangeID(service)
    XCTAssertNil(change)
    // Notes for assistants are shown nowhere in the app, so there is nothing to compare.
    _ = try await assist("update_list") {
      try await service.updateList(
        id: list.id, name: nil, description: .unset, color: nil, icon: nil, aiNotes: "Weekend trips")
    }
    change = try await newestChangeID(service)
    XCTAssertNil(change)
  }

  func testAPersonsOwnChangeIsTheirs() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    // What a person cuts from a memory is not kept in the log.
    _ = try await service.upsertMemory(key: "routines", content: "Mornings")
    _ = try await service.upsertMemory(key: "routines", content: "Evenings")
    _ = try await service.renameMemory(oldKey: "routines", newKey: "hours", content: "Nights")
    let recorded = try service.read { db in
      try Int.fetchOne(
        db, sql: "SELECT COUNT(*) FROM ai_changelog WHERE before_json IS NOT NULL OR after_json IS NOT NULL")
    }
    XCTAssertEqual(recorded, 0)

    let list = try await service.createList(name: "Trips", description: nil, color: nil, icon: nil, aiNotes: nil)
    _ = try await service.updateList(
      id: list.id, name: "Travel", description: .unset, color: nil, icon: nil, aiNotes: nil)
    let id = try service.read { db in
      try String.fetchOne(
        db, sql: "SELECT id FROM ai_changelog WHERE before_json IS NOT NULL ORDER BY timestamp DESC, id DESC")
    }
    let change = try XCTUnwrap(id)
    await assertRefuses("An assistant may not take back a person's own change") {
      _ = try await service.undoAIChange(changelogID: change)
    }
  }
}
