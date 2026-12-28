import LorvexCore
import SwiftUI

/// The Tasks tab groups smart collections above Habits and Memory, so
/// the number of lists never changes how far away either workspace is.
/// Opening a collection pushes the scoped task list
/// (``MobileStoreTasksView``). The grid's four cards stand in one row where
/// four fit (a phone on its side, an iPad) and in two rows of two where they
/// do not, never three over one; at accessibility text sizes they stack in
/// one column, where a half-width card would break its name mid-word. A store
/// with no task in any status has nothing for the grid to count, so an
/// invitation to capture the first task stands in its place.
@MainActor
public struct MobileStoreTasksHomeView: View {
  @Bindable var store: MobileStore
  @Environment(\.scenePhase) private var scenePhase
  @State private var suggestion: TaskSuggestion?
  @State private var replies: TaskPageResult?
  #if DEBUG
    @State private var previewOpened = false
  #endif
  @State private var searchQuery = ""
  // A query submitted outside this tab can arrive while its search field
  // is collapsed. Keep the words and an exit visible without reopening the keyboard.
  @State private var submittedQuery: String?
  @State private var presentingSearch = false
  @State private var search = MobileHomeTaskSearch()
  @State private var expandedListQuery: String?
  /// Counts for the smart-collection cards and the Completed / Cancelled rows,
  /// keyed by the scope's description.
  @State private var smartCounts: [String: Int] = [:]
  /// Whether the store holds any task, or nil until the counts load (the grid
  /// shows meanwhile, so a store with tasks never shifts its layout).
  @State private var holdsTasks: Bool?
  @State private var isShowingCreateList = false
  @State private var editingList: LorvexList?
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  public init(store: MobileStore) {
    self.store = store
  }

  /// What the result rows quote a match against: the search text without its
  /// outer whitespace, empty outside a search.
  private var trimmedQuery: String {
    searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var hasQuery: Bool { !trimmedQuery.isEmpty }

  private var showsSubmittedQuery: Bool { hasQuery && submittedQuery == trimmedQuery && !presentingSearch }

  private var searchKey: MobileHomeTaskSearch.Key {
    .init(query: trimmedQuery, revision: store.taskWorkspaceRevision)
  }

  public var body: some View {
    let request = search.request(for: searchKey)
    return Group {
      if hasQuery {
        searchResultsList
      } else {
        overview
      }
    }
    .navigationTitle(showsSubmittedQuery ? trimmedQuery : MobileDestination.tasks.title)
    #if os(iOS)
      // A large title can linger at the leading screen edge behind the
      // search toolbar, or reserve a blank line after returning from a list.
      .navigationBarTitleDisplayMode(hasQuery || horizontalSizeClass == .regular ? .inline : .automatic)
      // At regular width the tab bar names the page, and a large title would
      // sit at the window's edge beside the centered column.
      .toolbar(removing: horizontalSizeClass == .regular && !showsSubmittedQuery ? .title : nil)
      .toolbar {
        if showsSubmittedQuery {
          ToolbarItem(placement: .topBarLeading) {
            Button {
              searchQuery = ""
            } label: {
              Image(systemName: "xmark")
            }
            .accessibilityLabel(
              String(
                localized: "common.clear_search", defaultValue: "Clear Search", table: "Localizable",
                bundle: MobileL10n.bundle)
            )
            .accessibilityIdentifier("mobileTasks.search.clearSubmitted")
          }
        }
      }
    #endif
    .mobileTaskSearch(text: $searchQuery, presentHomeSearch: $presentingSearch)
    .onChange(of: store.pendingTaskSearch, initial: true) { _, words in
      guard let words else { return }
      searchQuery = words
      submittedQuery = words.trimmingCharacters(in: .whitespacesAndNewlines)
      store.pendingTaskSearch = nil
    }
    .onAppear {
      // The outgoing list can dismiss its own search controller as we pop.
      // Restore the field on return so a visible result always has a query.
      if hasQuery && !showsSubmittedQuery { presentingSearch = true }
    }
    #if DEBUG
      .onAppear {
        if let query = MobileSearchDebugState.takeInitialQuery(for: .tasks) {
          searchQuery = query
        }
        if MobileSheetDebugState.take(.newList) { isShowingCreateList = true }
      }
      .task {
        // Dev/QA only: `lorvex://sheet/editlist` raises the Edit List sheet of
        // the first list with a description once the launch seed has landed.
        guard MobileSheetDebugState.pending == .editList else { return }
        await MobileSeedDebugState.waitUntilFinished()
        guard MobileSheetDebugState.take(.editList),
          let list = userLists.first(where: { !($0.description ?? "").isEmpty }) ?? userLists.first
        else { return }
        store.prepareListDraft(for: list)
        editingList = list
      }
    #endif
    // No toolbar ＋: the tab bar's round ＋ already raises capture on every tab,
    // and a second one in the navigation bar was the same action twice.
    // Scopes ride MobileRoute (`.tasksScope`) so they push onto the same typed
    // `tasksRoutePath` as task-detail routes; both resolve through the one
    // MobileRoute destination below.
    .navigationDestination(for: MobileRoute.self) { route in
      MobileStoreRouteView(route: route, store: store) { words in
        searchQuery = words
        presentingSearch = true
        store.tasksRoutePath.removeAll()
      }
    }
    .refreshable {
      await store.refresh()
      await reloadSmartCounts()
    }
    // Background decisions can change the revision after the database
    // lease closes. Cancel those reads and restart on activation.
    .task(id: scenePhase == .active ? store.taskWorkspaceRevision : nil) {
      guard scenePhase == .active, !DatabaseSuspension.isSuspended else { return }
      if store.lists == nil {
        await store.refresh()
      }
      await reloadSmartCounts()
      guard !Task.isCancelled, !DatabaseSuspension.isSuspended else { return }
      await store.loadArchivedLists()
    }
    .onChange(of: trimmedQuery) { _, query in
      if query != submittedQuery { submittedQuery = nil }
      expandedListQuery = nil
      if query.isEmpty { search = MobileHomeTaskSearch() }
    }
    .task(id: request) {
      guard let request else { return }
      if request.offset == 0 {
        guard await LorvexSearchDebounce.shouldSearch(request.key.query) else { return }
      }
      let result = await store.homeTaskSearchPage(
        query: request.key.query, offset: request.offset, covering: request.covering)
      guard !Task.isCancelled else { return }
      search.receive(result, for: request, current: searchKey)
    }
    .suggestionReview(store: store, selection: $suggestion)
    #if DEBUG
      .onChange(of: store.notificationReviewID, initial: true) { _, id in
        guard let id, suggestion == nil else { return }
        store.notificationReviewID = nil
        suggestion = store.reviewCards.first { $0.reviewID == id }
      }
      .task(id: store.reviewCards.first?.id) {
        if !previewOpened, CommandLine.arguments.contains("-lorvexPreviewSuggestionReview"),
          let first = store.reviewCards.first
        {
          previewOpened = true
          if CommandLine.arguments.contains("-lorvexPreviewDeadline") {
            suggestion = store.reviewCards.first { $0.proposal == nil } ?? first
          } else {
            suggestion = store.reviewCards.first { $0.proposal?.draft.recurrence != nil } ?? first
          }
        }
      }
    #endif
    .sheet(isPresented: $isShowingCreateList) {
      MobileStoreCreateListSheet(store: store, isPresented: $isShowingCreateList)
    }
    .sheet(item: $editingList) { list in
      MobileStoreEditListSheet(
        list: list,
        store: store,
        isPresented: Binding(get: { editingList != nil }, set: { if !$0 { editingList = nil } })
      )
    }
    .accessibilityIdentifier("mobileTasksHome.root")
  }

  // MARK: - List row actions

  private func captureButton(_ list: LorvexList) -> some View {
    Button {
      store.openCapture(in: list)
    } label: {
      Label(
        String(
          localized: "capture.capture_task.a11y", defaultValue: "Capture task",
          table: "Localizable", bundle: MobileL10n.bundle), systemImage: "plus")
    }
    .disabled(!store.canStartScopedCapture)
    .accessibilityIdentifier("mobileTasks.capture.\(list.id)")
  }

  private func editButton(_ list: LorvexList) -> some View {
    Button {
      store.prepareListDraft(for: list)
      editingList = list
    } label: {
      Label(
        String(
          localized: "common.edit", defaultValue: "Edit", table: "Localizable",
          bundle: MobileL10n.bundle), systemImage: "pencil")
    }
  }

  private func archiveListButton(_ list: LorvexList) -> some View {
    Button {
      Task { await store.setListArchived(list, archived: true) }
    } label: {
      Label(MobileListArchiveCopy.archive, systemImage: "archivebox")
    }
    .disabled(store.isArchivingList)
  }

  private func deleteListButton(_ list: LorvexList, role: ButtonRole? = nil) -> some View {
    Button(role: role) {
      Task { await store.deleteList(list) }
    } label: {
      Label(
        String(localized: "common.delete", defaultValue: "Delete", table: "Localizable", bundle: MobileL10n.bundle),
        systemImage: "trash")
    }
    .disabled(store.isDeletingList)
  }

  /// Whether `list` has a neighbour to swap with in `direction` in the order
  /// the Lists section shows.
  private func canMove(_ list: LorvexList, _ direction: MobileReorderDirection) -> Bool {
    MobileReorderDirection.moved(list.id, in: userLists.map(\.id), direction) != nil
  }

  private func move(_ list: LorvexList, _ direction: MobileReorderDirection) {
    Task { await store.moveList(list.id, direction) }
  }

  // MARK: - Overview

  private var overview: some View {
    List {
      Section {
        if holdsTasks == false {
          firstTaskInvitation
        } else {
          smartGrid
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden, edges: .top)
        }
        workspaceLinks
          .listRowInsets(EdgeInsets())
          .alignmentGuide(.listRowSeparatorLeading) { _ in LorvexDesign.Spacing.m }
          .alignmentGuide(.listRowSeparatorTrailing) { $0.width - LorvexDesign.Spacing.m }
      }
      .mobileListSectionSpacing(LorvexDesign.Spacing.xs)

      if let replies, !replies.tasks.isEmpty {
        Section {
          AssistantReplyLink(
            page: replies, lists: userLists, core: store.core,
            label: MobileTaskDisplayText.delegation(.assistantReplied),
            loadMore: String(
              localized: "tasks.results.load_more", defaultValue: "Load More", table: "Localizable",
              bundle: MobileL10n.bundle),
            retry: String(
              localized: "common.try_again", defaultValue: "Try Again", table: "Localizable", bundle: MobileL10n.bundle)
          ) { store.openTaskRouteOnCurrentStack($0.id) }
          MobileSuggestionLink(store: store, selection: $suggestion, showsMarker: true)
        }
      } else {
        MobileSuggestionEntry(store: store, selection: $suggestion)
      }

      Section {
        if store.lists == nil {
          MobileSkeletonRows(count: 4)
        } else if userLists.isEmpty {
          // Text only: the header ＋ already owns "new list", so the row points
          // at it instead of repeating the action.
          MobileEmptyState(
            icon: "folder",
            title: String(
              localized: "lists.empty.no_lists", defaultValue: "No Lists", table: "Localizable",
              bundle: MobileL10n.bundle),
            message: String(
              localized: "tasks.lists.empty.message",
              defaultValue: "Tap ＋ to group related tasks into a list — or ask your assistant to.",
              table: "Localizable", bundle: MobileL10n.bundle))
        } else {
          ForEach(userLists) { list in
            NavigationLink(value: MobileRoute.tasksScope(.list(list.id))) {
              MobileListCatalogRow(list: list)
            }
            .swipeActions(edge: .leading, allowsFullSwipe: false) {
              captureButton(list).tint(.accentColor)
              editButton(list).mobileNeutralSwipeStyle()
            }
            // The core never deletes or archives the Inbox, and refuses to
            // delete a list that still holds tasks, so the Inbox has neither
            // action and only an empty list offers Delete; any other list can
            // be archived, which keeps its tasks.
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
              if !list.isInbox {
                if list.totalCount == 0 {
                  deleteListButton(list)
                    .mobileDestructiveSwipeStyle()
                }
                archiveListButton(list)
                  .mobileNeutralSwipeStyle()
              }
            }
            .contextMenu {
              captureButton(list)
              editButton(list)
              Divider()
              MobileReorderMenuItems(
                canMoveUp: canMove(list, .up), canMoveDown: canMove(list, .down),
                moveUp: { move(list, .up) }, moveDown: { move(list, .down) })
              if !list.isInbox {
                Divider()
                archiveListButton(list)
                if list.totalCount == 0 {
                  deleteListButton(list, role: .destructive)
                }
              }
            }
            .mobileReorderActions(
              canMoveUp: canMove(list, .up), canMoveDown: canMove(list, .down),
              moveUp: { move(list, .up) }, moveDown: { move(list, .down) }
            )
            .accessibilityIdentifier("mobileTasks.list.\(list.id)")
          }
        }
      } header: {
        HStack(spacing: LorvexDesign.Spacing.s) {
          Text(
            String(
              localized: "destination.lists", defaultValue: "Lists", table: "Localizable", bundle: MobileL10n.bundle)
          )
          .font(LorvexDesign.Typography.pageLabel)
          .foregroundStyle(LorvexDesign.Palette.taskMetadata)
          .layoutPriority(1)
          Spacer(minLength: 0)
          Button {
            isShowingCreateList = true
          } label: {
            let title = String(
              localized: "lists.new", defaultValue: "New List", table: "Localizable", bundle: MobileL10n.bundle)
            ViewThatFits(in: .horizontal) {
              Label(title, systemImage: "plus").fixedSize()
              Image(systemName: "plus.circle")
            }
            .font(LorvexDesign.Typography.secondaryText.weight(.medium))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .accessibilityLabel(title)
          }
          .buttonStyle(.plain)
          .foregroundStyle(.tint)
          .accessibilityIdentifier("mobileTasks.newList")
        }
        .textCase(nil)
        .mobileFlushHorizontalRowInsets()
      }

      MobileListArchivedSection(
        lists: store.archivedLists,
        isMutating: store.isArchivingList || store.isDeletingList,
        restore: { list in Task { await store.setListArchived(list, archived: false) } },
        delete: { list in Task { await store.deleteList(list) } })

      // The finished and cancelled tasks are history across every list, not
      // lists of their own, so they sit in a card apart from the lists.
      Section {
        // The two history rows carry the same tile and count as the list
        // rows, so both cards share one icon column and separator inset and
        // every destination states its size.
        NavigationLink(value: MobileRoute.tasksScope(.completed)) {
          MobileNavigationRow(
            title: String(
              localized: "tasks.scope.completed", defaultValue: "Completed", table: "Localizable",
              bundle: MobileL10n.bundle),
            systemImage: "checkmark",
            tint: LorvexDesign.Palette.done,
            count: smartCounts[String(describing: MobileTasksScope.completed)])
        }
        .accessibilityIdentifier("mobileTasks.completed")

        NavigationLink(value: MobileRoute.tasksScope(.cancelled)) {
          MobileNavigationRow(
            title: String(
              localized: "tasks.scope.cancelled", defaultValue: "Cancelled", table: "Localizable",
              bundle: MobileL10n.bundle),
            systemImage: "xmark",
            tint: LorvexDesign.Palette.cancelled,
            count: smartCounts[String(describing: MobileTasksScope.cancelled)])
        }
        .accessibilityIdentifier("mobileTasks.cancelled")
      }
    }
  }

  // These workspaces have no tab. Keep them reachable before the first
  // user list even when the list catalog is many screens long.
  private var workspaceLinks: some View {
    ViewThatFits(in: .horizontal) {
      workspaceButtons(columns: 2)
      workspaceButtons(columns: 1)
    }
  }

  private func workspaceButtons(columns: Int) -> some View {
    CollectionGrid(columns: columns) {
      workspaceButton(
        .habits,
        title: String(
          localized: "tasksHome.habits", defaultValue: "Habits", table: "Localizable",
          bundle: MobileL10n.bundle)
      )
      .accessibilityIdentifier("mobileTasks.habits")
      workspaceButton(
        .memory,
        title: String(
          localized: "tasksHome.memory", defaultValue: "Memory", table: "Localizable",
          bundle: MobileL10n.bundle)
      )
      .accessibilityIdentifier("mobileTasks.memory")
    }
  }

  private func workspaceButton(_ destination: MobileDestination, title: String) -> some View {
    Button {
      store.tasksRoutePath.append(.workspace(destination))
    } label: {
      HStack(spacing: LorvexDesign.Spacing.s) {
        MobileIconTile(symbol: destination.systemImage, tint: destination.tileTint, size: 30)
        Text(title)
          .font(LorvexDesign.Typography.secondaryText.weight(.medium))
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Image(systemName: "chevron.forward")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(.tertiary)
      }
      .padding(.horizontal, LorvexDesign.Spacing.m)
      .padding(.vertical, LorvexDesign.Spacing.m)
      .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity)
      .contentShape(Rectangle())
      .accessibilityLabel(title)
    }
    .buttonStyle(.plain)
  }

  nonisolated static let smartGridMinimumCardWidth: CGFloat = 150

  /// Use the longest translated label and count when a column needs more
  /// than the minimum. Balance the rows so four never break three over one.
  nonisolated static func smartGridColumnCount(width: CGFloat, itemCount: Int, idealWidth: CGFloat) -> Int {
    let minimum = max(smartGridMinimumCardWidth, idealWidth)
    if width >= minimum * CGFloat(itemCount) { return max(itemCount, 1) }
    let capacity = max(1, Int((width / minimum).rounded(.down)))
    return LorvexBalancedGrid.columnCount(itemCount: itemCount, capacity: capacity)
  }

  private var smartGrid: some View {
    ViewThatFits(in: .horizontal) {
      collectionCards(inline: true)
      collectionCards(inline: false)
    }
    .padding(.vertical, LorvexDesign.Spacing.sm)
  }

  private func collectionCards(inline: Bool) -> some View {
    CollectionGrid(columns: dynamicTypeSize.isAccessibilitySize ? 1 : nil) {
      // Keep the four destinations static. ViewThatFits can skip dynamic
      // children when it remeasures a candidate after counts arrive.
      collectionButton(.all, inline: inline)
      collectionButton(.scheduled, inline: inline)
      collectionButton(.priority, inline: inline)
      collectionButton(.someday, inline: inline)
    }
  }

  private func collectionButton(_ collection: MobileTaskSmartCollection, inline: Bool) -> some View {
    // A Button (pushing the route programmatically) rather than a
    // NavigationLink, so the grid cards don't carry List disclosure chevrons.
    Button {
      store.tasksRoutePath.append(.tasksScope(collection.scope))
    } label: {
      MobileTaskCollectionCard(
        collection: collection,
        count: smartCounts[String(describing: collection.scope)], inline: inline
      )
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("mobileTasks.collection.\(collection.id)")
  }

  private var firstTaskInvitation: some View {
    let offersExample = store.captureDraft == MobileCaptureDraft()
    let action =
      offersExample
      ? String(
        localized: "tasks.empty.try_example", defaultValue: "Try This Example",
        table: "Localizable", bundle: MobileL10n.bundle)
      : String(
        localized: "capture.capture_task.a11y", defaultValue: "Capture task",
        table: "Localizable", bundle: MobileL10n.bundle)
    let invitation = VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      Text(
        offersExample
          ? MobileCaptureDraft.example.title
          : String(
            localized: "tasks.home.empty.title", defaultValue: "No Tasks Yet",
            table: "Localizable", bundle: MobileL10n.bundle), serifVoice: .panelSentence
      )
      .fixedSize(horizontal: false, vertical: true)
      Label(action, systemImage: "square.and.pencil")
        .font(LorvexDesign.Typography.primaryEmphasis)
        .foregroundStyle(LorvexDesign.Palette.accent)
    }
    return Button(action: store.openFirstTaskCapture) {
      HStack(spacing: LorvexDesign.Spacing.m) {
        invitation
        Spacer(minLength: 0)
        if horizontalSizeClass == .regular && !dynamicTypeSize.isAccessibilitySize {
          LorvexDayLandscape(minutes: store.nowMinutesInProductDay ?? 720)
            .frame(width: 90, height: 34)
            .accessibilityHidden(true)
        }
      }
      .frame(minHeight: 44)
      .padding(.vertical, LorvexDesign.Spacing.xs)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("mobileTasks.firstTask")
  }

  // MARK: - Search results

  private var searchResultsList: some View {
    let lists = MobileHomeTaskSearch.matchingLists(userLists, query: trimmedQuery)
    let page = search.results(for: searchKey)
    // Two destinations leave the first task in reach above the keyboard.
    let previewCount = 2
    let showAll = expandedListQuery == trimmedQuery
    return List {
      if !lists.isEmpty {
        Section {
          ForEach(lists.prefix(showAll ? lists.count : previewCount)) { list in
            NavigationLink(value: MobileRoute.tasksScope(.list(list.id))) {
              MobileListCatalogRow(list: list, searchQuery: trimmedQuery)
            }
            .swipeActions(edge: .leading, allowsFullSwipe: false) {
              captureButton(list).tint(.accentColor)
            }
            .contextMenu { captureButton(list) }
            .accessibilityIdentifier("mobileTasks.search.list.\(list.id)")
          }
        } header: {
          if lists.count > previewCount {
            Button {
              lorvexAnimated(LorvexDesign.Motion.quick) {
                expandedListQuery = showAll ? nil : trimmedQuery
              }
            } label: {
              HStack {
                Text(MobileDestination.lists.title)
                Text(lists.count, format: .number).monospacedDigit()
                Spacer()
                Text(showAll ? MobileTodayCalmCopy.briefingLess : MobileTodayCalmCopy.briefingMore)
                  .foregroundStyle(.tint)
                MobileFoldChevron(isExpanded: showAll)
              }
              .frame(minHeight: 44)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(LorvexDesign.Palette.taskMetadata)
            .lorvexFoldState(isExpanded: showAll)
            .accessibilityIdentifier("mobileTasks.search.moreLists")
          } else {
            Text(MobileDestination.lists.title)
              .foregroundStyle(LorvexDesign.Palette.taskMetadata)
          }
        }
      }
      if let page {
        ForEach(MobileTaskWorkspaceStatus.allCases) { status in
          let rows = page.tasks.filter(status.includes)
          if !rows.isEmpty {
            Section {
              ForEach(rows) { task in
                MobileActionTaskRow(
                  task: task,
                  isBlocked: page.blockedTaskIDs.contains(task.id),
                  isMutating: store.taskIsMutating(task.id),
                  actions: store.rowActions(for: task.id),
                  searchQuery: trimmedQuery, listName: store.owningListName(for: task)
                )
              }
            } header: {
              Text(searchSectionTitle(status))
                .foregroundStyle(LorvexDesign.Palette.taskMetadata)
            }
          }
        }
      }
      if search.failed(for: searchKey) {
        Button(
          String(
            localized: "common.try_again", defaultValue: "Try Again",
            table: "Localizable", bundle: MobileL10n.bundle)
        ) { search.retry() }
      } else if search.request(for: searchKey) != nil {
        if page == nil && lists.isEmpty {
          MobileSkeletonRows(count: 3)
        } else {
          ProgressView().frame(maxWidth: .infinity)
        }
      } else if page?.nextOffset != nil {
        Button(
          String(
            localized: "tasks.results.load_more", defaultValue: "Load More",
            table: "Localizable", bundle: MobileL10n.bundle)
        ) { search.loadMore() }
        .accessibilityIdentifier("mobileTasks.search.moreTasks")
      } else if lists.isEmpty && page?.tasks.isEmpty == true && store.lists != nil {
        MobileTaskSearchMiss(query: trimmedQuery)
      }
    }
    .scrollDismissesKeyboard(.interactively)
  }

  private func searchSectionTitle(_ status: MobileTaskWorkspaceStatus) -> String {
    status == .open ? MobileDestination.tasks.title : status.collection.displayTitle(store: store)
  }

  // MARK: - Data

  private var userLists: [LorvexList] {
    store.lists?.lists ?? []
  }

  /// Each scope counts its full matching set in the store. Read just one row.
  private func reloadSmartCounts() async {
    // Publish one coherent set. A superseded refresh must not overwrite
    // the counts from the workspace revision that followed a capture.
    let revision = store.taskWorkspaceRevision
    var counts: [String: Int] = [:]
    for scope in MobileTaskSmartCollection.grid.map(\.scope) + [.completed, .cancelled] {
      guard !Task.isCancelled, !DatabaseSuspension.isSuspended else { return }
      let page = await store.taskWorkspacePage(scope: scope, query: "", limit: 1)
      guard !Task.isCancelled, !DatabaseSuspension.isSuspended, revision == store.taskWorkspaceRevision else { return }
      counts[String(describing: scope)] = page.totalMatching
    }
    let holds = counts.values.contains { $0 > 0 } ? true : await store.holdsAnyTask()
    guard !Task.isCancelled, !DatabaseSuspension.isSuspended, revision == store.taskWorkspaceRevision else { return }
    let page = try? await store.core.listTasks(query: .assistantReplies())
    guard !Task.isCancelled, !DatabaseSuspension.isSuspended, revision == store.taskWorkspaceRevision else { return }
    replies = page
    smartCounts = counts
    if holds != holdsTasks {
      lorvexAnimated(LorvexDesign.Motion.standard) { holdsTasks = holds }
    }
  }
}

/// For the four task collections, choose columns during layout so the
/// first frame already knows the width of a wide iPad. The paired
/// workspace links supply their own fixed count.
private struct CollectionGrid: Layout {
  let columns: Int?

  func makeCache(subviews: Subviews) -> CGFloat {
    subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
  }

  private func columnCount(width: CGFloat, items: Int, widest: CGFloat) -> Int {
    columns ?? MobileStoreTasksHomeView.smartGridColumnCount(width: width, itemCount: items, idealWidth: widest)
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache widest: inout CGFloat) -> CGSize {
    guard !subviews.isEmpty else { return .zero }
    // Let ViewThatFits try the other label arrangement before dropping
    // below two columns on the phone.
    let ideal =
      columns.map { CGFloat($0) * widest }
      ?? 2 * max(widest, MobileStoreTasksHomeView.smartGridMinimumCardWidth)
    let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? ideal
    let columns = columnCount(width: width, items: subviews.count, widest: widest)
    let rows = (subviews.count + columns - 1) / columns
    let cellWidth = width / CGFloat(columns)
    let height = subviews.map { $0.sizeThatFits(.init(width: cellWidth, height: nil)).height }.max() ?? 0
    return CGSize(width: width, height: CGFloat(rows) * height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache widest: inout CGFloat) {
    guard !subviews.isEmpty else { return }
    let columns = columnCount(width: bounds.width, items: subviews.count, widest: widest)
    let rows = (subviews.count + columns - 1) / columns
    let dx = bounds.width / CGFloat(columns)
    let dy = bounds.height / CGFloat(rows)
    for (index, child) in subviews.enumerated() {
      child.place(
        at: CGPoint(x: bounds.minX + CGFloat(index % columns) * dx, y: bounds.minY + CGFloat(index / columns) * dy),
        anchor: .topLeading, proposal: .init(width: dx, height: dy))
    }
  }
}

/// Anchor the count to its own label even when the next column is close.
struct MobileTaskCollectionCard: View {
  let collection: MobileTaskSmartCollection
  let count: Int?
  let inline: Bool

  private var icon: some View {
    MobileIconTile(symbol: collection.systemImage, tint: collection.tint, size: 30)
  }

  private var number: some View {
    // Measure two digits even before the read finishes. Larger counts can
    // still grow, but 9 becoming 10 must not move the lists beneath a tap.
    ZStack {
      Text(verbatim: "88").hidden()
      Text(verbatim: count?.formatted() ?? "—")
        .contentTransition(.numericText())
    }
    .font(LorvexDesign.Typography.tertiaryText.weight(.medium).monospacedDigit())
    .foregroundStyle(LorvexDesign.Palette.taskMetadata)
    .padding(.horizontal, LorvexDesign.Spacing.xs)
    .padding(.vertical, LorvexDesign.Spacing.xxs)
    .background(LorvexDesign.Palette.insetFill, in: Capsule())
  }

  var body: some View {
    let title = Text(collection.title).font(LorvexDesign.Typography.secondaryText.weight(.medium))
    Group {
      if inline {
        HStack(spacing: LorvexDesign.Spacing.s) {
          icon
          HStack(spacing: LorvexDesign.Spacing.sm) {
            title.fixedSize()
            number.fixedSize()
          }
        }
      } else {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          HStack(spacing: LorvexDesign.Spacing.s) {
            icon
            number
          }
          title.fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .padding(.leading, LorvexDesign.Spacing.m)
    .padding([.vertical, .trailing], LorvexDesign.Spacing.s)
    .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity, alignment: .leading)
    .contentShape(Rectangle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(collection.title)
    .accessibilityValue(count.map(MobileL10n.taskCount) ?? "")
  }
}
