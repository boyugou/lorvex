import Foundation
import LorvexCore
import Testing

@testable import LorvexApple
@testable import LorvexMobile

@MainActor
@Test("Today only offers personal additions, before counting, paging or matching search")
func todayAdditionsAcrossPlatforms() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let phone = MobileStore(core: core)
  await phone.refresh()
  let day = phone.logicalTodayString
  let today = try #require(PlannedDayBridge.storageDate(forLogicalDay: day))
  let past = try #require(PlannedDayBridge.storageDate(forLogicalDay: day, addingDays: -1))
  let future = try #require(PlannedDayBridge.storageDate(forLogicalDay: day, addingDays: 2))
  let due = try await core.createTask(.init(title: "Brief due", dueDate: today))
  let late = try await core.createTask(.init(title: "Brief overdue", dueDate: past))
  let running = try await core.createTask(.init(title: "Brief started"))
  _ = try await core.startTask(id: running.id)
  let delegated = try await core.createTask(.init(title: "Brief handed off"))
  _ = try await core.delegateTask(id: delegated.id, request: nil)
  let later = try await core.createTask(.init(title: "Brief later", dueDate: future))
  let undated = try await core.createTask(.init(title: "Brief someday soon"))
  let existing = try await core.loadToday()
  #expect(Set(existing.tasks.map(\.id)) == [due.id, late.id, running.id])
  let first = try await phone.unplannedTodayCandidates(text: "Brief", limit: 1)
  #expect(first.totalMatching == 2)
  let second = try await core.listTasks(query: .todayAdditions(text: "Brief", offset: #require(first.nextOffset)))
  #expect(Set((first.tasks + second.tasks).map(\.id)) == [later.id, undated.id])
  #expect(try await phone.unplannedTodayCandidates(text: "handed").tasks.isEmpty)
  #expect(try await core.planUnscheduledTasks(ids: [later.id], on: "1999-01-01").isEmpty)
  _ = try await core.delegateTask(id: later.id, request: nil)
  _ = try await core.returnDelegatedTask(id: delegated.id, result: "Ready for review")
  let choices = try await phone.unplannedTodayCandidates()
  #expect(Set(choices.tasks.map(\.id)) == [delegated.id, undated.id])
  let changes = try await core.planUnscheduledTasks(
    ids: [due.id, late.id, running.id, later.id, delegated.id], on: day)
  #expect(changes.map(\.id) == [delegated.id])
  for task in [due, late, running, later] {
    #expect(try await core.loadTask(id: task.id).plannedDate == nil)
  }
}

@MainActor
@Test("Mac keeps the draft and makes the actual Today additions one undo and redo")
func macTodayAdditionUndo() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let store = AppStore(core: core)
  await store.refresh()
  let day = store.logicalTodayDateString
  let today = try #require(PlannedDayBridge.storageDate(forLogicalDay: day))
  let future = try #require(PlannedDayBridge.storageDate(forLogicalDay: day, addingDays: 2))
  let task = try await core.createTask(.init(title: "Print", dueDate: future))
  let other = try await core.createTask(.init(title: "Fold"))
  let changed = try await core.createTask(.init(title: "Deliver"))
  let draft = store.inlineDraft(for: .today)
  draft.title = "A separate draft"
  _ = try await core.updateTask(.init(id: changed.id, plannedDate: .set(future)))
  let undo = UndoManager()
  undo.groupsByEvent = false
  var committed = 0
  undo.beginUndoGrouping()
  await store.addToToday([task, other, changed], on: day, undoManager: undo) { committed += 1 }
  undo.endUndoGrouping()
  #expect(committed == 1)
  #expect(store.toastMessage?.contains(changed.title) == true)
  #expect(Set(store.today.tasks.map(\.id)) == [task.id, other.id])
  #expect(try await core.loadTask(id: task.id).dueDate == future)
  #expect(undo.canUndo)
  undo.undo()
  for _ in 0..<150 {
    if store.today.tasks.isEmpty { break }
    try await Task.sleep(for: .milliseconds(20))
  }
  #expect(try await core.loadTask(id: task.id).plannedDate == nil)
  #expect(try await core.loadTask(id: other.id).plannedDate == nil)
  #expect(!undo.canUndo && undo.canRedo)
  undo.redo()
  for _ in 0..<150 {
    if store.today.tasks.count == 2 { break }
    try await Task.sleep(for: .milliseconds(20))
  }
  #expect(try await core.loadTask(id: task.id).plannedDate == today)
  #expect(try await core.loadTask(id: other.id).plannedDate == today)
  #expect(try await core.loadTask(id: changed.id).plannedDate == future)
  #expect(store.inlineDraft(for: .today).title == "A separate draft")
}

@MainActor
@Test("A Mac picker search never carries hidden checks and never understates a partial estimate")
func macTodayChoicesSearch() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let a = try await core.createTask(.init(title: "Alpha", estimatedMinutes: 25))
  let b = try await core.createTask(.init(title: "Beta", estimatedMinutes: 10))
  let c = try await core.createTask(.init(title: "Gamma"))
  var choices = TodayTaskChoices()
  choices.replace([a, b, c], more: true)
  choices.selectedIDs = [a.id, b.id]
  #expect(TodayTaskChoices.summary(choices.selected).contains("35"))
  choices.selectedIDs.insert(c.id)
  #expect(!TodayTaskChoices.summary(choices.selected).contains("35"))
  choices.showMore()
  choices.replace([a, c], more: false)
  #expect(choices.selectedIDs == [a.id, c.id])
  choices.search = "Beta"
  #expect(choices.selectedIDs.isEmpty && choices.tasks.isEmpty)
  choices.replace([b], more: false)
  #expect(choices.selected.isEmpty)
}

@MainActor
@Test("Calendar fills a gap from the day's tasks before undated work, then undoes only the plan")
func calendarTaskPlan() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let phone = MobileStore(core: core)
  await phone.refresh()
  let day = phone.logicalTodayString
  let today = try #require(PlannedDayBridge.storageDate(forLogicalDay: day))
  let local = try #require(PlannedDayBridge.displayDate(forLogicalDay: day))
  let future = try #require(PlannedDayBridge.storageDate(forLogicalDay: day, addingDays: 2))
  let slot = MobileCalendarTaskSlot(.timed(on: local, atMinute: 645, minutes: 15, timeZone: .gmt))
  #expect(slot.day == day && slot.time == 645..<660)
  let midnight = MobileCalendarTaskSlot(.timed(on: local, atMinute: 1425, minutes: 60, timeZone: .gmt))
  #expect(midnight.time == 1425..<1440)
  let untimed = MobileCalendarTaskSlot(.init(start: local, end: local, allDay: true))
  #expect(untimed.time == nil)
  let same = try await core.createTask(.init(title: "Today's item", plannedDate: today))
  let free = try await core.createTask(.init(title: "Book tickets", estimatedMinutes: 45, dueDate: future))
  _ = try await core.createTask(.init(title: "Other day", plannedDate: future))
  let delegated = try await core.createTask(.init(title: "Delegated"))
  _ = try await core.delegateTask(id: delegated.id, request: nil)
  let first = try await phone.calendarTaskChoices(for: slot, text: "", cursor: .init(), limit: 1)
  #expect(first.tasks.map(\.id) == [same.id])
  let cursor = try #require(first.next)
  let second = try await phone.calendarTaskChoices(for: slot, text: "", cursor: cursor)
  #expect(second.tasks.map(\.id) == [free.id] && second.next == nil)
  let search = try await phone.calendarTaskChoices(for: slot, text: "tickets", cursor: .init())
  #expect(search.tasks.map(\.id) == [free.id])
  let dayOnly = try await phone.calendarTaskChoices(for: untimed, text: "", cursor: .init())
  #expect(dayOnly.tasks.map(\.id) == [free.id])

  let planned = await phone.saveCalendarPlan(free, slot: slot)
  #expect(planned)
  let saved = try await core.loadTask(id: free.id)
  #expect(saved.plannedDate == today && saved.plannedTime == slot.time)
  #expect(saved.dueDate == future && saved.estimatedMinutes == 45)
  let remaining = try await phone.calendarTaskChoices(for: slot, text: "", cursor: .init())
  #expect(remaining.tasks.map(\.id) == [same.id])
  await phone.performUndoOffer()
  let restored = try await core.loadTask(id: free.id)
  #expect(restored.plannedDate == nil && restored.plannedTime == nil)
  #expect(restored.dueDate == future && restored.estimatedMinutes == 45)

  let moved = await phone.saveCalendarPlan(restored, slot: untimed)
  #expect(moved)
  let dated = try await core.loadTask(id: free.id)
  #expect(dated.plannedDate == today && dated.plannedTime == nil)
  _ = try await core.updateTask(.init(id: free.id, plannedDate: .set(future)))
  await phone.performUndoOffer()
  #expect(try await core.loadTask(id: free.id).plannedDate == future)

  let filled = await phone.saveCalendarPlan(same, slot: midnight)
  #expect(filled)
  #expect(try await core.loadTask(id: same.id).plannedTime == midnight.time)
  let stale = try await core.planCalendarTask(same, on: day, time: slot.time)
  #expect(stale == nil)
  await phone.performUndoOffer()
  let original = try await core.loadTask(id: same.id)
  #expect(original.plannedDate == today && original.plannedTime == nil)
}
