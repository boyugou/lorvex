import LorvexCore

enum MobileNewListDestination {
  case openList
  case capture
}

extension LorvexTask {
  /// Unfiled tasks belong to Inbox. Never substitute Inbox for an unknown list.
  func mobileListName(in lists: [LorvexList]) -> String? {
    let id = listID ?? LorvexListNaming.inboxID
    return lists.first { $0.id == id }?.displayName
      ?? (id == LorvexListNaming.inboxID ? LorvexListNaming.localizedInboxName : nil)
  }
}

extension MobileStore {
  func owningListName(for task: LorvexTask) -> String? {
    task.mobileListName(in: lists?.lists ?? [])
  }

  public var canCreateListDraft: Bool {
    listDraft.canSubmit && !isCreatingList
  }

  public var canUpdateListDraft: Bool {
    listDraft.canSubmit && !isUpdatingList
  }

  public func prepareListDraft(for list: LorvexList) {
    listDraft = MobileListDraft(list: list)
  }

  /// Reset the shared list draft to empty before presenting the create sheet.
  /// `listDraft` is reused by the edit flow (``prepareListDraft(for:)``), and a
  /// save leaves its fields for the closing sheet, so a create sheet would
  /// otherwise inherit the last edited or saved list's name and description.
  public func beginCreateListDraft() {
    listDraft = MobileListDraft()
  }

  @discardableResult
  public func createDraftList() async -> Bool {
    await createDraftList(destination: .openList)
  }

  func createDraftList(destination: MobileNewListDestination) async -> Bool {
    guard canCreateListDraft else { return false }
    isCreatingList = true
    defer { isCreatingList = false }
    guard
      let created = await performCanonicalMutation({
        try await core.createList(
          name: listDraft.trimmedName,
          description: listDraft.trimmedDescription.isEmpty ? nil : listDraft.trimmedDescription,
          color: listDraft.color,
          icon: listDraft.icon
        )
      })
    else { return false }

    // The draft keeps what the sheet shows while it slides away; the next
    // create or edit sets it up again (`beginCreateListDraft`, `prepareListDraft`).
    // The catalog must hold the new list before its screen opens, or the route
    // would read it as missing. A failed reload still adds the created row.
    await reconcileAfterCommittedMutation(source: "ios.list.create.reconcile") {
      lists = try await core.loadLists()
    }
    if lists == nil { lists = ListCatalogSnapshot(lists: [created]) }
    if lists?.lists.contains(where: { $0.id == created.id }) == false {
      lists?.lists.append(created)
    }
    switch destination {
    case .openList:
      openListRouteOnCurrentStack(created.id)
    case .capture:
      guard isPresentingCapture, !isCapturing else { return true }
      let line = captureLine(in: captureDraft.plan, keepTitle: captureDraft.keepsOriginalTitle)
      captureDraft.chooseList(id: created.id, name: created.displayName, for: line)
    }
    return true
  }

  @discardableResult
  public func updateList(_ list: LorvexList) async -> Bool {
    guard canUpdateListDraft else { return false }
    isUpdatingList = true
    defer { isUpdatingList = false }
    let draft = listDraft
    let baseline = draft.baseline
    let name = draft.trimmedName
    let description = draft.trimmedDescription
    // Only the fields the user changed from the draft's baseline are sent; nil
    // and `.unset` leave the others as stored, including a change another
    // writer made while the sheet was open. A description the user emptied
    // clears it, and an empty color or icon is the default the user went back to.
    guard
      await performCanonicalMutation({
        try await core.updateList(
          id: list.id,
          name: name == baseline?.name
            ? nil
            : LorvexListNaming.nameToStore(
              id: list.id, storedName: baseline?.storedName ?? list.name, editedName: name),
          description: description == baseline?.description
            ? .unset : description.isEmpty ? .clear : .set(description),
          color: draft.color == baseline?.color ? nil : draft.color ?? "",
          icon: draft.icon == baseline?.icon ? nil : draft.icon ?? ""
        )
      }) != nil
    else { return false }
    await reconcileAfterCommittedMutation(source: "ios.list.update.reconcile") {
      lists = try await core.loadLists()
    }
    return true
  }

  @discardableResult
  public func deleteList(_ list: LorvexList) async -> Bool {
    guard !isDeletingList else { return false }
    isDeletingList = true
    defer { isDeletingList = false }
    guard await performCanonicalMutation({ try await core.deleteList(id: list.id) }) != nil
    else { return false }
    // Close the list's screen as soon as the delete commits, before the
    // catalog reload, so a failed reload cannot strand it.
    removeRoutes(toList: list.id)
    archivedLists.removeAll { $0.id == list.id }
    await reconcileAfterCommittedMutation(source: "ios.list.delete.reconcile") {
      lists = try await core.loadLists()
    }
    return true
  }

  /// Archives `list`, or restores an archived one. An archived list keeps every
  /// task and its history but leaves the active Lists screen and the list
  /// pickers; restoring brings it back. Archiving closes the list's own screen,
  /// wherever it is open, once the write commits. Returns whether the write
  /// committed.
  @discardableResult
  public func setListArchived(_ list: LorvexList, archived: Bool) async -> Bool {
    guard !isArchivingList else { return false }
    isArchivingList = true
    defer { isArchivingList = false }
    guard
      await performCanonicalMutation({
        if archived {
          _ = try await core.archiveList(id: list.id)
        } else {
          _ = try await core.unarchiveList(id: list.id)
        }
      }) != nil
    else { return false }
    if archived { removeRoutes(toList: list.id) }
    await reconcileAfterCommittedMutation(source: "ios.list.archive.reconcile") {
      lists = try await core.loadLists()
    }
    await loadArchivedLists()
    return true
  }

  /// Moves list `id` one place in the order of the active lists and saves the
  /// new order, which reaches the other devices like any other edit. A list
  /// already at that end of the order, an unknown list, and a move while
  /// another is still saving change nothing and return false.
  @discardableResult
  func moveList(_ id: LorvexList.ID, _ direction: MobileReorderDirection) async -> Bool {
    guard !isReorderingLists,
      let order = MobileReorderDirection.moved(id, in: (lists?.lists ?? []).map(\.id), direction)
    else { return false }
    isReorderingLists = true
    defer { isReorderingLists = false }
    do {
      let reordered = try await core.reorderLists(orderedIDs: order)
      lorvexAnimated(LorvexDesign.Motion.quick) { lists = reordered }
      return true
    } catch {
      await presentUserFacingError(error)
      return false
    }
  }

  /// Loads the archived lists for the Lists screen's restore section. A failed
  /// read keeps the last list rather than raising an error: the section is
  /// secondary to the active lists above it.
  public func loadArchivedLists() async {
    guard let loaded = try? await core.loadArchivedLists() else { return }
    archivedLists = loaded.lists
    archivedListsAreLoaded = true
  }

  /// Re-reads the archived lists once the Lists screen has loaded them, so an
  /// archive, restore, rename, or deletion made elsewhere (the assistant, the
  /// Mac) shows in the restore section while the screen is open. Before the
  /// first load the list stays unread.
  func reloadArchivedListsIfLoaded() async {
    guard archivedListsAreLoaded else { return }
    await loadArchivedLists()
  }

  /// Pops every screen of list `id` from every tab's stack, so a deleted
  /// list's screen closes wherever it was open.
  private func removeRoutes(toList id: LorvexList.ID) {
    func belongs(_ route: MobileRoute) -> Bool {
      if case .tasksScope(let scope) = route { scope.listID == id } else { false }
    }
    routePath.removeAll(where: belongs)
    tasksRoutePath.removeAll(where: belongs)
    calendarRoutePath.removeAll(where: belongs)
    reviewRoutePath.removeAll(where: belongs)
  }

  /// Moves every task in `ids` to list `listID` in one core call; the lists'
  /// counts follow, since a task mutation reloads them. A task already in the
  /// list stays where it is. Returns whether the move committed. A move that
  /// changed a task offers its undo, which files each task back into the list
  /// it came from.
  @discardableResult
  public func moveTasks(_ ids: [LorvexTask.ID], toListID listID: LorvexList.ID) async -> Bool {
    let uniqueIDs = stableUniqueTaskIDs(ids)
    guard !uniqueIDs.isEmpty else { return false }
    var origin: [LorvexTask.ID: LorvexList.ID] = [:]
    for id in uniqueIDs {
      if let task = try? await core.loadTask(id: id) {
        origin[id] = task.listID ?? LorvexListNaming.inboxID
      }
    }
    guard let movedIDs = await fileTasks(uniqueIDs, toListID: listID) else { return false }
    let changedIDs = movedIDs.filter { (origin[$0] ?? LorvexListNaming.inboxID) != listID }
    if !changedIDs.isEmpty {
      let back = Dictionary(grouping: changedIDs) { origin[$0] ?? LorvexListNaming.inboxID }
        .map { TaskListMoveStep(ids: $0.value, listID: $0.key) }
        .sorted { $0.listID < $1.listID }
      offerListMoveUndo(
        back: back, movedCount: changedIDs.count, toListID: listID)
    }
    return true
  }

  /// Files `ids` into list `listID` without offering an undo, which is what
  /// undoing a move runs. Returns the ids the core moved (those already in the
  /// list stay put), or nil when the move did not commit.
  @discardableResult
  func fileTasks(_ ids: [LorvexTask.ID], toListID listID: LorvexList.ID) async -> [LorvexTask.ID]? {
    var movedIDs: [LorvexTask.ID] = []
    let committed = await mutateTaskReturningToday(affectedIDs: ids) {
      movedIDs = try await self.core.batchMoveTasks(ids: ids, toListID: listID).moved.map(\.id)
      return await self.todayAfterCommittedMutation(source: "ios.task.move.reconcile")
    }
    guard committed else { return nil }
    feedbackProvider.playFeedback(.taskMoved)
    return movedIDs
  }
}
