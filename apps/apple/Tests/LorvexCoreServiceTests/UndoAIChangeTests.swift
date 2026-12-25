import GRDB
import XCTest

@testable import LorvexCore

/// Undoing an assistant's update to a task puts back the fields that change moved, as long as they
/// still hold what the change set; a field edited since is left alone. Only an assistant's update
/// with a whole before-and-after can be undone.
final class UndoAIChangeTests: XCTestCase {
  private func assistantUpdate(
    _ service: SwiftLorvexCoreService, _ draft: TaskUpdateDraft
  ) async throws {
    _ = try await SwiftLorvexCoreService.$currentInitiator.withValue(
      SwiftLorvexCoreService.ChangelogInitiator.assistant
    ) {
      try await service.updateTask(draft)
    }
  }

  private func latestUpdateID(_ service: SwiftLorvexCoreService, task: String) throws -> String {
    try XCTUnwrap(
      try service.read { db in
        try String.fetchOne(
          db,
          sql: """
            SELECT id FROM ai_changelog
            WHERE entity_id = ? AND operation = 'update' ORDER BY timestamp DESC, id DESC LIMIT 1
            """,
          arguments: [task])
      })
  }

  /// A planned or due day as the store keeps it, a calendar day at midnight UTC, written
  /// `YYYY-MM-DD`.
  private func ymd(_ date: Date?) -> String? {
    guard let date else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
  }

  private func changelogCount(_ service: SwiftLorvexCoreService) throws -> Int {
    try service.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM ai_changelog") ?? -1 }
  }

  private func assistantDefer(
    _ service: SwiftLorvexCoreService, taskID: String, until: Date
  ) async throws -> String {
    _ = try await SwiftLorvexCoreService.$currentInitiator.withValue(
      SwiftLorvexCoreService.ChangelogInitiator.assistant
    ) {
      try await service.deferTaskReturningTask(
        id: taskID, until: until, reason: "blocked", note: "Waiting for feedback")
    }
    return try service.read { db in
      try XCTUnwrap(
        String.fetchOne(
          db, sql: "SELECT id FROM ai_changelog WHERE entity_id = ? AND operation = 'defer' ORDER BY id DESC LIMIT 1",
          arguments: [taskID]))
    }
  }

  func testReviewScopesAssistantEditsAndRechecksInsideUndo() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Reserve room", notes: "West")
    let other = try await service.createTask(title: "Coffee", notes: "")
    try await assistantUpdate(service, .init(id: other.id, notes: "Decaf"))
    try await assistantUpdate(service, .init(id: task.id, title: "Book room", notes: "East"))
    _ = try await service.updateTask(.init(id: task.id, notes: "North"))
    let humanEdit = try latestUpdateID(service, task: task.id)
    let count = try changelogCount(service)
    let edits = try await service.recentAssistantTaskEdits(taskID: task.id)
    XCTAssertEqual(edits.map(\.entityTitle), ["Book room"])
    do {
      _ = try await service.previewAssistantEdit(id: humanEdit)
      XCTFail("A user's own write is not an assistant edit")
    } catch {}
    let id = try XCTUnwrap(edits.first?.id)
    let preview = try await service.previewAssistantEdit(id: id)
    XCTAssertEqual(preview.before.task?.notes, "West")
    XCTAssertEqual(preview.after.task?.notes, "East")
    XCTAssertEqual(preview.current.task?.notes, "North")
    XCTAssertEqual(preview.protected, ["notes"])
    XCTAssertTrue(preview.canUndo)
    XCTAssertEqual(try changelogCount(service), count)

    _ = try await service.updateTask(.init(id: task.id, title: "My title"))
    let refused = try await service.undoAssistantEdit(preview)
    XCTAssertNil(refused)
    let changed = try await service.previewAssistantEdit(id: id)
    XCTAssertFalse(changed.canUndo)
    XCTAssertEqual(changed.current.task?.title, "My title")
    XCTAssertEqual(changed.current.task?.notes, "North")
  }

  func testUndoSelectedFieldsKeepsUnselectedAndProtectedValues() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Talk", notes: "Original")
    let day = try XCTUnwrap(LorvexDateFormatters.utcMidnight(ofDayKey: "2027-01-06"))
    _ = try await service.updateTask(
      .init(
        id: task.id, plannedDate: .set(day), plannedTime: .set(540..<600)))
    try await assistantUpdate(
      service,
      .init(
        id: task.id, title: "Talk rehearsal", notes: "New deck", priority: .p1,
        plannedDate: .set(day.addingTimeInterval(86_400)), plannedTime: .set(900..<960)))
    let id = try latestUpdateID(service, task: task.id)
    _ = try await service.updateTask(.init(id: task.id, priority: .p2))
    let review = try await service.previewAssistantEdit(id: id)
    XCTAssertTrue(review.allowsSelection)
    XCTAssertEqual(review.restorable, ["title", "notes", "planned_date"])
    let count = try changelogCount(service)
    for selection: Set<String> in [[], ["title", "priority"], ["planned_start_time"], ["other"]] {
      let invalid = try await service.undoAssistantEdit(review, fields: selection)
      XCTAssertNil(invalid)
    }
    XCTAssertEqual(try changelogCount(service), count)

    let result = try await service.undoAssistantEdit(review, fields: ["notes", "planned_date"])
    let saved = try await service.loadTask(id: task.id)
    XCTAssertEqual(result?.reverted, ["notes", "planned_date"])
    XCTAssertEqual(result?.kept, ["title", "priority"])
    XCTAssertEqual(saved.notes, "Original")
    XCTAssertEqual(saved.plannedDate, day)
    XCTAssertEqual(saved.plannedTime, 540..<600)
    XCTAssertEqual(saved.title, "Talk rehearsal")
    XCTAssertEqual(saved.priority, .p2)

    let stale = try await service.undoAssistantEdit(review, fields: ["title"])
    XCTAssertNil(stale)
    let refreshed = try await service.previewAssistantEdit(id: id)
    XCTAssertEqual(refreshed.restorable, ["title"])
    XCTAssertFalse(refreshed.allowsSelection)
    let remaining = try await service.undoAssistantEdit(refreshed)
    XCTAssertEqual(remaining?.reverted, ["title"])
    XCTAssertEqual(remaining?.task?.title, "Talk")
  }

  func testMissingOriginalDependencyDoesNotBlockIndependentRestore() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let prerequisite = try await service.createTask(title: "Draft", notes: "")
    let task = try await service.createTask(title: "Publish", notes: "")
    _ = try await service.updateTask(.init(id: task.id, dependsOn: [prerequisite.id]))
    try await assistantUpdate(service, .init(id: task.id, title: "Send", dependsOn: []))
    let id = try latestUpdateID(service, task: task.id)
    _ = try await service.archiveTask(id: prerequisite.id)
    try await service.deleteTask(id: prerequisite.id)
    let preview = try await service.previewAssistantEdit(id: id)
    XCTAssertEqual(preview.protected, ["depends_on"])
    let undo = try await service.undoAssistantEdit(preview)
    XCTAssertEqual(undo?.reverted, ["title"])
    XCTAssertEqual(undo?.task?.dependsOn, [])
    XCTAssertEqual(undo?.task?.title, "Publish")
  }

  func testUndoMovesTheTaskBackToItsList() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let list = try await service.createList(name: "Studio", description: nil)
    let task = try await service.createTask(title: "Print proofs", notes: "")
    try await assistantUpdate(service, .init(id: task.id, title: "Print photos", listID: list.id))
    let id = try latestUpdateID(service, task: task.id)
    let preview = try await service.previewAssistantEdit(id: id)
    XCTAssertEqual(preview.listNames[list.id], "Studio")
    XCTAssertEqual(preview.fields, ["title", "list_id"])
    let result = try await service.undoAssistantEdit(preview, fields: ["list_id"])
    XCTAssertEqual(result?.task?.title, "Print photos")
    XCTAssertEqual(result?.task?.listID, task.listID)
  }

  func testATaskStaysWhereItIsWhenItsEarlierListIsArchivedOrGone() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let old = try await service.createList(name: "Darkroom", description: nil)
    let new = try await service.createList(name: "Studio", description: nil)
    let task = try await service.createTask(title: "Print proofs", notes: "")
    _ = try await service.moveTask(id: task.id, toListID: old.id)
    try await assistantUpdate(service, .init(id: task.id, title: "Print photos", listID: new.id))
    let id = try latestUpdateID(service, task: task.id)
    _ = try await service.archiveList(id: old.id)
    let whileArchived = try await service.previewAssistantEdit(id: id)
    XCTAssertEqual(whileArchived.protected, ["list_id"])
    _ = try await service.unarchiveList(id: old.id)
    let whileActive = try await service.previewAssistantEdit(id: id)
    XCTAssertEqual(whileActive.protected, [])
    _ = try await service.deleteList(id: old.id)

    let preview = try await service.previewAssistantEdit(id: id)
    XCTAssertEqual(preview.protected, ["list_id"])
    let result = try await service.undoAIChange(changelogID: id)
    XCTAssertEqual(result.reverted, ["title"])
    XCTAssertEqual(result.kept, ["list_id"])
    XCTAssertEqual(result.task?.listID, new.id)
  }

  func testReviewedUndoKeepsLaterNotesAndCannotBeAppliedTwice() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Reserve room", notes: "")
    try await assistantUpdate(service, .init(id: task.id, title: "Book room", notes: "East"))
    let id = try latestUpdateID(service, task: task.id)
    _ = try await service.updateTask(.init(id: task.id, notes: "North"))
    let preview = try await service.previewAssistantEdit(id: id)
    let result = try await service.undoAssistantEdit(preview)
    XCTAssertEqual(result?.task?.title, "Reserve room")
    XCTAssertEqual(result?.task?.notes, "North")
    XCTAssertEqual(result?.kept, ["notes"])
    let second = try await service.undoAssistantEdit(preview)
    XCTAssertNil(second)
    let refreshed = try await service.previewAssistantEdit(id: id)
    XCTAssertFalse(refreshed.canUndo)
  }

  func testUndoDeferralRestoresPlanStartedStatusAndShiftedReminder() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let created = try await service.createTask(title: "Read the report", notes: "")
    let day = try XCTUnwrap(ymd(Date().addingTimeInterval(86_400)))
    let oldDate = try XCTUnwrap(LorvexDateFormatters.utcMidnight(ofDayKey: day))
    _ = try await service.updateTask(
      .init(
        id: created.id, plannedDate: .set(oldDate), plannedTime: .set(540..<600)))
    let reminderAt = LorvexDateFormatters.iso8601.string(from: Date().addingTimeInterval(4 * 86_400))
    let withReminder = try await service.addTaskReminder(taskID: created.id, reminderAt: reminderAt)
    let reminder = try XCTUnwrap(withReminder.reminders.first)
    let before = try await service.startTaskReturningTask(id: created.id)
    let id = try await assistantDefer(service, taskID: created.id, until: oldDate.addingTimeInterval(3 * 86_400))
    _ = try await service.updateTask(.init(id: created.id, notes: "Keep my follow-up"))

    let preview = try await service.previewAssistantEdit(id: id)
    XCTAssertTrue(preview.canUndo)
    XCTAssertEqual(Set(preview.fields), ["planned_date", "status", "reminders.\(reminder.id)"])
    XCTAssertFalse(preview.allowsSelection)
    let partial = try await service.undoAssistantEdit(preview, fields: ["planned_date"])
    XCTAssertNil(partial)
    let undo = try await service.undoAssistantEdit(preview)
    let result = try XCTUnwrap(undo)

    let restored = try XCTUnwrap(result.task)
    XCTAssertEqual(restored.plannedDate, before.plannedDate)
    XCTAssertEqual(restored.plannedTime, 540..<600)
    XCTAssertEqual(restored.status, .inProgress)
    XCTAssertEqual(restored.deferCount, before.deferCount)
    XCTAssertEqual(restored.lastDeferReason, before.lastDeferReason)
    XCTAssertEqual(restored.lastDeferredAt, before.lastDeferredAt)
    XCTAssertEqual(restored.reminders.first?.reminderAt, reminder.reminderAt)
    XCTAssertEqual(restored.notes, "Keep my follow-up")
    XCTAssertEqual(Set(result.reverted), ["planned_date", "status", "reminders.\(reminder.id)"])
    XCTAssertTrue(result.kept.isEmpty)
    let afterUndo = try changelogCount(service)
    let repeated = try await service.undoAIChange(changelogID: id)
    XCTAssertTrue(repeated.reverted.isEmpty)
    XCTAssertEqual(try changelogCount(service), afterUndo)
  }

  func testUndoDeferralKeepsALaterPlanAndItsReminder() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let created = try await service.createTask(title: "Pick up a parcel", notes: "")
    let day = try XCTUnwrap(ymd(Date().addingTimeInterval(86_400)))
    let oldDate = try XCTUnwrap(LorvexDateFormatters.utcMidnight(ofDayKey: day))
    _ = try await service.updateTask(.init(id: created.id, plannedDate: .set(oldDate)))
    let reminderAt = LorvexDateFormatters.iso8601.string(from: Date().addingTimeInterval(4 * 86_400))
    let task = try await service.addTaskReminder(taskID: created.id, reminderAt: reminderAt)
    let reminder = try XCTUnwrap(task.reminders.first)
    let id = try await assistantDefer(service, taskID: task.id, until: oldDate.addingTimeInterval(3 * 86_400))
    let updated = try await service.updateTask(
      .init(
        id: task.id, plannedDate: .set(oldDate.addingTimeInterval(5 * 86_400))))

    let preview = try await service.previewAssistantEdit(id: id)
    XCTAssertFalse(preview.canUndo)
    let result = try await service.undoAIChange(changelogID: id)

    XCTAssertTrue(result.reverted.isEmpty)
    XCTAssertEqual(Set(result.kept), ["planned_date", "reminders.\(reminder.id)"])
    XCTAssertEqual(result.task?.plannedDate, updated.plannedDate)
    XCTAssertEqual(result.task?.reminders, updated.reminders)
  }

  func testUndoOlderDeferralRestoresPlanWhenPauseVersionWasNotRecorded() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let created = try await service.createTask(title: "Read the draft", notes: "")
    _ = try await service.startTaskReturningTask(id: created.id)
    let changeID = try await assistantDefer(
      service, taskID: created.id,
      until: PlannedDayBridge.storageDate(forLocalInstant: Date().addingTimeInterval(3 * 86_400)))
    try service.withWrite { db, _, _ in
      try db.execute(
        sql: """
          UPDATE ai_changelog SET after_json = json_remove(after_json, '$._defer.pause_version')
          WHERE id = ?
          """, arguments: [changeID])
    }

    let result = try await service.undoAIChange(changelogID: changeID)

    XCTAssertNil(result.task?.plannedDate)
    XCTAssertEqual(result.task?.status, .open)
    XCTAssertEqual(result.reverted, ["planned_date"])
    XCTAssertEqual(result.kept, ["status"])
  }

  func testUndoDeferralKeepsARemovedReminderAndALaterPause() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let created = try await service.createTask(title: "Read the report", notes: "")
    let day = try XCTUnwrap(ymd(Date().addingTimeInterval(86_400)))
    let oldDate = try XCTUnwrap(LorvexDateFormatters.utcMidnight(ofDayKey: day))
    _ = try await service.updateTask(.init(id: created.id, plannedDate: .set(oldDate)))
    let times = [4.0, 5.0].map {
      LorvexDateFormatters.iso8601.string(from: Date().addingTimeInterval($0 * 86_400))
    }
    let task = try await service.setTaskReminders(taskID: created.id, reminderAts: times)
    let removed = try XCTUnwrap(task.reminders.first)
    let kept = try XCTUnwrap(task.reminders.last)

    _ = try await service.startTaskReturningTask(id: task.id)
    let id = try await assistantDefer(service, taskID: task.id, until: oldDate.addingTimeInterval(3 * 86_400))
    _ = try await service.startTaskReturningTask(id: task.id)
    _ = try await service.pauseTaskReturningTask(id: task.id)
    _ = try await service.removeTaskReminder(taskID: task.id, reminderID: removed.id)
    let preview = try await service.previewAssistantEdit(id: id)
    XCTAssertTrue(preview.canUndo)
    XCTAssertEqual(preview.protected, ["status", "reminders.\(removed.id)"])

    let result = try await service.undoAIChange(changelogID: id)

    XCTAssertEqual(Set(result.reverted), ["planned_date", "reminders.\(kept.id)"])
    XCTAssertEqual(Set(result.kept), ["status", "reminders.\(removed.id)"])
    XCTAssertEqual(result.task?.status, .open)
    XCTAssertEqual(result.task?.reminders.map(\.id), [kept.id])
    XCTAssertEqual(result.task?.reminders.first?.reminderAt, kept.reminderAt)
  }

  func testUndoPutsBackEveryFieldTheChangeMoved() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Write report", notes: "Draft first")
    try await assistantUpdate(
      service,
      TaskUpdateDraft(
        id: task.id, title: "Write the Q3 report", notes: "Draft, then review", priority: .p1,
        estimatedMinutes: .set(45), tags: ["work"]))
    let id = try latestUpdateID(service, task: task.id)
    let before = try changelogCount(service)

    let result = try await service.undoAIChange(changelogID: id)

    let restored = try XCTUnwrap(result.task)
    XCTAssertEqual(Set(result.reverted), ["title", "notes", "priority", "estimated_minutes", "tags"])
    XCTAssertTrue(result.kept.isEmpty)
    XCTAssertEqual(restored.title, "Write report")
    XCTAssertEqual(restored.notes, "Draft first")
    XCTAssertNil(restored.estimatedMinutes)
    XCTAssertTrue(restored.tags.isEmpty)
    let stored = try await service.loadTask(id: task.id)
    XCTAssertEqual(stored.title, "Write report")
    XCTAssertEqual(try changelogCount(service), before + 1, "the undo is itself a logged change")
  }

  /// The restore is an ordinary logged update, but the log says what it was, so a reader of the
  /// activity log does not take it for a second change.
  func testTheLogSaysTheUpdateTookAChangeBack() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Write report", notes: "")
    try await assistantUpdate(service, TaskUpdateDraft(id: task.id, title: "Write the Q3 report"))
    let id = try latestUpdateID(service, task: task.id)

    _ = try await service.undoAIChange(changelogID: id)

    let summary = try service.read { db in
      try String.fetchOne(
        db,
        sql: """
          SELECT summary FROM ai_changelog
          WHERE entity_id = ? AND operation = 'update' ORDER BY timestamp DESC, id DESC LIMIT 1
          """,
        arguments: [task.id])
    }
    XCTAssertEqual(summary, "Took back an earlier change to task 'Write report'")
  }

  func testAFieldEditedSinceIsKeptAndTheRestIsPutBack() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Write report", notes: "Draft first")
    try await assistantUpdate(
      service, TaskUpdateDraft(id: task.id, title: "Write the Q3 report", notes: "Draft, then review"))
    let id = try latestUpdateID(service, task: task.id)
    // A person edits the notes afterwards.
    _ = try await service.updateTask(TaskUpdateDraft(id: task.id, notes: "My own notes"))

    let result = try await service.undoAIChange(changelogID: id)

    let restored = try XCTUnwrap(result.task)
    XCTAssertEqual(result.reverted, ["title"])
    XCTAssertEqual(result.kept, ["notes"])
    XCTAssertEqual(restored.title, "Write report")
    XCTAssertEqual(restored.notes, "My own notes", "a later edit is never overwritten")
  }

  func testUndoingTwiceChangesNothingTheSecondTime() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Write report", notes: "")
    try await assistantUpdate(service, TaskUpdateDraft(id: task.id, title: "Write the Q3 report"))
    let id = try latestUpdateID(service, task: task.id)
    _ = try await service.undoAIChange(changelogID: id)
    let afterFirst = try changelogCount(service)

    let second = try await service.undoAIChange(changelogID: id)

    XCTAssertTrue(second.reverted.isEmpty)
    XCTAssertEqual(second.task?.title, "Write report")
    XCTAssertEqual(try changelogCount(service), afterFirst, "nothing was written")
  }

  func testOnlyAnAssistantsTaskUpdateWithAWholeSnapshotCanBeUndone() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Write report", notes: "")
    func refusal(_ id: String) async -> String? {
      do {
        _ = try await service.undoAIChange(changelogID: id)
        return nil
      } catch let LorvexCoreError.validation(field, message) {
        XCTAssertEqual(field, "changelog_id")
        return message
      } catch {
        return "unexpected \(error)"
      }
    }

    let unknown = await refusal("no-such-change")
    XCTAssertEqual(unknown?.contains("No change with that id"), true)

    // A person's update.
    _ = try await SwiftLorvexCoreService.$currentInitiator.withValue(
      SwiftLorvexCoreService.ChangelogInitiator.user
    ) {
      try await service.updateTask(TaskUpdateDraft(id: task.id, title: "Mine"))
    }
    let humanID = try latestUpdateID(service, task: task.id)
    let human = await refusal(humanID)
    XCTAssertEqual(human?.contains("not made by an assistant"), true)

    // Rows an assistant wrote that cannot be undone: another operation, no snapshot, a truncated one.
    func insert(_ id: String, operation: String, before: String?, after: String?) throws {
      try service.withWrite { db, _, _ in
        try db.execute(
          sql: """
            INSERT INTO ai_changelog
              (id, timestamp, operation, entity_type, entity_id, summary, initiated_by, before_json, after_json)
            VALUES (?, '2026-10-13T00:00:00.000Z', ?, 'task', ?, 'x', 'assistant', ?, ?)
            """,
          arguments: [id, operation, task.id, before, after])
      }
    }
    try insert("00000000-0000-4000-8000-000000000001", operation: "complete", before: "{}", after: "{}")
    try insert("00000000-0000-4000-8000-000000000002", operation: "update", before: nil, after: nil)
    try insert(
      "00000000-0000-4000-8000-000000000003", operation: "update",
      before: "{\"_lorvex_truncated\":true}", after: "{\"title\":\"x\"}")
    let other = await refusal("00000000-0000-4000-8000-000000000001")
    XCTAssertEqual(other?.contains("Only an update to a task, calendar event, list, habit or memory"), true)
    let none = await refusal("00000000-0000-4000-8000-000000000002")
    XCTAssertEqual(none?.contains("no before-and-after"), true)
    let truncated = await refusal("00000000-0000-4000-8000-000000000003")
    XCTAssertEqual(truncated?.contains("too large"), true)
  }

  func testTagsAndDependenciesGoBackAsSets() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let blocker = try await service.createTask(title: "Gather documents", notes: "")
    let task = try await service.createTask(title: "File taxes", notes: "")
    _ = try await service.updateTask(TaskUpdateDraft(id: task.id, tags: ["money", "home"]))
    try await assistantUpdate(
      service, TaskUpdateDraft(id: task.id, tags: ["money"], dependsOn: [blocker.id]))
    let id = try latestUpdateID(service, task: task.id)

    let result = try await service.undoAIChange(changelogID: id)

    let restored = try XCTUnwrap(result.task)
    XCTAssertEqual(Set(result.reverted), ["tags", "depends_on"])
    XCTAssertEqual(Set(restored.tags), ["money", "home"])
    XCTAssertTrue(restored.dependsOn.isEmpty)
  }

  /// The planned day and its times are one value: moving the day clears the time, so a time
  /// edited since keeps the day with it, and a day cleared since leaves the whole slot alone
  /// (restoring only the time would be refused for want of a day).
  func testThePlannedDayAndItsTimesGoBackOrStayTogether() async throws {
    // A planned day is the UTC midnight of its day, never a device-local time.
    let day = { (number: Int) in
      LorvexDateFormatters.ymdUTC.date(from: String(format: "2026-11-%02d", number))!
    }
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Plan trip", notes: "")
    _ = try await service.updateTask(
      TaskUpdateDraft(id: task.id, plannedDate: .set(day(10)), plannedTime: .set(600..<630)))
    try await assistantUpdate(
      service,
      TaskUpdateDraft(id: task.id, plannedDate: .set(day(12)), plannedTime: .set(540..<570)))
    let id = try latestUpdateID(service, task: task.id)

    // A person moves the time afterwards: the day stays with it.
    _ = try await service.updateTask(TaskUpdateDraft(id: task.id, plannedTime: .set(480..<540)))
    let edited = try await service.undoAIChange(changelogID: id)
    XCTAssertTrue(edited.reverted.isEmpty)
    XCTAssertEqual(edited.kept, ["planned_date"])
    XCTAssertEqual(edited.task?.plannedTime, 480..<540)
    XCTAssertEqual(ymd(edited.task?.plannedDate), "2026-11-12")

    // A person clears the day instead: nothing is restored, and nothing is refused.
    _ = try await service.updateTask(TaskUpdateDraft(id: task.id, plannedDate: .clear))
    let cleared = try await service.undoAIChange(changelogID: id)
    XCTAssertTrue(cleared.reverted.isEmpty)
    XCTAssertNil(cleared.task?.plannedDate)
    XCTAssertNil(cleared.task?.plannedTime)
  }

  func testAnUntouchedPlannedSlotGoesBackWhole() async throws {
    // A planned day is the UTC midnight of its day, never a device-local time.
    let day = { (number: Int) in
      LorvexDateFormatters.ymdUTC.date(from: String(format: "2026-11-%02d", number))!
    }
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "Plan trip", notes: "")
    _ = try await service.updateTask(
      TaskUpdateDraft(id: task.id, plannedDate: .set(day(10)), plannedTime: .set(600..<630)))
    try await assistantUpdate(service, TaskUpdateDraft(id: task.id, plannedDate: .set(day(12))))
    let id = try latestUpdateID(service, task: task.id)

    let result = try await service.undoAIChange(changelogID: id)

    XCTAssertEqual(result.reverted, ["planned_date"])
    XCTAssertEqual(ymd(result.task?.plannedDate), "2026-11-10")
    XCTAssertEqual(result.task?.plannedTime, 600..<630, "the time the move cleared comes back")
  }

  /// Taking a tag off a task and putting it back before the first push replaces a queued outbox
  /// delete, which the sync layer notes in the changelog for forensics. That note is not
  /// something an assistant did, so the assistant-facing list and the Activity panel omit it.
  func testASyncAuditRowFromATagToggleIsNotListedAsAssistantActivity() async throws {
    let service = try SwiftLorvexCoreService.inMemory()
    let task = try await service.createTask(title: "File taxes", notes: "")
    try await assistantUpdate(service, TaskUpdateDraft(id: task.id, tags: ["money", "home"]))
    try await assistantUpdate(service, TaskUpdateDraft(id: task.id, tags: ["money"]))
    try await assistantUpdate(service, TaskUpdateDraft(id: task.id, tags: ["money", "home"]))
    let audits = try service.read { db in
      try Int.fetchOne(
        db, sql: "SELECT COUNT(*) FROM ai_changelog WHERE operation LIKE 'sync.%'") ?? 0
    }
    XCTAssertGreaterThan(audits, 0, "the toggle should have left a sync audit row")

    let listed = try await service.loadAIChangelog(
      limit: 50, offset: 0, entityType: nil, operation: nil, entityID: nil, since: nil)

    XCTAssertTrue(listed.entries.allSatisfy { !$0.operation.hasPrefix("sync.") })
    XCTAssertTrue(listed.entries.allSatisfy { $0.initiatedBy != "sync" })
    XCTAssertEqual(listed.entries.filter { $0.operation == "update" }.count, 3)
  }
}
