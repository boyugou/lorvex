import LorvexCore

extension AppStore {
  /// What came of undoing one recorded change: whether something was put back, and whether something
  /// was left as it is now because it changed since.
  struct AssistantUndoOutcome: Equatable {
    var restored = false
    var kept = false
  }

  /// Puts back several recorded changes, the last one first, each as far as it still can be. Later
  /// edits stay, and so does a task whose details have unsaved changes.
  func undoAssistantChanges(_ ids: [String]) async -> [String: AssistantUndoOutcome] {
    var outcomes: [String: AssistantUndoOutcome] = [:]
    for id in ids.reversed() {
      guard let edit = try? await core.previewAssistantEdit(id: id), !isEditing(edit),
        let result = try? await core.undoAssistantEdit(edit)
      else {
        outcomes[id] = AssistantUndoOutcome(kept: true)
        continue
      }
      outcomes[id] = AssistantUndoOutcome(
        restored: !result.reverted.isEmpty, kept: !edit.protected.isEmpty || !result.kept.isEmpty)
    }
    if outcomes.values.contains(where: \.restored) {
      await refreshLocalSurfaces()
      Task { await runCloudSyncCycle() }
    }
    return outcomes
  }

  /// True while the details of the edited task have changes that are not saved yet.
  func isEditing(_ edit: AssistantEdit) -> Bool {
    edit.current.task.map { $0.id == selectedTaskID } == true && selectedTaskHasUnsavedEditorState
  }
}
