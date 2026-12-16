import Foundation
import Testing
@testable import LorvexApple
@testable import LorvexCore

@MainActor
struct WorkspaceInvitationTests {
  @Test func everyDisplayedExampleTeachesARealDateAndDuration() throws {
    let catalog = LorvexL10n.bundle
    let languages = catalog.localizations.filter { $0 != "Base" }
    #expect(languages.contains("zh-Hans"))
    for language in languages {
      let folder = try #require(catalog.url(forResource: language, withExtension: "lproj"))
      let bundle = try #require(Bundle(url: folder))
      let line = bundle.localizedString(forKey: "tasks.empty.example", value: nil, table: "Localizable")
      let reading = LorvexCaptureParser.parse(line, lists: [], todayWeekday: 3, languages: [language])
      #expect(reading.plannedDayOffset == 1, "\(language): \(line)")
      #expect(reading.estimatedMinutes == 20, "\(language): \(line)")
      #expect(!reading.title.isEmpty && reading.title != line, "\(language): \(line)")
    }
  }

  @Test func previewIsAnEditableLineInTheRightListAndDoesNotSave() async throws {
    let core = try makeInMemoryCore()
    let list = try await core.createList(name: "Reading", description: nil)
    let store = AppStore(core: core)
    store.selection = .tasks
    store.setTaskWorkspaceListScope(nil)
    await store.loadTaskWorkspace()
    let view = TasksView(store: store)
    #expect(view.exampleDestination == .inbox)
    let inbox = store.inlineDraft(for: .inbox)
    inbox.title = "Keep my note"
    view.tryExample(in: .inbox)
    #expect(inbox.title == "Keep my note")
    #expect(view.exampleDestination == nil)
    store.setTaskWorkspaceListScope(list.id)
    await store.loadTaskWorkspace()
    let draft = store.inlineDraft(for: .list(list.id))
    view.tryExample(in: .inbox)
    #expect(draft.title.isEmpty)
    #expect(view.exampleDestination == .list(list.id))
    view.tryExample(in: .list(list.id))
    #expect(store.claimQuickAddFocus(store.quickAddFocusToken, draft: draft))
    #expect(draft.title == view.exampleLine)
    #expect(view.exampleDestination == nil)
    #expect(try await core.loadSearchIndexTasks().isEmpty)
    draft.title = "Read a chapter tomorrow 20 min"
    let saved = await store.createInlineTask(draft.title, destination: .list(list.id))
    #expect(saved)
    let rows = try await core.loadSearchIndexTasks()
    #expect(rows.count == 1)
    let id = try #require(rows.first?.id)
    let task = try await core.loadTask(id: id)
    #expect(task.listID == list.id)
    #expect(inbox.title == "Keep my note")
  }

  @Test func searchAndUnsentWorkTakePrecedence() async throws {
    let store = AppStore(core: try makeInMemoryCore())
    store.selection = .tasks
    let view = TasksView(store: store)
    #expect(view.exampleDestination == nil)
    store.searchText = "missing"
    await store.loadTaskWorkspace()
    #expect(view.tasksEmptyState?.action != nil)
    #expect(view.exampleDestination == nil)
    store.searchText = ""
    #expect(view.exampleDestination == nil)
    await store.loadTaskWorkspace()
    let draft = store.inlineDraft(for: view.captureDestination)
    draft.title = "Unsent"
    let line = try #require(draft.takeForSubmission())
    #expect(view.exampleDestination == nil)
    draft.recover(line, restoringIfEmpty: false)
    #expect(view.exampleDestination == nil)
    #expect(draft.unsent.first?.text == "Unsent")
  }

  @Test func loadingAndArchivedHabitsAreNotFirstUse() async throws {
    let core = try makeInMemoryCore()
    let store = AppStore(core: core)
    let board = HabitsWorkspaceView(store: store)
    let memory = MemoryWorkspaceView(store: store)
    #expect(!board.invitesFirstHabit)
    #expect(!memory.isEmptyWorkspace)
    await store.loadMemory()
    #expect(memory.isEmptyWorkspace)
    store.memoryKeyDraft = "hours"
    store.memoryContentDraft = "Leave mornings free"
    #expect(await store.saveMemoryDraft())
    #expect(!memory.isEmptyWorkspace)
    store.habits = try await core.loadHabits(date: store.logicalTodayDateString)
    #expect(!board.invitesFirstHabit)
    await store.loadArchivedHabits()
    #expect(board.invitesFirstHabit)
    let habit = try await core.createHabit(
      name: "Read", cue: nil, icon: nil, color: nil, targetCount: 1, cadence: .daily)
    store.habits = try await core.loadHabits(date: store.logicalTodayDateString)
    #expect(!board.invitesFirstHabit)
    await store.setHabitArchived(habit, archived: true)
    #expect(store.orderedHabits.isEmpty && store.archivedHabits.count == 1)
    #expect(!board.invitesFirstHabit)
  }
}
