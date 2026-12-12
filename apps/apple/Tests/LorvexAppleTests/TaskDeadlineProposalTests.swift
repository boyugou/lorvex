import Foundation
import LorvexCore
import MCP
import Testing

@testable import LorvexMCPHost

struct TaskDeadlineProposalTests {
  private func date(_ day: String) throws -> Date {
    try #require(LorvexDateFormatters.utcMidnight(ofDayKey: day))
  }

  @Test func changeOnlyTheDeadlineEvenWithAPeerEditingNotesAndTwoAccepts() async throws {
    let fixture = mcpOnDiskRegistry()
    defer { fixture.cleanup() }
    let app = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    let peer = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    let draft = TaskCreateDraft(
      title: "Prepare the workshop", notes: "First", priority: .p1, estimatedMinutes: 30,
      dueDate: try date("2038-01-08"), plannedDate: try date("2038-01-06"), plannedTime: 600..<630,
      tags: ["slides"])
    let task = try await app.createTask(draft)
    let initial = try await app.addTaskReminder(taskID: task.id, reminderAt: "2038-01-06T09:55:00Z")
    let args: [String: Value] = [
      "task_id": .string(task.id), "reason": "Print shop closes earlier.", "reference": "print",
      "expected_due_date": "2038-01-08", "due_date": "2038-01-05", "idempotency_key": "print-1",
    ]
    let response = try await mcpRegistryCall(fixture.registry, tool: "propose_task_deadline", arguments: args)
    let again = try await mcpRegistryCall(fixture.registry, tool: "propose_task_deadline", arguments: args)
    #expect(response.structuredContent == again.structuredContent)
    let token = try #require(response.structuredContent?.objectValue?["revision_token"]?.stringValue)
    let pending = try await peer.loadToday()
    let card = try #require(pending.suggestions.first)
    #expect(pending.suggestions.count == 1 && card.proposal == nil)
    guard case .deadline(let change) = card.action else { Issue.record("Expected edit"); return }
    #expect(change.taskID == task.id && change.before?.asString == "2038-01-08")
    #expect(change.after?.asString == "2038-01-05" && change.planned?.asString == "2038-01-06")
    #expect(change.time == 600..<630)
    let untouched = try await app.loadTask(id: task.id)
    #expect(untouched.dueDate == draft.dueDate)
    await #expect(throws: (any Error).self) {
      _ = try await app.resolveTaskSuggestion(id: card.id, decision: .accept)
    }
    _ = try await peer.updateTask(TaskUpdateDraft(id: task.id, notes: "Bring cables"))
    async let left = app.resolveTaskSuggestion(id: card.id, decision: .applyDeadline)
    async let right = peer.resolveTaskSuggestion(id: card.id, decision: .applyDeadline)
    let results = try await [left, right]
    #expect(results.compactMap { $0 }.map(\.id) == [task.id])
    let saved = try await app.loadTask(id: task.id)
    #expect(saved.dueDate == LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-05"))
    #expect(saved.plannedDate == draft.plannedDate && saved.plannedTime == draft.plannedTime)
    #expect(saved.notes == "Bring cables" && saved.tags == ["slides"] && saved.priority == .p1)
    #expect(saved.reminders == initial.reminders && saved.estimatedMinutes == 30)
    #expect(try await app.withdrawTaskProposalForMcp(reference: "print", token: token) == false)
    let final = try await app.loadToday()
    #expect(final.suggestions.isEmpty)
  }

  @Test(arguments: ["plan", "due", "title", "completed", "reopened", "cancelled"])
  func staleDecisionsNeverOverwriteWork(field: String) async throws {
    let app = try SwiftLorvexCoreService.inMemory()
    let task = try await app.createTask(title: "Handouts", notes: "")
    let token = try await app.proposeDeadlineForMcp(
      taskID: task.id, expected: nil, proposed: "2038-01-06", reason: "Workshop", reference: "workshop")
    #expect(token != nil)
    let snapshot = try await app.loadToday()
    let card = try #require(snapshot.suggestions.first)
    let day = try date("2038-01-07")
    switch field {
    case "plan": _ = try await app.updateTask(TaskUpdateDraft(id: task.id, plannedDate: .set(day)))
    case "due": _ = try await app.updateTask(TaskUpdateDraft(id: task.id, dueDate: .set(day)))
    case "title": _ = try await app.updateTask(TaskUpdateDraft(id: task.id, title: "Different job"))
    case "cancelled": _ = try await app.cancelTask(id: task.id)
    default:
      _ = try await app.completeTask(id: task.id)
      if field == "reopened" { _ = try await app.reopenTask(id: task.id) }
    }
    let now = try await app.loadToday()
    #expect(now.suggestions.isEmpty)
    let late = try await app.resolveTaskSuggestion(id: card.id, decision: .applyDeadline)
    #expect(late == nil)
    let stored = try await app.loadTask(id: task.id)
    #expect(stored.dueDate == (field == "due" ? day : nil))
  }

  @Test func revisionNeverRetargetsOrBecomesANewTask() async throws {
    let app = try SwiftLorvexCoreService.inMemory()
    let first = try await app.createTask(title: "Handouts", notes: "")
    let second = try await app.createTask(title: "Handouts", notes: "")
    func propose(_ id: String, _ next: String, token: String? = nil) async throws -> String? {
      try await app.proposeDeadlineForMcp(
        taskID: id, expected: nil, proposed: next, reason: "Workshop", reference: "deck", replacing: token)
    }
    let result = try await propose(first.id, "2038-01-06")
    let token = try #require(result)
    #expect(try await propose(second.id, "2038-01-07", token: token) == nil)
    let shifted = try await propose(first.id, "2038-01-07", token: token)
    #expect(shifted != nil && shifted != token)
    let snapshot = try await app.loadToday()
    let card = try #require(snapshot.suggestions.first)
    #expect(card.revisedOn != nil)
    let saved = try await app.resolveTaskSuggestion(id: card.id, decision: .applyDeadline)
    #expect(saved?.id == first.id && saved?.dueDate == LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-07"))
    let other = try await app.loadTask(id: second.id)
    #expect(other.dueDate == nil)
    let clear = try await app.proposeDeadlineForMcp(
      taskID: first.id, expected: "2038-01-07", proposed: nil, reason: "Optional now", reference: "optional")
    #expect(clear != nil)
    let refreshed = try await app.loadToday()
    let removal = try #require(refreshed.suggestions.first)
    let cleared = try await app.resolveTaskSuggestion(id: removal.id, decision: .applyDeadline)
    #expect(cleared?.id == first.id && cleared?.dueDate == nil)
  }

  @Test func neverReanchorARecurringTaskOrReviveADismissal() async throws {
    let app = try SwiftLorvexCoreService.inMemory()
    let series = try await app.createTask(TaskCreateDraft(
      title: "Check supplies", dueDate: try date("2038-01-06"), recurrence: .init(freq: .weekly, byDay: ["WE"])))
    let skipped = try await app.proposeDeadlineForMcp(
      taskID: series.id, expected: "2038-01-06", proposed: "2038-01-07", reason: "New hours", reference: "series")
    #expect(skipped == nil)
    let task = try await app.createTask(title: "One delivery", notes: "")
    let offered = try await app.proposeDeadlineForMcp(
      taskID: task.id, expected: nil, proposed: "2038-01-07", reason: "New hours", reference: "delivery")
    let receipt = try #require(offered)
    let snapshot = try await app.loadToday()
    let card = try #require(snapshot.suggestions.first)
    _ = try await app.resolveTaskSuggestion(id: card.id, decision: .dismiss)
    let late = try await app.proposeDeadlineForMcp(
      taskID: task.id, expected: nil, proposed: "2038-01-08", reason: "Updated", reference: "delivery",
      replacing: receipt)
    #expect(late == nil)
    let final = try await app.loadToday()
    #expect(final.suggestions.isEmpty)
  }

  @Test func requiresEvidenceMatchingTheExistingTaskAndNoOtherFields() async throws {
    let fixture = mcpOnDiskRegistry()
    defer { fixture.cleanup() }
    let app = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    let task = try await app.createTask(title: "Send slides", notes: "")
    let args: [String: Value] = [
      "task_id": .string(task.id), "reason": "New session", "reference": "slides",
      "expected_due_date": "2038-01-08", "due_date": "2038-01-05",
    ]
    let mismatch = try await mcpRegistryCall(fixture.registry, tool: "propose_task_deadline", arguments: args)
    #expect(mismatch.structuredContent?.objectValue?["offered"] == .bool(false))
    for patch: [String: Value] in [
      ["due_date": "2038-02-30"], ["due_date": "2038-01-08"], ["expected_due_date": .null],
      ["planned_date": "2038-01-02"], ["title": "Replace it"], ["replaces_token": .null],
    ] {
      let broken = try await mcpRegistryCall(
        fixture.registry, tool: "propose_task_deadline", arguments: args.merging(patch) { _, new in new })
      #expect(broken.isError == true)
    }
    #expect(!MCPAccess.proposalsOnly.allows("propose_task_deadline"))
    let snapshot = try await app.loadToday()
    #expect(snapshot.suggestions.isEmpty)
  }
}
