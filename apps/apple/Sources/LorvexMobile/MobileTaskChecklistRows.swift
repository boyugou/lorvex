import LorvexCore
import SwiftUI

/// A started task opens at the remaining work. Finished steps stay in their
/// original order behind a disclosure so they can still be read or reopened.
struct MobileTaskChecklistRows: View {
  let task: LorvexTask
  let isMutating: Bool
  let toggle: ((TaskChecklistItem) async -> Void)?
  let edit: ((TaskChecklistItem) -> Void)?
  let remove: ((TaskChecklistItem) async -> Void)?
  @State private var showsCompleted = false

  var body: some View {
    let steps = task.checklistItems.sorted { $0.position < $1.position }
    if task.status == .inProgress {
      rows(steps.filter { $0.completedAt == nil })
      let completed = steps.filter { $0.completedAt != nil }
      if !completed.isEmpty {
        DisclosureGroup(isExpanded: $showsCompleted) {
          rows(completed)
        } label: {
          HStack {
            Text(
              String(
                localized: "task.row.completed.a11y", defaultValue: "Completed",
                table: "Localizable", bundle: MobileL10n.bundle))
            Spacer()
            Text(completed.count, format: .number).monospacedDigit()
          }
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
          .accessibilityIdentifier("task.detail.checklist.completed")
        }
      }
    } else {
      rows(steps)
    }
  }

  private func rows(_ steps: [TaskChecklistItem]) -> some View {
    ForEach(steps) { step in
      MobileChecklistItemRow(
        item: step, toggleChecklistItem: toggle, editChecklistItem: edit, removeChecklistItem: remove
      )
      .disabled(isMutating)
    }
  }
}

/// Keep the draft above the list so a sync or a change of section cannot switch
/// which step the keyboard is editing.
struct MobileChecklistEditor: View {
  let item: TaskChecklistItem
  @State var text: String
  let save: (String) async -> Bool
  @State private var editing = true
  @State private var saving = false
  @Environment(\.dismiss) private var dismiss

  private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var changed: Bool { trimmed != item.text.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    let title = String(
      localized: "task_detail.checklist.item_placeholder", defaultValue: "Checklist item",
      table: "Localizable", bundle: MobileL10n.bundle)
    NavigationStack {
      ScrollView {
        MobilePlainTextEditor(text: $text, placeholder: title, editing: $editing)
          .accessibilityIdentifier("task.detail.checklist.text")
          .padding(.horizontal, LorvexDesign.Spacing.l)
          .disabled(saving)
      }
      .mobileSheetTitle(title)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          MobileDraftCancelButton(requiresConfirmation: { changed }, discard: { dismiss() })
            .disabled(saving)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(MobileTaskFieldCopy.done) {
            guard !saving else { return }
            saving = true
            let value = trimmed
            Task {
              if await save(value) { dismiss() }
              saving = false
            }
          }
          .disabled(saving || !changed || trimmed.isEmpty)
          .accessibilityIdentifier("task.detail.checklist.done")
        }
      }
    }
    .interactiveDismissDisabled(changed || saving)
    .mobileSheetErrorAlert()
    .mobileCompactEditorSheetPresentation(cardHeight: 190, allowsExpansion: false)
  }
}
