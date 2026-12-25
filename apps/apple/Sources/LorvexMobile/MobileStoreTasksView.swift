import LorvexCore
import SwiftUI

/// The scoped task list — the drill-in from the Tasks home. Shows the tasks for
/// one ``MobileTasksScope`` (a smart collection or a list), querying the core
/// task corpus directly rather than reusing the small Today snapshot. Scoped to
/// a list, it is that list's only screen, whichever way it opened, and
/// ``MobileListScopeChrome`` adds the list's description and its Edit / Delete
/// menu.
@MainActor
public struct MobileStoreTasksView: View {
  @Bindable var store: MobileStore
  let scope: MobileTasksScope
  let scopeTitle: String
  @Environment(\.horizontalSizeClass) var horizontalSizeClass
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.scenePhase) var scenePhase
  private let broadenSearch: (@MainActor (String) -> Void)?
  @State var results = MobileScopedTaskResults()
  var query: String { results.query }
  var page: MobileTaskWorkspacePage { results.page }
  @State var isLoading = false
  @State var isLoadingMore = false
  /// A reload requested while a `loadMore` (or another `load`) was in flight,
  /// deferred so it can't write `page` concurrently. Drained when the in-flight
  /// load settles, so a mutation/inbound reload issued while the next page loads
  /// is never silently dropped, leaving resolved tasks or stale-query rows on
  /// screen.
  @State var pendingReload = false
  /// True while the footer below the last loaded row is on screen. A settled
  /// load reads it to fetch the next page without waiting for another scroll.
  @State var isLoadedEndVisible = false
  @State var selectedTaskID: LorvexTask.ID?
  /// The row an arrow key or Return just selected, which the list scrolls
  /// into view. A tap selects without setting it, so the row the person
  /// touched stays where it is.
  @State var keyboardScrollTarget: LorvexTask.ID?
  @State var isBatchSelecting = false
  /// How many someday, completed and cancelled tasks this list holds.
  @State var history: [MobileTaskWorkspaceStatus: Int] = [:]
  @FocusState var isTaskListFocused: Bool

  public init(
    store: MobileStore,
    scope: MobileTasksScope = .all,
    scopeTitle: String = MobileDestination.tasks.title,
    broadenSearch: (@MainActor (String) -> Void)? = nil
  ) {
    self.store = store
    self.scope = scope
    self.scopeTitle = scopeTitle
    self.broadenSearch = broadenSearch
  }

  // Keep the current presentation through a background refresh. Changing
  // the query clears loadedKey, so no previous list leaks into a search.
  private var captureList: LorvexList? {
    guard case .list(let id) = scope, !isBatchSelecting, query.isEmpty,
      results.loadedKey?.scope == scope, !results.failed, page.nextOffset == nil
    else { return nil }
    return store.lists?.lists.first { $0.id == id && !$0.isArchived }
  }

  private var addTaskTitle: String {
    String(
      localized: "tasks.list.add", defaultValue: "Add a Task",
      table: "Localizable", bundle: MobileL10n.bundle)
  }

  public var body: some View {
    Group {
      if let emptyList = captureList, page.totalMatching == 0,
        MobileTaskWorkspaceStatus.history.allSatisfy({ history[$0] == 0 })
      {
        MobileCatalogInvitation(
          minutes: store.nowMinutesInProductDay ?? 720,
          title: scope.emptyTitle,
          question: String(
            localized: "tasks.list.first.question", defaultValue: "What goes on this list?",
            table: "Localizable", bundle: MobileL10n.bundle),
          buttonTitle: addTaskTitle,
          identifier: "mobileTasks.list.addFirst", canCreate: store.canStartScopedCapture
        ) { store.openCapture(in: emptyList) }
      } else if horizontalSizeClass == .regular {
        regularBody
      } else {
        compactBody
      }
    }
    // While selecting, the title carries the live count (Photos/Mail idiom),
    // so the bottom bar can stay a single uncluttered row of actions; otherwise
    // it names the scope (the collection or list this drill-in is showing).
    .navigationTitle(isBatchSelecting ? batchSelectionTitle : scopeTitle)
    // Replace the tab bar with the contextual action bar during selection
    // (Photos idiom) rather than stacking two bars at the bottom. `.tabBar`
    // placement is iOS-only (LorvexMobile also compiles on the macOS host).
    #if os(iOS)
      // At accessibility sizes the large title clips a translated selection
      // count. Keep a stable inline title through both sides of Select.
      .navigationBarTitleDisplayMode(typeSize.isAccessibilitySize || !query.isEmpty ? .inline : .automatic)
      .toolbar(isBatchSelecting ? .hidden : .visible, for: .tabBar)
    #endif
    .toolbar {
      if isBatchSelecting || !page.tasks.isEmpty || scope.listID == nil || !query.isEmpty {
        Button {
          toggleBatchSelectionMode()
        } label: {
          // Words, as Mail and Files write them: a glyph here would repeat the
          // Tasks tab's checklist and read as a jump to Tasks.
          Text(
            isBatchSelecting
              ? String(
                localized: "common.done", defaultValue: "Done", table: "Localizable",
                bundle: MobileL10n.bundle)
              : String(
                localized: "tasks.batch.select", defaultValue: "Select", table: "Localizable",
                bundle: MobileL10n.bundle))
        }
        // Never disable while batch selecting, or an emptied page would trap the
        // user in selection mode with no way back out.
        .disabled(!isBatchSelecting && (page.tasks.isEmpty || isLoading))
        .lorvexToolbarHoverEffect()
        .accessibilityIdentifier("mobileTasks.batch.toggle")
      }
    }
    .modifier(
      MobileListScopeChrome(
        store: store, scope: scope, isBatchSelecting: isBatchSelecting,
        isSearching: !query.isEmpty)
    )
    .refreshable {
      await store.refresh()
      await load()
    }
    .mobileTaskSearch(text: $results.text)
    .task(id: scenePhase == .active ? loadKey : nil) {
      guard scenePhase == .active else { return }
      guard await LorvexSearchDebounce.shouldSearch(query) else { return }
      await load()
      #if DEBUG
        if MobileStore.debugAutoBatchSelectTasks, !isBatchSelecting, !page.tasks.isEmpty {
          isBatchSelecting = true
          results.selection = Set(page.tasks.prefix(2).map(\.id))
        }
      #endif
    }
    // The Tasks home (this view's stack root) owns the MobileRoute destination,
    // so task-detail pushes from here resolve there — declaring it again would
    // collide.
    .safeAreaInset(edge: .bottom) {
      if isBatchSelecting {
        MobileTaskBatchActionBar(
          canCompleteOrDefer: !batchActionIDs(done: false).isEmpty,
          canReopen: !batchActionIDs(done: true).isEmpty,
          canMove: !results.selection.isEmpty,
          moveTargets: batchMoveTargets,
          isMutating: store.isMutatingTask,
          complete: { Task { await performBatchComplete() } },
          deferTask: { Task { await performBatchDefer() } },
          reopen: { Task { await performBatchReopen() } },
          move: { listID in Task { await performBatchMove(toListID: listID) } }
        )
        .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
    .accessibilityIdentifier("mobileTasks.root")
  }

  /// Title shown while batch selecting — the live count stands in for the
  /// "Tasks" title (Photos/Mail idiom), keeping the count out of the action bar.
  private var batchSelectionTitle: String {
    results.selection.isEmpty
      ? String(
        localized: "tasks.batch.title.empty", defaultValue: "Select Tasks", table: "Localizable",
        bundle: MobileL10n.bundle)
      : String(
        localized: "tasks.batch.title.count",
        defaultValue: "\(results.selection.count) selected",
        table: "Localizable", bundle: MobileL10n.bundle)
  }

  // A list and its history can both be mounted. Each page remembers its
  // own row. Only the visible page may drive navigation or the task cache.
  private var presentsTask: Bool {
    isFrontmost && !isBatchSelecting && results.loadedKey != nil
  }

  private var regularSelection: Binding<LorvexTask.ID?> {
    Binding(
      get: { presentsTask ? selectedTaskID : nil },
      set: { id in
        guard presentsTask else { return }
        selectedTaskID = id
        store.selectTask(id)
      }
    )
  }

  private var isFrontmost: Bool {
    !store.showsTaskPage && (store.frontmostTasksScope.map { $0 == scope } ?? true)
  }

  private var regularBody: some View {
    MobileAdaptiveListDetail(
      selection: regularSelection,
      first: presentsTask && !results.failed ? page.tasks.first?.id : nil,
      listOnly: isBatchSelecting || (results.loadedKey != nil && page.tasks.isEmpty)
    ) {
      taskList
    } detail: { id in
      MobileStoreRouteView(route: .task(id), store: store)
    } placeholder: {
      Color.clear.accessibilityHidden(true)
    }
  }

  private var compactBody: some View {
    taskList
  }

  private var taskList: some View {
    ScrollViewReader { proxy in
      // The pane's buttons drive selection. Native solid selection turns
      // titles white but leaves due dates and other colored labels on blue.
      List(selection: horizontalSizeClass == .regular ? nil : $selectedTaskID) {
        if query.isEmpty, !page.tasks.isEmpty, scope == .scheduled || scope.baseStatus == .completed {
          datedSections
          if !results.failed, page.nextOffset != nil {
            Section { loadingMore }
          }
        } else {
          ungroupedSection
        }
        if case .list(let listID) = scope, query.isEmpty, !isBatchSelecting, !results.failed, page.nextOffset == nil {
          MobileListHistorySection(store: store, listID: listID, counts: history)
        }
        if results.failed {
          Button(
            String(
              localized: "common.try_again", defaultValue: "Try Again",
              table: "Localizable", bundle: MobileL10n.bundle)
          ) { Task { await load() } }
        }
      }
      .scrollDismissesKeyboard(.interactively)
      // A selectable List already participates in keyboard focus. A
      // second focus target on the collection can re-enter its layout
      // during an iPadOS 26.5 push from a list into its history.
      .focused($isTaskListFocused)
      .onAppear(perform: seedTaskListFocusIfNeeded)
      .onChange(of: keyboardScrollTarget) { _, taskID in
        guard let taskID else { return }
        keyboardScrollTarget = nil
        // The least scroll that shows the row, as the Mac list moves with the
        // keyboard.
        lorvexAnimated(LorvexDesign.Motion.quick) { proxy.scrollTo(taskID, anchor: nil) }
      }
      .onKeyPress(.upArrow) {
        moveTaskSelection(by: -1) ? .handled : .ignored
      }
      .onKeyPress(.downArrow) {
        moveTaskSelection(by: 1) ? .handled : .ignored
      }
      .onKeyPress(.return) {
        openSelectedTaskFromKeyboard() ? .handled : .ignored
      }
    }
  }

  // “All” here only covers active work. In search it could otherwise
  // suggest the count already includes completed and cancelled tasks.
  private var searchScopeTitle: String {
    scope == .all ? LorvexTask.Status.open.localizedName : scopeTitle
  }

  private var searchOutsideScope: (() -> Void)? {
    guard !query.isEmpty, !isBatchSelecting, !results.failed, results.loadedKey == loadKey,
      let broadenSearch
    else { return nil }
    let words = query
    return {
      guard !isBatchSelecting, query == words else { return }
      broadenSearch(words)
    }
  }

  private var ungroupedSection: some View {
    Section {
      if !page.tasks.isEmpty {
        taskRows(page.tasks)
      } else if !results.failed {
        if results.loadedKey == nil {
          MobileSkeletonRows(count: query.isEmpty ? 5 : 3)
        } else if !query.isEmpty {
          MobileTaskSearchMiss(query: query, broaden: searchOutsideScope)
        } else if captureList == nil {
          MobileStoreTaskEmptyState(store: store, title: scope.emptyTitle, message: scope.emptyMessage)
        }
      }
      if let list = captureList {
        Button {
          store.openCapture(in: list)
        } label: {
          HStack(spacing: LorvexDesign.Spacing.m) {
            Image(systemName: "plus").font(.body.weight(.medium)).mobileTaskCircleFrame()
            Text(addTaskTitle).font(LorvexDesign.Typography.primaryText)
          }
          .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
          .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(!store.canStartScopedCapture)
        .accessibilityIdentifier("mobileTasks.list.add")
      }
    } header: {
      if page.tasks.isEmpty, captureList != nil {
        Text(scope.emptyTitle).textCase(nil)
      } else if !query.isEmpty {
        if !page.tasks.isEmpty, let broaden = searchOutsideScope {
          MobileTaskSearchHeader(scope: searchScopeTitle, count: page.totalMatching, broaden: broaden)
        } else {
          HStack {
            Text(verbatim: searchScopeTitle)
            Spacer(minLength: LorvexDesign.Spacing.s)
            if isBatchSelecting && !results.selection.isEmpty {
              Text(batchSelectionTitle)
            } else if !page.tasks.isEmpty {
              Text(page.totalMatching, format: .number).monospacedDigit()
            }
          }
          .textCase(nil)
          .foregroundStyle(LorvexDesign.Palette.taskMetadata)
          .accessibilityElement(children: .combine)
        }
      }
    } footer: {
      if !results.failed, page.nextOffset != nil { loadingMore }
    }
  }

  private var datedSections: some View {
    let history = scope.baseStatus == .completed
    let zone = store.logicalTimeZone
    let groups = Dictionary(grouping: page.tasks) { task in
      let date = history ? task.completionDay(timeZone: zone) : (task.plannedDate ?? task.dueDate)
      return date.map(LorvexDateFormatters.ymdUTC.string(from:)) ?? ""
    }
    let days = history ? groups.keys.sorted(by: >) : groups.keys.sorted()
    return ForEach(days, id: \.self) { day in
      Section {
        taskRows(groups[day] ?? [], on: day)
          .environment(\.lorvexTaskRowDay, day)
      } header: {
        if let date = LorvexDateFormatters.ymdUTC.date(from: day) {
          MobileAgendaHeading(storageDate: date, today: store.logicalTodayString)
        }
      }
      .mobileListSectionSpacing(LorvexDesign.Spacing.l)
    }
  }

  private func taskRows(_ tasks: [LorvexTask], on day: String? = nil) -> some View {
    ForEach(tasks) { task in
      let clock = typeSize.isAccessibilitySize ? nil : day.flatMap { MobileAgendaClock(task: task, day: $0) }
      let finished = day == nil ? nil : task.completionTime(timeZone: store.logicalTimeZone)
      taskRow(task, clock: clock, finished: finished)
        .id(task.id)
    }
  }

  /// Reaching the end of the loaded rows fetches the next page, so the list
  /// scrolls on without a Load More button.
  private var loadingMore: some View {
    ProgressView()
      .frame(maxWidth: .infinity)
      .accessibilityLabel(
        String(
          localized: "tasks.results.loading_more", defaultValue: "Loading more tasks",
          table: "Localizable", bundle: MobileL10n.bundle)
      )
      .accessibilityIdentifier("mobileTasks.loadingMore")
      .onAppear {
        isLoadedEndVisible = true
        loadMoreIfAtLoadedEnd()
      }
      .onDisappear { isLoadedEndVisible = false }
  }

  private var previewBackground: some View {
    LorvexDesign.Palette.card
      .overlay(LorvexDesign.Palette.selectionFill)
      .overlay(alignment: .leading) {
        Capsule()
          .fill(Color.accentColor)
          .frame(width: 3)
          .padding(.vertical, LorvexDesign.Spacing.m)
          .padding(.leading, LorvexDesign.Spacing.s)
      }
      .accessibilityHidden(true)
  }

  @ViewBuilder
  private func taskRow(_ task: LorvexTask, clock: MobileAgendaClock?, finished: String?) -> some View {
    let listName = scope.listID == nil ? store.owningListName(for: task) : nil
    if horizontalSizeClass == .regular || isBatchSelecting {
      let previewed = horizontalSizeClass == .regular && regularSelection.wrappedValue == task.id
      MobileTaskWorkspaceSelectableRow(
        task: task,
        isMutating: store.taskIsMutating(task.id),
        select: {
          if isBatchSelecting {
            toggleBatchSelection(task.id)
          } else {
            regularSelection.wrappedValue = task.id
          }
        },
        isBatchSelecting: isBatchSelecting,
        isBatchSelected: results.selection.contains(task.id),
        isPreviewed: previewed,
        actions: store.rowActions(for: task.id) { await load() },
        isBlocked: page.blockedTaskIDs.contains(task.id),
        timeLabel: finished, searchQuery: query, listName: listName, clock: clock
      )
      .tag(task.id)
      .listRowBackground(previewed ? previewBackground : nil)
    } else {
      MobileActionTaskRow(
        task: task,
        isBlocked: page.blockedTaskIDs.contains(task.id),
        isMutating: store.taskIsMutating(task.id),
        actions: store.rowActions(for: task.id) { await load() },
        timeLabel: finished, searchQuery: query, listName: listName, clock: clock
      )
    }
  }

}

extension View {
  func mobileTaskSearch(text: Binding<String>, presentHomeSearch: Binding<Bool>? = nil) -> some View {
    let prompt =
      presentHomeSearch != nil
      ? String(
        localized: "tasks.home.search.prompt", defaultValue: "Search tasks and lists",
        table: "Localizable", bundle: MobileL10n.bundle)
      : String(
        localized: "tasks.search.prompt", defaultValue: "Search tasks",
        table: "Localizable", bundle: MobileL10n.bundle)
    return mobileCatalogSearch(text: text, prompt: prompt, isPresented: presentHomeSearch)
  }
}

extension MobileAgendaHeading {
  /// All three day keys already represent whole days stored at UTC midnight.
  init(storageDate date: Date, today: String) {
    let offset = lorvexDayOffset(from: today, to: date)
    let name: String
    if let offset, (-1...1).contains(offset) {
      name = LorvexDayPhrase.phrase(for: date, logicalDay: today, position: .leading)
    } else {
      name = LorvexDateFormatters.string(date, template: "EEEE", timeZone: .gmt, position: .leading)
    }
    var calendar = Calendar.autoupdatingCurrent
    calendar.timeZone = .gmt
    let thisYear =
      LorvexDateFormatters.ymdUTC.date(from: today).map {
        calendar.isDate(date, equalTo: $0, toGranularity: .year)
      } ?? false
    let stamp = LorvexDateFormatters.string(date, template: thisYear ? "MMMd" : "yMMMd", timeZone: .gmt)
    self.init(name: name, dateText: stamp, highlighted: offset == 0)
  }
}
