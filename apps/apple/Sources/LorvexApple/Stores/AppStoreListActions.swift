import Foundation
import LorvexCore

extension AppStore {
  /// Creates the list `draft` holds and selects it. Returns the new list's
  /// identity, or nil when the draft was not `.editing` or the write failed
  /// (the error is then in `errorMessage` and the draft is `.editing` again).
  @discardableResult
  func createList(from draft: ListDraft) async -> LorvexList.ID? {
    guard draft.saveState == .editing else { return nil }
    draft.saveState = .saving
    guard
      let list = await performCanonicalMutation({
        try await core.createList(
          name: draft.trimmedName,
          description: draft.description.trimmedNilIfEmpty,
          color: draft.color,
          icon: draft.icon
        )
      })
    else {
      draft.saveState = .editing
      return nil
    }

    // The create is durable at this point. Preserve the new identity even if a
    // derived list/detail reload fails afterward.
    draft.saveState = .saved
    selectedListID = list.id
    await reconcileAfterCommittedMutation(source: "macos.list.create.reconcile") {
      lists = try await core.loadLists()
      try await loadSelectedListDetail()
    }
    return list.id
  }

  /// Saves the edit `draft` holds onto the list it was made from, and
  /// returns whether it saved. Does nothing for a draft of a new list or one
  /// that is not `.editing`; a failed save leaves the draft `.editing` again.
  @discardableResult
  func updateList(from draft: ListDraft) async -> Bool {
    guard let list = draft.editedList, draft.saveState == .editing else { return false }
    draft.saveState = .saving
    let saved = await saveListEdit(draft, to: list)
    draft.saveState = saved ? .saved : .editing
    return saved
  }

  /// Writes the edit `draft` holds onto `list` and returns whether the write
  /// committed. The reload after it is best effort.
  private func saveListEdit(_ draft: ListDraft, to list: LorvexList) async -> Bool {
    let baseline = draft.baseline
    let name = draft.trimmedName
    let description = draft.description.trimmingCharacters(in: .whitespacesAndNewlines)
    // Only the fields the user changed from the baseline are sent; nil and
    // `.unset` leave the others as stored, including a change another writer
    // made while the sheet was open. A description the user emptied clears it, and
    // an empty color or icon is the default the user went back to.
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
    await reconcileAfterCommittedMutation(source: "macos.list.update.reconcile") {
      lists = try await core.loadLists()
      selectedListID = list.id
      try await loadSelectedListDetail()
    }
    return true
  }

  func deleteList(_ list: LorvexList) async {
    await perform {
      try await core.deleteList(id: list.id)
      await reconcileAfterCommittedMutation(source: "macos.list.delete.reconcile") {
        lists = try await core.loadLists()
        archivedLists = try await core.loadArchivedLists()
      }
      if selectedListID == list.id {
        // A catalog reload that failed leaves the removed list in `lists`, so
        // the next selection is chosen from the lists that remain.
        selectedListID = lists?.lists.first { $0.id != list.id }?.id
        await reconcileAfterCommittedMutation(source: "macos.list.delete.detail.reconcile") {
          try await loadSelectedListDetail()
        }
      }
      // The Tasks workspace scope drives the sidebar selection and quick-add
      // routing; left pointing at a deleted list it shows a stale empty scope
      // and silently creates tasks into a list the core no longer has.
      if taskWorkspaceListScopeID == list.id {
        setTaskWorkspaceListScope(nil)
        await loadTaskWorkspaceAfterCommittedMutation()
      }
    }
  }

  /// Retires a list from the active set while keeping it and all its tasks.
  /// Mirrors ``deleteList(_:)``'s selection/scope cleanup since an archived list
  /// also drops out of the active Lists section, but the list itself survives in
  /// the Archived section and can be restored via ``unarchiveList(_:)``.
  func archiveList(_ list: LorvexList) async {
    await perform {
      _ = try await core.archiveList(id: list.id)
      await reconcileAfterCommittedMutation(source: "macos.list.archive.reconcile") {
        lists = try await core.loadLists()
        archivedLists = try await core.loadArchivedLists()
      }
      if selectedListID == list.id {
        // A catalog reload that failed leaves the archived list in `lists`, so
        // the next selection is chosen from the lists that remain.
        selectedListID = lists?.lists.first { $0.id != list.id }?.id
        await reconcileAfterCommittedMutation(source: "macos.list.archive.detail.reconcile") {
          try await loadSelectedListDetail()
        }
      }
      if taskWorkspaceListScopeID == list.id {
        setTaskWorkspaceListScope(nil)
        await loadTaskWorkspaceAfterCommittedMutation()
      }
    }
  }

  /// Returns an archived list to the active set. An archived list can stay
  /// selected, so when it is the one shown its detail is re-read to drop the
  /// archived header.
  func unarchiveList(_ list: LorvexList) async {
    await perform {
      _ = try await core.unarchiveList(id: list.id)
      await reconcileAfterCommittedMutation(source: "macos.list.unarchive.reconcile") {
        lists = try await core.loadLists()
        archivedLists = try await core.loadArchivedLists()
      }
      if selectedListID == list.id {
        await reconcileAfterCommittedMutation(source: "macos.list.unarchive.detail.reconcile") {
          try await loadSelectedListDetail()
        }
      }
    }
  }

  /// Puts away tasks an assistant created. No list shows them after that; Assistant Activity
  /// brings them back.
  func archiveTasks(_ ids: [LorvexTask.ID]) async {
    await changeArchivedTasks(ids) { _ = try await $0.archiveTask(id: $1) }
  }

  /// Brings back tasks that were put in the Trash.
  func restoreArchivedTasks(_ ids: [LorvexTask.ID]) async {
    await changeArchivedTasks(ids) { _ = try await $0.unarchiveTask(id: $1) }
  }

  /// One that fails is reported once the others are written and shown.
  private func changeArchivedTasks(
    _ ids: [LorvexTask.ID], _ change: (any LorvexCoreServicing, LorvexTask.ID) async throws -> Void
  ) async {
    var failure: (any Error)?
    for id in ids {
      do { try await change(core, id) } catch { failure = failure ?? error }
    }
    await perform {
      await reconcileAfterCommittedMutation(source: "macos.task.archive.today.reconcile") {
        today = try await core.loadToday()
      }
      await afterSelectedTaskMutation()
      if let failure { throw failure }
    }
  }

  /// Moves the currently-selected task (in the detail inspector) into `listID`.
  /// Routes through `afterSelectedTaskMutation()` so every pool the inspector
  /// might have loaded the task from (today, list detail, the Tasks workspace)
  /// picks up the new `listID`. Dragging tasks onto a list and the Move to List
  /// menu go through ``moveTasks(ids:toListID:undoManager:)`` instead, which
  /// also confirms the move and registers its undo.
  func moveSelectedTaskToList(_ listID: LorvexList.ID) async {
    guard let taskID = selectedTask?.id, selectedTask?.listID != listID else { return }
    await perform {
      _ = try await core.moveTask(id: taskID, toListID: listID)
      await afterSelectedTaskMutation()
    }
  }
}
