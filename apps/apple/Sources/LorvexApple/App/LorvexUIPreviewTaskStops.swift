#if DEBUG
  import LorvexCore

  extension LorvexUIPreview {
    @MainActor
    static func emitSearchStops(store: AppStore, query: String) async {
      for selection in [SidebarSelection.tasks, .calendar, .reviews, .memory] {
        store.selection = selection
        if selection == .reviews {
          try? await Task.sleep(for: .seconds(1))
          await emitStop("reviews-before-search")
        }
        if selection == .tasks, let list = tourList(in: store) {
          store.setTaskWorkspaceListScope(list.id)
          store.searchText = query
          try? await Task.sleep(for: .seconds(2))
          await emitStop("list-miss")
          store.setTaskWorkspaceListScope(nil)
        }
        store.searchText = query
        try? await Task.sleep(for: .seconds(2))
        await emitStop("\(selection.rawValue)-miss")
        store.searchText = ""
      }
    }

    /// Sample work outside Today so both the closed and expanded picker
    /// can be checked without touching a personal workspace.
    @MainActor
    static func seedTodayChoices(store: AppStore) async {
      let day = store.logicalTodayDateString
      for (index, entry) in [("Check the venue shortlist", 20), ("Send the invitation", 10), ("Order lunch", 15)]
        .enumerated()
      {
        _ = try? await store.core.createTask(
          .init(
            title: entry.0, estimatedMinutes: entry.1,
            dueDate: PlannedDayBridge.storageDate(forLogicalDay: day, addingDays: index + 1)))
      }
      await store.refresh()
    }

    /// The complete featured card and the ordinary task row in their selected
    /// states, then the first task row just completed: held in place, done,
    /// before it moves to Done. The completed task is reopened afterwards, so
    /// later stops see the same day.
    @MainActor
    static func emitTodaySelectionStops(store: AppStore) async {
      let batch = Set(store.todayOrderedTasks.filter { $0.status.isActive }.prefix(3).map(\.id))
      if batch.count > 1 {
        store.setTodaySelection(batch)
        try? await Task.sleep(for: .seconds(1))
        await emitStop("today-selection")
        store.setTodaySelection([])
      }
      if let featured = store.todayColumnContent.featured {
        store.selectOnlyTodayTask(featured.id)
        try? await Task.sleep(for: .seconds(1))
        await emitStop("today-featured-selected")
        store.setTodaySelection([])
      }
      if let task = store.todayColumnContent.listItems.first {
        store.selectOnlyTodayTask(task.id)
        try? await Task.sleep(for: .seconds(1))
        await emitStop("today-row-selected")
        store.setTodaySelection([])
      }
      if let task = store.todayColumnContent.listItems.first(where: { $0.task.status.isActive })?.task {
        // A long hold, so the capture is taken while the row stands done.
        let duration = store.todayStorage.completionHoldDuration
        store.todayStorage.completionHoldDuration = .seconds(60)
        await store.toggleTaskCompletion(task)
        try? await Task.sleep(for: .seconds(1))
        await emitStop("today-row-completed")
        if let held = store.todayOrderedTasks.first(where: { $0.id == task.id }) {
          await store.toggleTaskCompletion(held)
        }
        store.todayStorage.completionHoldDuration = duration
      }
    }

    /// The Tasks stops that follow the workspace's own: the inspector on
    /// Today's first task, on a task that waits on an unfinished one, and on a
    /// task the assistant handed back; with the stress seed, the inspector on
    /// each of its hardest tasks; then the workspace scoped to a list, and a
    /// search whose matches sit in the notes. Each stop ends with nothing
    /// selected and no scope or search left behind.
    @MainActor
    static func emitTaskStops(store: AppStore) async {
      if usesEmptyStore {
        let view = TasksView(store: store)
        if let destination = view.exampleDestination {
          view.tryExample(in: destination)
          try? await Task.sleep(for: .seconds(0.6))
          await emitStop("tasks-example")
          store.inlineDraft(for: destination).title = ""
        }
      }
      let batch = Set(store.taskWorkspaceOpenTasks.filter { $0.status.isActive }.prefix(3).map(\.id))
      if batch.count > 1 {
        store.setTaskWorkspaceSelection(batch)
        try? await Task.sleep(for: .seconds(1))
        await emitStop("tasks-selection")
        store.setTaskWorkspaceSelection([])
      }
      if let unplanned = store.taskWorkspaceOpenTasks.first(where: { $0.status.isActive && $0.plannedDate == nil }) {
        store.selectedTaskID = unplanned.id
        try? await Task.sleep(for: .seconds(2.5))
        await emitStop("tasks-inspector-unplanned")
        store.selectedTaskID = nil
      }
      if let first = store.today.tasks.first {
        store.selectedTaskID = first.id
        try? await Task.sleep(for: .seconds(2.5))
        await emitStop("tasks-inspector")
        store.selectedTaskID = nil
      }
      if let finished = store.taskWorkspaceCompletedTasks.first {
        store.selectedTaskID = finished.id
        try? await Task.sleep(for: .seconds(2.5))
        await emitStop("tasks-inspector-completed")
        store.selectedTaskID = nil
      }
      if !usesEmptyStore {
        // A task that waits on an unfinished task: Start stays in place
        // but unavailable until that task is done.
        store.selectedTaskID = LorvexPreviewSeedID.venueTask
        try? await Task.sleep(for: .seconds(2.5))
        if store.selectedTask != nil { await emitStop("tasks-inspector-waiting") }
        store.selectedTaskID = nil
      }
      if let replied = store.today.tasks.first(where: { $0.delegation?.state == .returned }) {
        // A task the assistant handed back: its marker in the header, its
        // reply in the assistant's notes.
        store.selectedTaskID = replied.id
        try? await Task.sleep(for: .seconds(2.5))
        await emitStop("tasks-inspector-assistant")
        store.selectedTaskID = nil
      }
      if LorvexStressSeed.isRequested {
        // The stress seed's hardest tasks, one inspector each.
        for (stop, titlePrefix) in LorvexStressSeed.inspectorTasks {
          guard let task = store.taskWorkspaceOpenTasks.first(where: { $0.title.hasPrefix(titlePrefix) })
          else { continue }
          store.selectedTaskID = task.id
          try? await Task.sleep(for: .seconds(2.5))
          await emitStop(stop)
        }
        store.selectedTaskID = nil
      }
      if let list = tourList(in: store) {
        // The same workspace scoped to a list, as the sidebar opens it.
        store.setTaskWorkspaceListScope(list.id)
        try? await Task.sleep(for: .seconds(2.5))
        await emitStop("tasks-list")
        store.setTaskWorkspaceListScope(nil)
      }
      if !usesEmptyStore {
        // A search whose matches sit in the notes: the rows quote the text
        // around the word under each title that lacks it.
        // A localized seed needs a term from its own titles or notes.
        let arguments = CommandLine.arguments
        if let flag = arguments.firstIndex(of: "-uiPreviewTaskSearch"), flag + 1 < arguments.count {
          store.searchText = arguments[flag + 1]
        } else {
          store.searchText = "team"
        }
        try? await Task.sleep(for: .seconds(2.5))
        await emitStop("tasks-search")
        store.searchText = ""
      }
    }
  }
#endif
