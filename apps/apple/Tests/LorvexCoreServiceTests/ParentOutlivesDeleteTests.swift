import Foundation
import GRDB
import LorvexSync
import Testing

@testable import LorvexCore

/// One device deletes a record while another, which has not heard of it, edits
/// the same record later. The edit wins, so the record stays, and everything
/// attached to it has to stay with it on both devices.
@Suite("A record whose delete lost to a later edit")
struct ParentOutlivesDeleteTests {
  private let phone: SwiftLorvexCoreService
  private let mac: SwiftLorvexCoreService

  init() throws {
    phone = try SwiftLorvexCoreService.inMemory()
    mac = try SwiftLorvexCoreService.inMemory()
  }

  private func send(_ from: SwiftLorvexCoreService, _ to: SwiftLorvexCoreService) throws {
    let pending = try from.pendingOutbound()
    _ = try to.applyInbound(pending.map(\.envelope), undecodable: 0)
    try from.markOutboundSynced(outboxIds: pending.map(\.outboxId))
  }

  private func settle() throws {
    for _ in 0..<3 {
      try send(mac, phone)
      try send(phone, mac)
    }
  }

  private func rows(_ core: SwiftLorvexCoreService, _ sql: String, _ id: String) throws -> [String] {
    try core.read { try String.fetchAll($0, sql: sql, arguments: [id]) }
  }

  private static let taskChildren = [
    "SELECT text FROM task_checklist_items WHERE task_id = ?1 ORDER BY text",
    "SELECT reminder_at FROM task_reminders WHERE task_id = ?1 AND cancelled_at IS NULL ORDER BY 1",
    "SELECT tag_id FROM task_tags WHERE task_id = ?1 ORDER BY 1",
    "SELECT task_id || depends_on_task_id FROM task_dependencies WHERE ?1 IN (task_id, depends_on_task_id) ORDER BY 1",
    "SELECT calendar_event_id FROM task_calendar_event_links WHERE task_id = ?1 ORDER BY 1",
  ]

  @Test("A task keeps its checklist, reminder, tag, dependencies and event link")
  func taskKeepsWhatIsAttached() async throws {
    let before = try await phone.createTask(TaskCreateDraft(title: "Buy paint"))
    let after = try await phone.createTask(TaskCreateDraft(title: "Invite friends"))
    let event = try await phone.createCalendarEvent(
      title: "Painting", startDate: "2027-01-09", endDate: nil, startTime: "10:00", endTime: "11:00",
      allDay: false, location: nil, notes: nil)
    var draft = TaskCreateDraft(title: "Paint the wall")
    draft.tags = ["home"]
    draft.dependsOn = [before.id]
    let task = try await phone.createTask(draft)
    _ = try await phone.updateTask(TaskUpdateDraft(id: after.id, dependsOn: [task.id]))
    _ = try await phone.addTaskChecklistItem(taskID: task.id, text: "Tape the edges")
    _ = try await phone.addTaskReminder(taskID: task.id, reminderAt: "2027-01-08T09:00:00.000Z")
    _ = try await phone.linkTaskToCalendarEventForMcp(taskID: task.id, calendarEventID: event.id)
    try send(phone, mac)
    let attached = try Self.taskChildren.map { try rows(phone, $0, task.id) }
    #expect(attached.map(\.count) == [1, 1, 1, 2, 1])

    try await mac.permanentlyDeleteTask(id: task.id)
    _ = try await phone.updateTask(TaskUpdateDraft(id: task.id, title: "Paint the wall green"))
    try settle()

    for core in [phone, mac] {
      #expect(try await core.loadTask(id: task.id).title == "Paint the wall green")
      #expect(try Self.taskChildren.map { try rows(core, $0, task.id) } == attached)
    }
  }

  @Test("A tag stays on its tasks")
  func tagStaysOnItsTasks() async throws {
    var draft = TaskCreateDraft(title: "Paint the wall")
    draft.tags = ["home"]
    let task = try await phone.createTask(draft)
    try send(phone, mac)

    _ = try await mac.deleteTag(name: "home")
    try await phone.renameTag(oldTag: "home", newTag: "house")
    var late = TaskCreateDraft(title: "Mow the lawn")
    late.tags = ["house"]
    let lateTask = try await phone.createTask(late)
    try settle()

    for core in [phone, mac] {
      #expect(try await core.loadTask(id: task.id).tags == ["house"])
      #expect(try await core.loadTask(id: lateTask.id).tags == ["house"])
    }
  }

  @Test("A habit keeps its check-ins and its reminder")
  func habitKeepsItsHistory() async throws {
    let habit = try await phone.createHabit(name: "Read", cue: nil, targetCount: 1)
    let day = LorvexDateFormatters.ymd.string(from: Date())
    _ = try await phone.completeHabit(id: habit.id, date: day)
    _ = try await phone.upsertHabitReminderPolicy(
      id: habit.id,
      policy: HabitReminderPolicy(
        id: "", habitID: habit.id, habitName: "Read", reminderTime: "20:00", enabled: true,
        createdAt: "", updatedAt: ""))
    try send(phone, mac)

    _ = try await mac.deleteHabit(id: habit.id)
    _ = try await phone.updateHabit(
      id: habit.id, name: "Read a book", cue: .unset, color: nil, icon: nil, targetCount: nil,
      archived: nil, cadence: nil, milestoneTarget: .unset)
    try settle()

    for core in [phone, mac] {
      #expect(
        try rows(core, "SELECT completed_date FROM habit_completions WHERE habit_id = ?", habit.id) == [day])
      #expect(
        try rows(core, "SELECT reminder_time FROM habit_reminder_policies WHERE habit_id = ?", habit.id)
          == ["20:00"])
    }
  }

  @Test("A calendar event keeps its link to a task")
  func eventKeepsItsLink() async throws {
    let event = try await phone.createCalendarEvent(
      title: "Painting", startDate: "2027-01-09", endDate: nil, startTime: "10:00", endTime: "11:00",
      allDay: false, location: nil, notes: nil)
    let task = try await phone.createTask(TaskCreateDraft(title: "Paint the wall"))
    _ = try await phone.linkTaskToCalendarEventForMcp(taskID: task.id, calendarEventID: event.id)
    try send(phone, mac)

    _ = try await mac.deleteCalendarEvent(id: event.id)
    _ = try await phone.updateCalendarEvent(
      id: event.id, title: "Painting day", startDate: nil, endDate: nil, startTime: nil, endTime: nil,
      allDay: nil, location: nil, notes: nil)
    try settle()

    for core in [phone, mac] {
      #expect(try await core.getLinkedEventsForTask(taskID: task.id).map(\.title) == ["Painting day"])
    }
  }

  @Test("A record deleted after the edit is gone with everything attached")
  func laterDeleteStillWins() async throws {
    var draft = TaskCreateDraft(title: "Paint the wall")
    draft.tags = ["home"]
    let task = try await phone.createTask(draft)
    _ = try await phone.addTaskChecklistItem(taskID: task.id, text: "Tape the edges")
    try send(phone, mac)

    _ = try await phone.updateTask(TaskUpdateDraft(id: task.id, title: "Paint the wall green"))
    try await mac.permanentlyDeleteTask(id: task.id)
    try settle()

    for core in [phone, mac] {
      #expect(try rows(core, "SELECT id FROM tasks WHERE id = ?", task.id).isEmpty)
      #expect(try Self.taskChildren.map { try rows(core, $0, task.id).count } == [0, 0, 0, 0, 0])
    }
  }
}
