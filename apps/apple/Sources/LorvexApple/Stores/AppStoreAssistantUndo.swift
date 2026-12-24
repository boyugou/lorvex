import LorvexCore

extension AppStore {
  /// What came of undoing one recorded change.
  struct AssistantUndoOutcome: Equatable {
    /// Earlier values are back, by this undo or since before it.
    var restored = false
    /// Something was left as it is now: it changed since, or an undo does not cover it.
    var kept = false
    /// The undo was refused, and nothing changed.
    var failed = false
  }

  /// Puts back several recorded changes, the last one first, each as far as it still can be. Later
  /// edits stay, and so does a task whose details have unsaved changes.
  func undoAssistantChanges(_ ids: [String]) async -> [String: AssistantUndoOutcome] {
    var outcomes: [String: AssistantUndoOutcome] = [:]
    var waiting = Array(ids.reversed())
    // One change can stand in the way of another, as two that turned around what waits on what do.
    // What was refused is tried again for as long as another one goes through.
    while !waiting.isEmpty {
      var refused: [String] = []
      for id in waiting {
        do {
          outcomes[id] = try await undoAssistantChange(id)
        } catch {
          outcomes[id] = AssistantUndoOutcome(failed: true)
          refused.append(id)
        }
      }
      if refused.count == waiting.count { break }
      waiting = refused
    }
    if outcomes.values.contains(where: \.restored) {
      await refreshLocalSurfaces()
      Task { await runCloudSyncCycle() }
    }
    return outcomes
  }

  /// Takes back an assistant's completion or cancellation of `items`: the tasks still finished are
  /// open again, with the plan and reminders finishing them took. Returns why one stayed finished.
  func reopenAssistantFinishedTasks(_ items: [AssistantActivity.Item]) async -> String? {
    let ids = items.map(\.id)
    let record = FinishedTaskRecord()
    record.tasks = (try? await core.tasksBeforeAssistantFinished(items.compactMap(\.finishID))) ?? []
    await reopenTasksForUndo(ids, record: record)
    do {
      // A repeat whose next occurrence moved on stays finished, and the batch passes over it. Asking
      // for it alone gives the reason.
      for id in try await finishedTaskIDs(ids) { _ = try await core.reopenTask(id: id) }
      return nil
    } catch {
      return await userFacingBannerMessage(for: error, source: "macos.assistant_activity.reopen")
    }
  }

  private func undoAssistantChange(_ id: String) async throws -> AssistantUndoOutcome {
    let edit = try await core.previewAssistantEdit(id: id)
    guard edit.canUndo else {
      return AssistantUndoOutcome(restored: !edit.undone.isEmpty, kept: !edit.kept.isEmpty)
    }
    guard !isEditing(edit), let result = try await core.undoAssistantEdit(edit) else {
      return AssistantUndoOutcome(kept: true)
    }
    let restored = edit.undone.union(result.reverted)
    return AssistantUndoOutcome(
      restored: !restored.isEmpty, kept: !restored.isSuperset(of: edit.fields))
  }

  /// True while the details of the edited task have changes that are not saved yet.
  func isEditing(_ edit: AssistantEdit) -> Bool {
    edit.current.task.map { $0.id == selectedTaskID } == true && selectedTaskHasUnsavedEditorState
  }
}
