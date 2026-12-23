import LorvexCore
import SwiftUI

/// One recorded edit opened for review: the values before and after, and the undo. Reads the edit
/// when it appears, so a list of edits loads no notes.
struct AssistantEditReview: View {
  let store: AppStore
  let entryID: String
  /// True while an undo is being saved. The surface around keeps itself open for that moment.
  @Binding var isSaving: Bool
  /// Called with the task as it is once something was put back.
  var restored: (LorvexTask) -> Void = { _ in }

  @State private var edit: AssistantTaskEdit?
  @State private var result: UndoAIChangeResult?
  @State private var problem: String?

  var body: some View {
    Group {
      if let problem {
        Label(problem, systemImage: "exclamationmark.circle").foregroundStyle(.secondary)
      } else if let edit {
        AssistantEditComparison(edit: edit, result: result) { selection in
          guard !isSaving else { return }
          isSaving = true
          Task { await restore(edit, fields: selection) }
        }
      } else {
        ProgressView().controlSize(.small)
      }
    }
    .task(id: entryID) {
      do {
        let loaded = try await store.core.previewAssistantEdit(id: entryID)
        if !Task.isCancelled { edit = loaded }
      } catch {
        if !Task.isCancelled { problem = AssistantEditCopy.unavailable }
      }
    }
  }

  private func restore(_ edit: AssistantTaskEdit, fields: Set<String>) async {
    defer { isSaving = false }
    do {
      guard !(store.selectedTaskID == edit.current.id && store.selectedTaskHasUnsavedEditorState),
        let outcome = try await store.core.undoAssistantEdit(edit, fields: fields), !outcome.reverted.isEmpty
      else { problem = AssistantEditCopy.stale; return }
      result = outcome
      if let task = outcome.task { restored(task) }
      await store.refreshLocalSurfaces()
      Task { await store.runCloudSyncCycle() }
    } catch {
      problem = String(
        localized: "notification.action.failed", defaultValue: "Couldn’t perform that action.",
        table: "Localizable", bundle: LorvexL10n.bundle)
    }
  }
}
