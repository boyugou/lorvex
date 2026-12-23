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

  @State private var edit: AssistantEdit?
  @State private var loads = 0
  @State private var result: UndoAIChangeResult?
  @State private var problem: String?

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      if let problem {
        Label(problem, systemImage: "exclamationmark.circle").foregroundStyle(.secondary)
      }
      if let edit {
        AssistantEditComparison(edit: edit, result: result, timeZone: store.logicalTimeZone) { selection in
          guard !isSaving else { return }
          isSaving = true
          Task { await restore(edit, fields: selection) }
        }
        // What was left out of the edit is chosen anew once it reads differently.
        .id(loads)
      } else if problem == nil {
        ProgressView().controlSize(.small)
      }
    }
    .task(id: entryID) { await load() }
  }

  private func load() async {
    do {
      let loaded = try await store.core.previewAssistantEdit(id: entryID)
      if !Task.isCancelled {
        edit = loaded
        loads += 1
      }
    } catch {
      if !Task.isCancelled {
        edit = nil
        problem = AssistantEditCopy.unavailable
      }
    }
  }

  private func restore(_ edit: AssistantEdit, fields: Set<String>) async {
    defer { isSaving = false }
    let isBeingEdited =
      edit.current.task.map { $0.id == store.selectedTaskID } == true && store.selectedTaskHasUnsavedEditorState
    do {
      guard !isBeingEdited,
        let outcome = try await store.core.undoAssistantEdit(edit, fields: fields), !outcome.reverted.isEmpty
      else {
        problem = AssistantEditCopy.stale(edit.current)
        await load()
        return
      }
      problem = nil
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
