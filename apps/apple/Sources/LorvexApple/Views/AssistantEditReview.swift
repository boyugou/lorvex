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
        // What a person left out of this edit stays out when it is read again.
        .id(edit.id)
      } else if problem == nil {
        ProgressView().controlSize(.small)
      }
    }
    .task(id: entryID) { await load() }
  }

  private func load() async {
    do {
      let loaded = try await store.core.previewAssistantEdit(id: entryID)
      guard !Task.isCancelled else { return }
      if edit == nil { problem = nil }
      edit = loaded
    } catch {
      if !Task.isCancelled {
        edit = nil
        problem = AssistantEditCopy.unavailable
      }
    }
  }

  private func restore(_ edit: AssistantEdit, fields: Set<String>) async {
    defer { isSaving = false }
    do {
      guard !store.isEditing(edit),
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
      problem = AssistantEditCopy.failed
    }
  }
}
