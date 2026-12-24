#if os(macOS)
  import AppKit
  import SwiftUI
  import Testing
  @testable import LorvexApple
  @testable import LorvexCore

  @MainActor
  struct MacTaskSearchContextTests {
    @Test
    func broadeningSearchKeepsTheWordsAndTheListDraft() async throws {
      let core = try makeInMemoryCore()
      let list = try await core.createList(name: "Reading", description: nil)
      let match = try await core.createTask(.init(title: "Train timetable"))
      let store = AppStore(core: core)
      store.openTaskListScope(list.id)
      let view = TasksView(store: store)
      store.inlineDraft(for: .list(list.id)).title = "Notes for later"
      store.taskWorkspacePriorityFilter = .p1
      store.searchText = "  Train  "
      await store.loadTaskWorkspace()
      let first = try #require(view.searchMiss)
      #expect(first.query == "Train")
      #expect(view.priorityEmptyState == nil)
      try #require(first.broaden).handler()
      #expect(store.taskWorkspacePriorityFilter == nil)
      #expect(store.taskWorkspaceListScopeID == list.id)
      #expect(view.searchMiss == nil)
      await store.loadTaskWorkspace()
      let searchAll = try #require(view.searchMiss?.broaden)
      store.searchText = "Other"
      searchAll.handler()
      #expect(store.taskWorkspaceListScopeID == list.id)
      store.searchText = "  Train  "
      searchAll.handler()
      #expect(store.taskWorkspaceListScopeID == nil)
      #expect(store.searchText == "  Train  ")
      #expect(view.searchMiss == nil)
      await store.loadTaskWorkspace()
      #expect(store.taskWorkspaceOpenTasks.map(\.id) == [match.id])
      #expect(view.searchMiss == nil)
      store.openTaskListScope(list.id)
      #expect(store.searchText.isEmpty)
      #expect(store.inlineDraft(for: .list(list.id)).title == "Notes for later")
      store.searchText = "Missing"
      await store.loadTaskWorkspace()
      try #require(view.searchMiss).clear()
      #expect(store.searchText.isEmpty)
      #expect(store.taskWorkspaceListScopeID == list.id)
    }

    @Test
    func aLocalMatchStillLetsYouSearchOtherLists() async throws {
      let core = try makeInMemoryCore()
      let list = try await core.createList(name: "Travel", description: nil)
      let local = try await core.createTask(.init(title: "Book the train", listID: list.id))
      let other = try await core.createTask(.init(title: "Book the ferry", listID: list.id))
      let remote = try await core.createTask(.init(title: "Book the venue"))
      let store = AppStore(core: core)
      await store.refresh()
      let view = TasksView(store: store)
      store.openTaskListScope(list.id)
      store.inlineDraft(for: .list(list.id)).title = "Pack"
      store.searchText = " Book "
      #expect(view.workspaceHeader.searchAllTasks == nil)
      await store.loadTaskWorkspace()
      #expect(Set(store.taskWorkspaceOpenTasks.map(\.id)) == [local.id, other.id])
      #expect(view.searchMiss == nil)
      let action = try #require(view.workspaceHeader.searchAllTasks)
      store.setTaskWorkspaceSelection([local.id, other.id])
      #expect(view.workspaceHeader.searchAllTasks == nil)
      action.handler()
      #expect(store.taskWorkspaceListScopeID == list.id)
      #expect(store.taskWorkspaceSelectionCount == 2)
      store.setTaskWorkspaceSelection([])
      store.searchText = "different"
      action.handler()
      #expect(store.taskWorkspaceListScopeID == list.id)
      #expect(view.workspaceHeader.searchAllTasks == nil)
      store.searchText = " Book "
      for width: CGFloat in [380, 540, 860] {
        let header = view.workspaceHeader.frame(width: width)
          .fixedSize(horizontal: false, vertical: true).background(Color(nsColor: .windowBackgroundColor))
        let host = NSHostingView(rootView: header)
        let size = host.fittingSize
        let panel = NSPanel(
          contentRect: NSRect(x: -20000, y: -20000, width: width, height: size.height),
          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.appearance = NSAppearance(named: width == 540 ? .darkAqua : .aqua)
        panel.contentView = host
        panel.orderBack(nil)
        defer { panel.orderOut(nil); panel.contentView = nil }
        try await Task.sleep(for: .milliseconds(200))
        try capture(host, name: "scope-\(Int(width))")
        #expect(size.width == width)
        if width == 860 {
          try clickTrailingAction(in: panel, host: host)
        }
      }
      #expect(store.taskWorkspaceListScopeID == nil)
      #expect(store.searchText == " Book ")
      #expect(view.workspaceHeader.searchAllTasks == nil)
      await store.loadTaskWorkspace()
      #expect(Set(store.taskWorkspaceOpenTasks.map(\.id)) == [local.id, other.id, remote.id])
      #expect(store.inlineDraft(for: .list(list.id)).title == "Pack")
    }

    @Test
    func journalClearsOnlyTheWindowThatRequestedIt() throws {
      let store = AppStore(core: try makeInMemoryCore())
      store.searchText = "Main"
      var detached = "Separate"
      let binding = Binding(get: { detached }, set: { detached = $0 })
      ReviewsWorkspaceView(store: store, windowQuery: binding, mode: .constant(.daily)).clearSearch()
      #expect(detached.isEmpty)
      #expect(store.searchText == "Main")
      ReviewsWorkspaceView(store: store, mode: .constant(.daily)).clearSearch()
      #expect(store.searchText.isEmpty)
    }

    @Test
    func pastedQueryStaysLiteralAndBoundedInTheHeading() {
      let line = "100% %@ 考试\n" + String(repeating: "🌤️", count: 500) + "fin"
      let miss = WorkspaceSearchMiss(query: line) {}
      #expect(miss.title.contains("100% %@ 考试 "))
      #expect(miss.title.contains("fin"))
      #expect(!miss.title.contains("\n"))
      #expect(miss.title.count < 120)
      #expect(miss.query == line)
    }

    @Test
    func originKeepsTheCentralVisibleTitleInPlace() throws {
      func bounds(_ y: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: 0, y: y, width: 500, height: height)
      }
      let rows = [
        ("cut", bounds(-2, 99)), ("first", bounds(6, 20)),
        ("middle", bounds(30, 30)), ("last", bounds(70, 28)), ("hidden", bounds(55, 0)),
      ]
      let origin = try #require(TaskSearchPosition.origin(rows: rows, height: 100))
      #expect(origin.id == "middle")
      #expect(abs(origin.anchor * (100 - 30) - 30) < 0.001)
      #expect(TaskSearchPosition.origin(rows: rows, height: 0) == nil)
      #expect(TaskSearchPosition.origin(rows: [("top", bounds(-1, 40)), ("end", bounds(80, 40))], height: 100) == nil)
    }

    @Test
    func foldingFollowsDisplayedRowsWhileTheFieldIsAheadOfResults() async throws {
      let store = AppStore(core: try await makeSeededInMemoryCore())
      let view = TasksView(store: store)
      store.taskWorkspaceStorage.loadedQuery = ""
      store.searchText = "test"
      #expect(!view.showsSearchResults)
      store.taskWorkspaceStorage.loadedQuery = "test"
      store.searchText = ""
      #expect(view.showsSearchResults)
      store.taskWorkspaceStorage.loadedQuery = ""
      #expect(!view.showsSearchResults)
    }

    @Test
    func countsOnlyCurrentMatchesOnceEvenWhenTwoGroupsShareATask() async throws {
      let store = AppStore(core: try await makeSeededInMemoryCore())
      let view = TasksView(store: store)
      store.searchText = " standing "
      #expect(TaskSearchCount(store) == nil)
      await store.loadTaskWorkspace()
      let match = try #require(store.taskWorkspaceSomedayTasks.first)
      #expect(TaskSearchCount(store)?.label == "1")
      store.taskWorkspaceStorage.scheduledTasks = [match]
      #expect(TaskSearchCount(store)?.count == 1)
      store.taskWorkspaceStorage.scheduledNextOffset = 1
      #expect(TaskSearchCount(store)?.label == "1+")

      store.searchText = "no-such-result-241"
      #expect(store.taskWorkspaceResultQuery == "standing")
      #expect(TaskSearchCount(store) == nil)
      await store.loadTaskWorkspace()
      #expect(TaskSearchCount(store)?.count == 0)
      #expect(view.searchMiss != nil)
      store.searchText = "standing"
      #expect(view.searchMiss == nil)
      store.searchText = ""
      #expect(view.searchMiss == nil)
      await store.loadTaskWorkspace()
      #expect(TaskSearchCount(store) == nil)
    }

    @Test
    func failedNewQueryOffersRetryInsteadOfUnrelatedRows() async throws {
      let preview = try makeInMemoryCore()
      let list = try await preview.createList(name: "Equipment", description: "For the office")
      _ = try await preview.createTask(.init(title: "Order a standing desk", listID: list.id))
      _ = try await preview.createTask(.init(title: "Order a chair", listID: list.id))
      let core = StubCoreService(preview: preview)
      let store = AppStore(core: core)
      store.setTaskWorkspaceListScope(list.id)
      await store.refresh()
      await store.loadTaskWorkspace()
      let row = try #require(store.taskWorkspaceOpenTasks.first)
      store.setTaskWorkspaceSelection([row.id])
      store.searchText = "standing"
      #expect(TasksView(store: store).headerSubtitle == list.description)
      core.listTasksError = .unsupportedOperation("Injected workspace read failure.")
      await store.loadTaskWorkspace()
      #expect(store.taskWorkspaceAllTasks.isEmpty)
      #expect(store.taskWorkspaceSelectedTaskIDs.isEmpty)
      #expect(store.taskWorkspaceLoadFailureMessage != nil)
      #expect(store.errorMessage == nil)
      #expect(TaskSearchCount(store) == nil)
      core.listTasksError = nil
      await store.loadTaskWorkspace()
      #expect(store.taskWorkspaceLoadFailureMessage == nil)
      #expect(store.taskWorkspaceResultQuery == "standing")
      #expect(TaskSearchCount(store)?.count == 1)
    }

    @Test
    func marksOriginalSpellingWithoutChangingOrInterpretingTheTitle() {
      let title = "Łódź · 讨论 **Plan**"
      let text = Text.highlightedTaskTitle(title, matching: "lodz 讨论 plan")
      let hits = text.runs.compactMap { run -> String? in
        guard run.backgroundColor != nil else { return nil }
        return String(text[run.range].characters)
      }
      #expect(String(text.characters) == title)
      #expect(hits == ["Łódź", "讨论", "Plan"])
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_TEST_TASK_SEARCH"] == "1"))
    func localizedSampleResultsCanBeBrowsedInBothModes() async throws {
      let suite = "com.lorvex.tests.search.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      let preview = try await LorvexPreviewCoreFactory.makeUIPreviewSeeded(
        todaySchedule: false, text: LorvexSampleText(language: .zhHans))
      let store = AppStore(core: preview, defaults: defaults)
      await store.refresh()
      store.searchText = "团建"
      await store.loadTaskWorkspace()
      let count = try #require(TaskSearchCount(store)?.count)
      #expect(count >= 2)
      for table in [false, true] {
        defaults.set(table, forKey: "tasks.workspace.isTableMode")
        let view = TasksView(store: store).defaultAppStorage(defaults)
          .frame(width: 860, height: 460).background(Color(nsColor: .windowBackgroundColor))
        let host = NSHostingView(rootView: view)
        let panel = NSPanel(
          contentRect: NSRect(x: -20000, y: -20000, width: 860, height: 460),
          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.contentView = host
        panel.orderBack(nil)
        defer { panel.orderOut(nil); panel.contentView = nil }
        try await Task.sleep(for: .milliseconds(750))
        #expect(TaskSearchCount(store)?.count == count)
        #expect(store.taskWorkspaceStorage.isAuditing == table)
        try capture(host, name: table ? "table" : "list")
      }
    }

    private func clickTrailingAction(in panel: NSPanel, host: NSView) throws {
      let point = host.convert(NSPoint(x: host.bounds.width - 44, y: host.bounds.midY), to: nil)
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(
          NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
            eventNumber: 1, clickCount: 1, pressure: 1))
        panel.sendEvent(event)
      }
    }

    private func capture(_ host: NSView, name: String) throws {
      guard let dir = ProcessInfo.processInfo.environment["LORVEX_TEST_TASK_ROW_CAPTURES"] else { return }
      let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      let png = try #require(bitmap.representation(using: .png, properties: [:]))
      try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("search-\(name).png"))
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_TEST_TASK_SEARCH"] == "1"))
    func searchAndPriorityShareOneLineAndClearingPreservesQuery() async throws {
      let store = AppStore(core: try await makeSeededInMemoryCore())
      for width: CGFloat in [380, 540, 900] {
        store.searchText = ""
        let header = TasksWorkspaceHeader(
          store: store,
          title: width == 540 ? "A very long name for the planning list" : "All Tasks",
          subtitle: width == 540 ? "Reference material" : "", icon: "checklist", iconTint: nil
        )
        .frame(width: width).fixedSize(horizontal: false, vertical: true).background(Color.white)
        let host = NSHostingView(rootView: header)
        let size = host.fittingSize
        let panel = NSPanel(
          contentRect: NSRect(x: -20000, y: -20000, width: width, height: size.height),
          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.appearance = NSAppearance(named: .aqua)
        panel.contentView = host
        panel.orderBack(nil)
        defer { panel.orderOut(nil); panel.contentView = nil }
        store.searchText = "standing"
        store.taskWorkspacePriorityFilter = .p1
        await store.loadTaskWorkspace()
        try await Task.sleep(for: .milliseconds(200))
        #expect(host.fittingSize == size)
        try capture(host, name: String(Int(width)))
        try clickTrailingAction(in: panel, host: host)
        try await Task.sleep(for: .milliseconds(100))
        #expect(store.taskWorkspacePriorityFilter == nil)
        #expect(store.searchText == "standing")
      }
    }
  }
#endif
