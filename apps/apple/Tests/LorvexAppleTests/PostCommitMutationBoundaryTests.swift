import Foundation
import LorvexCore
import Testing

@testable import LorvexApple
@testable import LorvexMobile

private struct PostCommitRefreshProbeError: Error {}

@MainActor
@Test("macOS preserves a committed mutation when derived reconciliation fails")
func macOSPostCommitReconciliationIsDiagnosticOnly() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = AppStore(core: core)

  let result = await store.performCanonicalMutation { "committed-id" }
  await store.reconcileAfterCommittedMutation(source: "test.macos.post_commit") {
    throw PostCommitRefreshProbeError()
  }

  #expect(result == "committed-id")
  #expect(store.errorMessage == nil)
  let logs = try await core.loadRecentLogs(
    limit: 10, offset: 0, since: nil, levels: nil,
    sources: ["error_log"], redact: false)
  #expect(logs.entries.contains { $0.origin == "test.macos.post_commit" })
}

@MainActor
@Test("macOS inline create stays successful when its loaded workspace cannot reload")
func macOSInlineCreateWorkspaceFailureIsDiagnosticOnly() async throws {
  let preview = try await makeSeededInMemoryCore()
  let core = StubCoreService(preview: preview)
  let store = AppStore(core: core)
  await store.loadTaskWorkspace()
  #expect(store.taskWorkspaceHasLoaded)

  core.listTasksError = .unsupportedOperation("Injected workspace read failure.")
  await store.createInlineTask("Durable post-commit capture", destination: .inbox)

  #expect(store.errorMessage == nil)
  let page = try await preview.listTasks(
    status: "all", listID: nil, priority: nil, text: "Durable post-commit capture",
    limit: 10, offset: 0)
  #expect(page.tasks.contains { $0.title == "Durable post-commit capture" })
  let logs = try await preview.loadRecentLogs(
    limit: 10, offset: 0, since: nil, levels: nil,
    sources: ["error_log"], redact: false)
  #expect(logs.entries.contains { $0.origin == "macos.task.create_inline.reconcile" })
}

@MainActor
@Test("iPhone preserves a committed mutation when derived reconciliation fails")
func mobilePostCommitReconciliationIsDiagnosticOnly() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core)

  let result = await store.performCanonicalMutation { "committed-id" }
  await store.reconcileAfterCommittedMutation(source: "test.ios.post_commit") {
    throw PostCommitRefreshProbeError()
  }

  #expect(result == "committed-id")
  #expect(store.errorMessage == nil)
  let logs = try await core.loadRecentLogs(
    limit: 10, offset: 0, since: nil, levels: nil,
    sources: ["error_log"], redact: false)
  #expect(logs.entries.contains { $0.origin == "test.ios.post_commit" })
}

// A save that tells its caller whether it saved reports its own write: once
// the write commits it is saved, whatever the reload after it does, so a sheet
// closes instead of offering Save again for a change already stored.

@MainActor
@Test("macOS reports a committed list edit as saved when the lists cannot reload")
func macOSListEditIsSavedWhenTheListsCannotReload() async throws {
  let preview = try await makeSeededInMemoryCore()
  let core = StubCoreService(preview: preview)
  let store = AppStore(core: core)
  await store.refresh()
  let list = try #require(store.lists?.lists.first { $0.id == LorvexPreviewSeedID.appleNativeList })
  let draft = ListDraft(editing: list)
  draft.name = "Apple Platform"
  core.loadListsError = .unsupportedOperation("Injected list read failure.")

  #expect(await store.updateList(from: draft))
  #expect(draft.saveState == .saved)
  #expect(store.errorMessage == nil)
  #expect(try await preview.getList(id: list.id).name == "Apple Platform")
}

@MainActor
@Test("macOS judges a list edit by its own write, not by an error already on screen")
func macOSListEditIsJudgedByItsOwnWrite() async throws {
  let preview = try await makeSeededInMemoryCore()
  let store = AppStore(core: preview)
  await store.refresh()
  let list = try #require(store.lists?.lists.first { $0.id == LorvexPreviewSeedID.appleNativeList })

  // An alert the person has not read yet says nothing about this save.
  store.errorMessage = "Couldn't sync."
  let saved = ListDraft(editing: list)
  saved.name = "Apple Platform"
  #expect(await store.updateList(from: saved))
  #expect(saved.saveState == .saved)

  // A write that fails reports so, and the form can be saved again.
  store.errorMessage = nil
  let other = try await preview.createList(
    name: "Errands", description: nil, color: nil, icon: nil)
  let stale = ListDraft(editing: other)
  stale.name = "Weekend errands"
  try await preview.deleteList(id: other.id)
  #expect(!(await store.updateList(from: stale)))
  #expect(stale.saveState == .editing)
  #expect(store.errorMessage != nil)
}

@MainActor
@Test("macOS reports a committed event edit as saved when the timeline cannot reload")
func macOSEventEditIsSavedWhenTheTimelineCannotReload() async throws {
  let preview = try await makeSeededInMemoryCore()
  let saved = try await preview.createCalendarEvent(
    title: "Standup", startDate: "2026-12-15", endDate: nil, startTime: "09:00",
    endTime: "09:30", allDay: false, location: nil, notes: nil, recurrence: nil,
    timezone: nil, url: nil, color: nil, eventType: nil, personName: nil, attendees: nil)
  let timeline = try await preview.loadCalendarTimeline(from: "2026-12-15", to: "2026-12-15")
  let event = try #require(timeline.events.first { $0.eventID == saved.id })
  let core = StubCoreService(preview: preview)
  core.forwardsCalendarUpdates = true
  let store = AppStore(core: core)
  await store.refresh()
  let draft = store.calendarEventDraft(editing: event)
  draft.title = "Planning"
  core.loadCalendarTimelineError = .unsupportedOperation("Injected timeline read failure.")

  #expect(await store.updateCalendarEvent(from: draft))
  #expect(draft.saveState == .saved)
  #expect(store.errorMessage == nil)
  #expect(try #require(await preview.getCalendarEvent(id: saved.id)).title == "Planning")
}

@MainActor
@Test("iPhone reports a committed list edit as saved when the lists cannot reload")
func mobileListEditIsSavedWhenTheListsCannotReload() async throws {
  let preview = try await makeSeededInMemoryCore()
  let core = StubCoreService(preview: preview)
  let store = MobileStore(core: core)
  await store.refresh()
  let list = try #require(store.lists?.lists.first { $0.id == LorvexPreviewSeedID.appleNativeList })
  store.prepareListDraft(for: list)
  store.listDraft.name = "Apple Platform"
  core.loadListsError = .unsupportedOperation("Injected list read failure.")

  #expect(await store.updateList(list))
  #expect(store.errorMessage == nil)
  #expect(try await preview.getList(id: list.id).name == "Apple Platform")
}

@MainActor
@Test("iPhone reports a committed permanent delete as done when Today cannot reload")
func mobilePermanentDeleteIsDoneWhenTodayCannotReload() async throws {
  let preview = try await makeSeededInMemoryCore()
  let core = StubCoreService(preview: preview)
  let store = MobileStore(core: core)
  await store.refresh()
  core.loadTodayError = .unsupportedOperation("Injected Today read failure.")

  #expect(await store.permanentlyDeleteTask(LorvexPreviewSeedID.venueTask))
  #expect(store.errorMessage == nil)
  #expect((try? await preview.loadTask(id: LorvexPreviewSeedID.venueTask)) == nil)
}

private struct MemoryReloadProbeError: Error {}

@MainActor
@Test("iPhone shows and selects a saved memory entry when the memory cannot reload")
func mobileMemorySaveShowsTheEntryWhenTheMemoryCannotReload() async throws {
  let preview = try await makeSeededInMemoryCore()
  let core = StubCoreService(preview: preview)
  let store = MobileStore(core: core)
  await store.loadMemorySnapshot()
  store.memoryKeyDraft = "travel_preferences"
  store.memoryContentDraft = "Aisle seat."
  core.loadMemoryGate = { throw MemoryReloadProbeError() }

  #expect(await store.saveMemoryDraft())
  #expect(store.errorMessage == nil)
  #expect(store.selectedMemoryKey == "travel_preferences")
  #expect(store.memory?.entries.contains { $0.key == "travel_preferences" } == true)
}

// An action that writes and then reloads reports the write, not the reload: a
// reload that throws after the write committed is logged, the actions that
// follow it (Undo, a toast, the selection) still run, and no alert is shown for
// a change that is stored.

private func reconcileFailureWasLogged(
  by source: String, in core: any LorvexCoreServicing
) async throws -> Bool {
  let logs = try await core.loadRecentLogs(
    limit: 50, offset: 0, since: nil, levels: nil, sources: ["error_log"], redact: false)
  return logs.entries.contains { $0.origin == source }
}

@MainActor
@Test("macOS keeps a committed task cancel and its Undo when the lists cannot reload")
func macOSCancelKeepsItsUndoWhenTheListsCannotReload() async throws {
  let preview = try await makeSeededInMemoryCore()
  let core = StubCoreService(preview: preview)
  let store = AppStore(core: core)
  await store.refresh()
  let id = try #require(store.today.tasks.first?.id)
  store.selectedTaskID = id
  let undoManager = UndoManager()
  core.loadListsError = .unsupportedOperation("Injected list read failure.")

  await store.cancelSelectedTask(undoManager: undoManager)

  #expect(try await preview.loadTask(id: id).status == .cancelled)
  #expect(store.errorMessage == nil)
  #expect(undoManager.canUndo)
  #expect(try await reconcileFailureWasLogged(by: "macos.task.surfaces.reconcile", in: preview))
}

@MainActor
@Test("macOS keeps a committed list move, its toast and its Undo when Today cannot reload")
func macOSListMoveKeepsItsUndoWhenTodayCannotReload() async throws {
  let preview = try await makeSeededInMemoryCore()
  let core = StubCoreService(preview: preview)
  core.forwardsBatchMoves = true
  let store = AppStore(core: core)
  let personal = try await preview.createList(name: "Personal", description: nil)
  await store.refresh()
  let undoManager = UndoManager()
  core.loadTodayError = .unsupportedOperation("Injected Today read failure.")

  await store.moveTasks(
    ids: [LorvexPreviewSeedID.agendaTask], toListID: personal.id, undoManager: undoManager)

  #expect(try await preview.loadTask(id: LorvexPreviewSeedID.agendaTask).listID == personal.id)
  #expect(store.errorMessage == nil)
  #expect(store.toastMessage == AppStore.moveToastMessage(count: 1, listName: "Personal"))
  #expect(undoManager.canUndo)
  #expect(try await reconcileFailureWasLogged(by: "macos.task.move.reconcile", in: preview))
}

@MainActor
@Test("macOS keeps a committed plan change and its Undo when Today cannot reload")
func macOSPlanChangeKeepsItsUndoWhenTodayCannotReload() async throws {
  let preview = try await makeSeededInMemoryCore()
  let core = StubCoreService(preview: preview)
  let store = AppStore(core: core)
  let task = try await preview.createTask(title: "Write the launch note", notes: "")
  await store.refresh()
  let undoManager = UndoManager()
  core.loadTodayError = .unsupportedOperation("Injected Today read failure.")

  await store.planTasks(
    ids: [task.id], on: try #require(Calendar.current.date(byAdding: .day, value: 1, to: Date())),
    time: .dayOnly, undoManager: undoManager)

  #expect(try await preview.loadTask(id: task.id).plannedDate != nil)
  #expect(store.errorMessage == nil)
  #expect(undoManager.canUndo)
  #expect(try await reconcileFailureWasLogged(by: "macos.task.plan.today.reconcile", in: preview))
}

@MainActor
@Test("macOS keeps a committed list archive, and leaves it, when the lists cannot reload")
func macOSArchiveListIsDoneWhenTheListsCannotReload() async throws {
  let preview = try await makeSeededInMemoryCore()
  let core = StubCoreService(preview: preview)
  let store = AppStore(core: core)
  await store.refresh()
  var list = try #require(store.lists?.lists.first { $0.id == LorvexPreviewSeedID.appleNativeList })
  // First in the catalog, so a stale catalog would offer it as the next selection.
  let order = [list.id] + (store.lists?.lists.map(\.id).filter { $0 != list.id } ?? [])
  _ = try await preview.reorderLists(orderedIDs: order)
  await store.refresh()
  list = try #require(store.lists?.lists.first)
  #expect(list.id == LorvexPreviewSeedID.appleNativeList)
  store.selectedListID = list.id
  core.loadListsError = .unsupportedOperation("Injected list read failure.")

  await store.archiveList(list)

  #expect(try await preview.getList(id: list.id).isArchived)
  #expect(store.errorMessage == nil)
  // The catalog still shows the archived list, so the selection moves on from it.
  #expect(store.selectedListID != list.id)
  #expect(try await reconcileFailureWasLogged(by: "macos.list.archive.reconcile", in: preview))
}

@MainActor
@Test("macOS keeps a started task with no alert when the loaded Tasks workspace cannot reload")
func macOSStartShowsNoAlertWhenTheTasksWorkspaceCannotReload() async throws {
  let preview = try await makeSeededInMemoryCore()
  let core = StubCoreService(preview: preview)
  let store = AppStore(core: core)
  await store.refresh()
  await store.loadTaskWorkspace()
  #expect(store.taskWorkspaceHasLoaded)
  let id = try #require(store.today.tasks.first { $0.status == .open }?.id)
  store.selectedTaskID = id
  core.listTasksError = .unsupportedOperation("Injected workspace read failure.")

  await store.startSelectedTask()

  #expect(try await preview.loadTask(id: id).status == .inProgress)
  #expect(store.errorMessage == nil)
  #expect(store.selectedTaskID == id)
  #expect(try await reconcileFailureWasLogged(by: "macos.tasks.workspace.reconcile", in: preview))
}

@MainActor
@Test("macOS keeps a committed batch completion and its Undo when the lists cannot reload")
func macOSBatchCompletionKeepsItsUndoWhenTheListsCannotReload() async throws {
  let preview = try await makeSeededInMemoryCore()
  let core = StubCoreService(preview: preview)
  let store = AppStore(core: core)
  await store.refresh()
  await store.loadTaskWorkspace()
  let id = try #require(store.today.tasks.first { $0.status == .open }?.id)
  store.taskWorkspaceStorage.selectedTaskIDs = [id]
  #expect(store.taskWorkspaceSelectedTasks.map(\.id) == [id])
  let undoManager = UndoManager()
  core.loadListsError = .unsupportedOperation("Injected list read failure.")

  await store.completeBatch(on: .taskWorkspace, undoManager: undoManager)

  #expect(try await preview.loadTask(id: id).status == .completed)
  #expect(store.errorMessage == nil)
  #expect(undoManager.canUndo)
  #expect(try await reconcileFailureWasLogged(by: "macos.task.batch.reconcile", in: preview))
}

@MainActor
@Test("macOS keeps a committed event move and its Undo when the timeline cannot reload")
func macOSEventMoveKeepsItsUndoWhenTheTimelineCannotReload() async throws {
  let preview = try await makeSeededInMemoryCore()
  let saved = try await preview.createCalendarEvent(
    title: "Standup", startDate: "2026-12-15", endDate: nil, startTime: "09:00",
    endTime: "09:30", allDay: false, location: nil, notes: nil, recurrence: nil,
    timezone: nil, url: nil, color: nil, eventType: nil, personName: nil, attendees: nil)
  let timeline = try await preview.loadCalendarTimeline(from: "2026-12-15", to: "2026-12-15")
  let event = try #require(timeline.events.first { $0.eventID == saved.id })
  let core = StubCoreService(preview: preview)
  core.forwardsCalendarUpdates = true
  let store = AppStore(core: core)
  await store.refresh()
  let undoManager = UndoManager()
  core.loadCalendarTimelineError = .unsupportedOperation("Injected timeline read failure.")
  let start = try #require(event.projection?.start).addingTimeInterval(2 * 3600)

  await store.rescheduleCalendarEvent(
    event, newStart: start, newEnd: start.addingTimeInterval(1800), undoManager: undoManager)

  #expect(try #require(await preview.getCalendarEvent(id: saved.id)).startTime != "09:00")
  #expect(store.errorMessage == nil)
  #expect(undoManager.canUndo)
  #expect(try await reconcileFailureWasLogged(by: "macos.calendar.reschedule.reconcile", in: preview))
}
