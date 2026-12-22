import Foundation
import GRDB
import LorvexDomain
import LorvexStore

@testable import LorvexCore

/// Random edits a person or their assistant could make, over a small pool of
/// names and dates so devices keep touching the same records.
final class SimulationEdits: @unchecked Sendable {
  private var random: SimulationRandom
  private var counter = 0
  /// What the latest edit was, or nil when there was nothing to edit.
  private(set) var last: String?

  private static let words = ["amber", "birch", "cedar", "dune", "ember", "fjord", "glade"]
  private static let colors = ["#336699", "#993366", "#669933"]
  private static let tags = ["work", "Work", "home", "errand", "Deep Focus", "deep focus"]

  init(seed: UInt64) { random = SimulationRandom(seed: seed) }

  /// Makes one edit. An edit the service refuses is part of the run; anything
  /// else it throws is returned as a problem.
  func perform(on core: SwiftLorvexCoreService, name: String) async -> String? {
    last = nil
    do {
      switch random.below(100) {
      case 0..<9: try await createTask(core)
      case 9..<19: try await updateTask(core)
      case 19..<28: try await changeStatus(core)
      case 28..<31: try await moveTask(core)
      case 31..<37: try await trashTask(core)
      case 37..<43: try await editChecklist(core)
      case 43..<48: try await editReminders(core)
      case 48..<53: try await editRepeat(core)
      case 53..<60: try await editList(core)
      case 60..<66: try await editTag(core)
      case 66..<69: try await editMemory(core)
      case 69..<82: try await editHabit(core)
      case 82..<84: try await delegate(core)
      case 84..<93: try await editCalendar(core)
      default: try await editDay(core)
      }
    } catch {
      if !Self.isRefusal(error) {
        return "\(name) \(last ?? "edit"): \(type(of: error)) \(error)"
      }
      last = last.map { $0 + " (refused)" }
    }
    return nil
  }

  private static func isRefusal(_ error: any Error) -> Bool {
    if let error = error as? LorvexCoreError {
      switch error {
      case .taskNotFound, .emptyTitle, .notFound, .validation, .conflict: return true
      case .unsupportedOperation(let message):
        return message.hasPrefix("Cannot ") || message.hasPrefix("No daily review ")
      default: return false
      }
    }
    if case StoreError.validation = error { return true }
    let text = "\(error)"
    return text.contains("endpoint missing, archived, or cancelled")
      || text.contains("Circular dependency detected")
      || text.contains("already has a reminder slot")
      || text.contains("Another occurrence of this repeating task")
      || "\(type(of: error))".hasSuffix("LifecycleError")
  }

  // MARK: Choices

  private func word() -> String { random.pick(Self.words)! }

  private func numbered(_ prefix: String) -> String {
    counter += 1
    return "\(prefix)\(counter) \(word())"
  }

  private func id(_ core: SwiftLorvexCoreService, _ sql: String) throws -> String? {
    random.pick(try core.read { try String.fetchAll($0, sql: sql) })
  }

  private func task(_ core: SwiftLorvexCoreService, where condition: String = "1") throws -> String? {
    try id(core, "SELECT id FROM tasks WHERE \(condition) ORDER BY title, id")
  }

  private func day(_ offset: Int) -> String {
    LorvexDateFormatters.ymd.string(from: Date().addingTimeInterval(Double(offset) * 86_400))
  }

  private func date(_ offset: Int) -> Date { LorvexDateFormatters.ymd.date(from: day(offset))! }

  private func someTags() -> [String] {
    (0...random.below(2)).map { _ in random.pick(Self.tags)! }
  }

  // MARK: Tasks

  private func createTask(_ core: SwiftLorvexCoreService) async throws {
    var draft = TaskCreateDraft(title: numbered("t"))
    draft.listID = try id(core, "SELECT id FROM lists WHERE archived_at IS NULL ORDER BY name, id")
    if random.chance(50) { draft.dueDate = date(random.below(20) - 3) }
    if random.chance(40) { draft.tags = someTags() }
    last = "creates \(draft.title)"
    let created = try await core.createTask(draft)
    last = "creates \(created.id)"
  }

  private func updateTask(_ core: SwiftLorvexCoreService) async throws {
    guard let id = try task(core) else { return }
    var draft = TaskUpdateDraft(id: id)
    if random.chance(40) { draft.title = numbered("u") }
    if random.chance(25) { draft.notes = random.chance(20) ? "" : "note \(word())" }
    if random.chance(25) { draft.dueDate = random.chance(25) ? .clear : .set(date(random.below(20) - 3)) }
    if random.chance(20) { draft.plannedDate = random.chance(25) ? .clear : .set(date(random.below(9))) }
    if random.chance(30) { draft.tags = random.chance(20) ? [] : someTags() }
    if random.chance(15) {
      draft.dependsOn = [try task(core)].compactMap { $0 }.filter { $0 != id }
    }
    last = "updates \(id)"
    _ = try await core.updateTask(draft)
  }

  private func changeStatus(_ core: SwiftLorvexCoreService) async throws {
    guard let id = try task(core, where: random.chance(50) ? "recurrence IS NOT NULL" : "1") else { return }
    switch random.below(7) {
    case 0...2:
      last = "completes \(id)"
      _ = try await core.completeTaskReturningTask(id: id)
    case 3:
      last = "reopens \(id)"
      _ = try await core.reopenTaskReturningTask(id: id)
    case 4:
      last = "cancels \(id)"
      _ = try await core.cancelTaskReturningTask(id: id)
    case 5:
      last = "starts \(id)"
      _ = try await core.startTaskReturningTask(id: id)
    default:
      last = "defers \(id)"
      _ = try await core.deferTaskReturningTask(
        id: id, until: date(1 + random.below(8)), reason: nil, note: nil)
    }
  }

  private func moveTask(_ core: SwiftLorvexCoreService) async throws {
    guard let id = try task(core), let list = try self.id(core, "SELECT id FROM lists ORDER BY name, id")
    else { return }
    last = "moves \(id) to \(list)"
    _ = try await core.moveTask(id: id, toListID: list)
  }

  private func trashTask(_ core: SwiftLorvexCoreService) async throws {
    switch random.below(4) {
    case 0:
      guard let id = try task(core, where: "archived_at IS NULL") else { return }
      last = "archives \(id)"
      _ = try await core.archiveTask(id: id)
    case 1:
      guard let id = try task(core, where: "archived_at IS NOT NULL") else { return }
      last = "unarchives \(id)"
      _ = try await core.unarchiveTask(id: id)
    default:
      guard let id = try task(core) else { return }
      last = "deletes \(id)"
      try await core.permanentlyDeleteTask(id: id)
    }
  }

  private func editChecklist(_ core: SwiftLorvexCoreService) async throws {
    let item = try id(core, "SELECT id FROM task_checklist_items ORDER BY text, id")
    switch (random.below(4), item) {
    case (1, let item?):
      last = "ticks \(item)"
      _ = try await core.toggleTaskChecklistItem(itemID: item, completed: random.chance(60))
    case (2, let item?):
      last = "rewrites \(item)"
      _ = try await core.updateTaskChecklistItem(itemID: item, text: numbered("c"))
    case (3, let item?):
      last = "removes \(item)"
      _ = try await core.removeTaskChecklistItem(itemID: item)
    default:
      guard let id = try task(core) else { return }
      last = "adds a checklist item to \(id)"
      _ = try await core.addTaskChecklistItem(taskID: id, text: numbered("c"))
    }
  }

  private func editReminders(_ core: SwiftLorvexCoreService) async throws {
    guard let id = try task(core) else { return }
    let time = "\(day(1 + random.below(6)))T\(10 + random.below(9)):00:00.000Z"
    if random.chance(60) {
      last = "adds a reminder to \(id)"
      _ = try await core.addTaskReminder(taskID: id, reminderAt: time)
    } else {
      last = "sets the reminders of \(id)"
      _ = try await core.setTaskReminders(taskID: id, reminderAts: random.chance(30) ? [] : [time])
    }
  }

  private func editRepeat(_ core: SwiftLorvexCoreService) async throws {
    if random.chance(70) {
      guard let id = try task(core, where: "due_date IS NOT NULL AND recurrence IS NULL") else { return }
      last = "repeats \(id)"
      _ = try await core.setTaskRecurrence(
        taskID: id, rule: .init(freq: random.chance(50) ? .daily : .weekly))
    } else {
      guard let id = try task(core, where: "recurrence IS NOT NULL") else { return }
      last = "stops repeating \(id)"
      _ = try await core.removeTaskRecurrence(taskID: id)
    }
  }

  private func delegate(_ core: SwiftLorvexCoreService) async throws {
    guard let id = try task(core) else { return }
    switch random.below(3) {
    case 0, 1:
      last = "delegates \(id)"
      _ = try await core.delegateTask(id: id, request: word())
    default:
      last = "takes back \(id)"
      _ = try await core.clearTaskDelegation(id: id)
    }
  }

  // MARK: Lists, tags, memory

  private func editList(_ core: SwiftLorvexCoreService) async throws {
    let list = try id(core, "SELECT id FROM lists WHERE id != 'inbox' ORDER BY name, id")
    switch (random.below(8), list) {
    case (4, let list?), (5, let list?):
      last = "describes list \(list)"
      _ = try await core.updateList(
        id: list, name: nil, description: .set(word()), color: nil, icon: nil)
    case (6, let list?):
      last = "colors list \(list)"
      _ = try await core.updateList(
        id: list, name: nil, description: .unset, color: random.pick(Self.colors), icon: nil)
    case (1, let list?):
      last = "renames list \(list)"
      _ = try await core.updateList(
        id: list, name: numbered("L"), description: .unset, color: nil, icon: nil)
    case (2, let list?):
      last = "deletes list \(list)"
      try await core.deleteList(id: list)
    case (3, let list?):
      last = "archives list \(list)"
      _ = try await core.archiveList(id: list)
    case (7, _):
      last = "reorders the lists"
      var lists = try core.read {
        try String.fetchAll($0, sql: "SELECT id FROM lists WHERE archived_at IS NULL ORDER BY name, id")
      }
      lists.shuffle(using: &random)
      _ = try await core.reorderLists(orderedIDs: lists)
    default:
      last = "creates a list"
      _ = try await core.createList(name: numbered("L"), description: nil)
    }
  }

  private func editTag(_ core: SwiftLorvexCoreService) async throws {
    let names = "SELECT display_name FROM tags ORDER BY display_name, id"
    guard let name = try id(core, names) else { return }
    switch random.below(3) {
    case 0:
      let new = random.pick(Self.tags)!
      last = "renames tag \(name) to \(new)"
      try await core.renameTag(oldTag: name, newTag: new)
    case 1:
      guard let target = try id(core, names) else { return }
      last = "merges tag \(name) into \(target)"
      _ = try await core.mergeTags(source: name, target: target)
    default:
      last = "deletes tag \(name)"
      _ = try await core.deleteTag(name: name)
    }
  }

  private func editMemory(_ core: SwiftLorvexCoreService) async throws {
    let key = random.pick(["alpha", "bravo", "charlie"])!
    if random.chance(75) {
      last = "writes memory \(key)"
      _ = try await core.upsertMemory(key: key, content: numbered("m"))
    } else {
      last = "deletes memory \(key)"
      _ = try await core.deleteMemory(key: key)
    }
  }

  // MARK: Habits

  /// Often a name another device may use too, so that two habits merge.
  private func habitName() -> String {
    random.chance(60) ? random.pick(["Read", "Run", "Swim", "Write"])! : numbered("H")
  }

  private func editHabit(_ core: SwiftLorvexCoreService) async throws {
    let day = day(-random.below(6))
    guard random.chance(80), let id = try id(core, "SELECT id FROM habits ORDER BY name, id") else {
      last = "creates a habit"
      _ = try await core.createHabit(name: habitName(), cue: nil, targetCount: 1 + random.below(5))
      return
    }
    switch random.below(12) {
    case 0, 1:
      last = "checks in \(id) \(day)"
      _ = try await core.completeHabit(id: id, date: day)
    case 8, 9:
      let delta = random.pick([-1, 1, 2])!
      last = "counts \(delta) for \(id) \(day)"
      _ = try await core.adjustHabitCompletion(id: id, date: day, delta: delta)
    case 10:
      last = "sets the cue of habit \(id)"
      _ = try await core.updateHabit(
        id: id, name: nil, cue: .set(word()), color: nil, icon: nil, targetCount: nil,
        archived: nil, cadence: nil, milestoneTarget: .unset)
    case 11:
      last = "sets the goal of habit \(id)"
      _ = try await core.updateHabit(
        id: id, name: nil, cue: .unset, color: random.pick(Self.colors), icon: nil,
        targetCount: 1 + random.below(5), archived: nil, cadence: nil, milestoneTarget: .unset)
    case 2:
      last = "clears \(id) \(day)"
      _ = try await core.uncompleteHabit(id: id, date: day)
    case 3:
      last = "skips \(id) \(day)"
      _ = try await core.skipHabit(id: id, date: day)
    case 4:
      last = "unskips \(id) \(day)"
      _ = try await core.unskipHabit(id: id, date: day)
    case 5:
      last = "reminds \(id)"
      _ = try await core.upsertHabitReminderPolicy(
        id: id,
        policy: HabitReminderPolicy(
          id: "", habitID: id, habitName: "", reminderTime: "\(10 + random.below(9)):00",
          enabled: random.chance(80), createdAt: "", updatedAt: ""))
    case 6:
      last = "renames habit \(id)"
      _ = try await core.updateHabit(
        id: id, name: habitName(), cue: .unset, color: nil, icon: nil, targetCount: nil,
        archived: random.chance(25), cadence: nil, milestoneTarget: .unset)
    default:
      last = "deletes habit \(id)"
      _ = try await core.deleteHabit(id: id)
    }
  }

  // MARK: Calendar

  private func editCalendar(_ core: SwiftLorvexCoreService) async throws {
    let repeating = random.chance(60)
    guard random.chance(75),
      let id = try id(
        core,
        """
        SELECT id FROM calendar_events WHERE recurrence IS \(repeating ? "NOT NULL" : "NULL")
        ORDER BY title, id
        """)
    else {
      let start = day(random.below(5))
      last = "creates an event"
      _ = try await core.createCalendarEvent(
        title: numbered("e"), startDate: start, endDate: nil, startTime: "10:00", endTime: "11:00",
        allDay: false, location: nil, notes: nil,
        recurrence: repeating ? .init(freq: random.chance(70) ? .daily : .weekly) : nil,
        timezone: nil, url: nil, color: nil, eventType: nil, personName: nil, attendees: nil)
      return
    }
    let scope = random.pick(["this_only", "this_and_following", "all_in_series"])!
    let occurrence = day(1 + random.below(12))
    switch random.below(8) {
    case 0:
      last = "deletes event \(id)"
      _ = try await core.deleteCalendarEvent(id: id)
    case 1:
      last = "retitles event \(id)"
      _ = try await core.updateCalendarEvent(
        id: id, title: numbered("e"), startDate: nil, endDate: nil, startTime: nil, endTime: nil,
        allDay: nil, location: nil, notes: nil)
    case 2, 3:
      guard let task = try task(core) else { return }
      last = "links \(task) to event \(id)"
      _ = try await core.linkTaskToCalendarEventForMcp(taskID: task, calendarEventID: id)
    case 4:
      last = "deletes \(scope) of \(id) on \(occurrence)"
      _ = try await core.deleteScopedCalendarEvent(
        eventID: id, occurrenceDate: occurrence, scope: scope)
    case 5:
      last = "skips \(occurrence) of \(id)"
      _ = try await core.addCalendarEventException(eventID: id, date: occurrence)
    default:
      last = "edits \(scope) of \(id) on \(occurrence)"
      var updates = ScopedCalendarEventUpdates(title: numbered("e"))
      if random.chance(40) {
        updates.startTime = "12:00"
        updates.endTime = "13:00"
      }
      _ = try await core.editScopedCalendarEvent(
        eventID: id, occurrenceDate: occurrence, scope: scope, updates: updates)
    }
  }

  // MARK: The day

  private func editDay(_ core: SwiftLorvexCoreService) async throws {
    let day = day(-random.below(4))
    switch random.below(7) {
    case 4...6:
      last = "adds to the review of \(day)"
      var patch = DailyReviewPatch()
      switch random.below(3) {
      case 0: patch.mood = 1 + random.below(5)
      case 1: patch.wins = numbered("w")
      default: patch.learnings = numbered("l")
      }
      _ = try await core.amendDailyReview(date: day, patch: patch)
    case 0, 1:
      last = "reviews \(day)"
      _ = try await core.upsertDailyReviewPreservingLinks(
        date: day, summary: numbered("r"), mood: 1 + random.below(5), energyLevel: nil, wins: nil,
        blockers: nil, learnings: nil)
    case 2:
      last = "briefs the day"
      _ = try await core.setDailyBriefingForMcp(date: self.day(0), briefing: numbered("b"))
    default:
      last = "sets working hours"
      _ = try await core.setPreference(
        key: PreferenceKeys.prefWorkingHours,
        value: "{\"start\":\"0\(7 + random.below(3)):00\",\"end\":\"17:00\"}")
    }
  }
}
