import LorvexCore
import LorvexDomain
import LorvexMarkdownUI
import SwiftUI

extension TaskDetailView {
  func notesSection(task: LorvexTask) -> some View {
    // Task notes are short and edited inline — a calm single editing field, not
    // a three-way Edit / Preview / Split mode switcher (that belonged to the
    // heavier standalone notes surface). Assistant context is rendered separately.
    let notes = taskNotesBinding(for: task)
    return TaskDetailNotesPanel(
      notes: notes, taskID: task.id, characterCount: notes.wrappedValue.count)
  }
}

struct TaskDetailAINotesPanel: View {
  let aiNotes: String
  @State private var copyReceipt: UUID?

  func copySource(to board: NSPasteboard) -> Bool {
    board.clearContents()
    return board.setString(aiNotes, forType: .string)
  }

  var body: some View {
    InspectorPanel(accessibilityIdentifier: "task.detail.aiNotes.panel") {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          Label(
            String(
              localized: "task_detail.ai_notes.context_label", defaultValue: "Assistant Context",
              table: "Localizable", bundle: LorvexL10n.bundle),
            systemImage: LorvexTaskDelegationMarker.systemImage
          )
          .labelStyle(.inspectorPanelTitle)
          .font(LorvexDesign.Typography.primaryEmphasis)
          .accessibilityAddTraits(.isHeader)
          Spacer(minLength: LorvexDesign.Spacing.s)
          Button {
            copyReceipt = copySource(to: .general) ? UUID() : nil
          } label: {
            Label {
              CopyButtonTitle(copied: copyReceipt != nil)
            } icon: {
              Image(systemName: copyReceipt == nil ? "doc.on.doc" : "checkmark")
            }
          }
          .buttonStyle(.borderless)
          .font(LorvexDesign.Typography.secondaryText)
          .fixedSize()
          .accessibilityIdentifier("task.detail.aiNotes.copy")
          .onChange(of: aiNotes) { copyReceipt = nil }
          .task(id: copyReceipt) {
            guard copyReceipt != nil else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copyReceipt = nil }
          }
        }
        MarkdownSourceView(
          aiNotes,
          taskItemAccessibility: .init(
            completedFormat: String(
              localized: "markdown.task.completed_a11y", defaultValue: "Completed: %@",
              table: "Localizable",
              bundle: LorvexL10n.bundle),
            todoFormat: String(
              localized: "markdown.task.todo_a11y", defaultValue: "To do: %@",
              table: "Localizable",
              bundle: LorvexL10n.bundle))
        )
        .accessibilityIdentifier("task.detail.aiNotes.content")
      }
    }
  }
}

private struct TaskDetailNotesPanel: View {
  @Binding var notes: String
  @State private var writing = false
  let taskID: LorvexTask.ID
  let characterCount: Int

  /// Within 10% of the body cap — the only zone where a character count
  /// carries information the user can act on.
  private var isApproachingLimit: Bool {
    characterCount >= ValidationLimits.maxBodyLength * 9 / 10
  }

  // Four lines at rest. Growing the same editor keeps its caret and scroll position.
  private let editorMinHeight: CGFloat = 68

  var body: some View {
    InspectorPanel(accessibilityIdentifier: "task.detail.notes.panel") {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          Label(
            String(
              localized: "task_detail.notes.title", defaultValue: "Notes", table: "Localizable",
              bundle: LorvexL10n.bundle),
            systemImage: "note.text"
          )
          .labelStyle(.inspectorPanelTitle)
          .font(LorvexDesign.Typography.primaryEmphasis)
          .accessibilityAddTraits(.isHeader)

          Spacer()

          // The count exists to guard the 50k-codepoint body cap, so it only
          // appears once the cap is actually near — an always-on "58 chars"
          // pill is noise that reads as an unexplained UI element.
          if isApproachingLimit {
            Text(
              String(
                localized: "task_detail.notes.character_limit",
                defaultValue: "\(characterCount) / \(ValidationLimits.maxBodyLength) characters",
                table: "Localizable", bundle: LorvexL10n.bundle)
            )
            .font(LorvexDesign.Typography.tertiaryText)
            .foregroundStyle(
              characterCount >= ValidationLimits.maxBodyLength
                ? AnyShapeStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.error))
                : AnyShapeStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.warning))
            )
            .monospacedDigit()
            .padding(.horizontal, LorvexDesign.Spacing.s)
            .padding(.vertical, LorvexDesign.Spacing.xs)
            .background(.quaternary.opacity(0.35), in: Capsule())
            .accessibilityIdentifier("task.detail.notes.count")
          }
        }

        // A single always-on text editor owns both empty and non-empty states;
        // the editor draws its own placeholder when empty, so focus stays stable
        // while the user types the first character.
        notesEditor
      }
    }
  }

  private var notesEditor: some View {
    LorvexPlainTextEditor(
      text: $notes,
      documentID: taskID,
      placeholder: String(
        localized: "task_detail.notes.empty_placeholder", defaultValue: "Add notes", table: "Localizable",
        bundle: LorvexL10n.bundle),
      minHeight: editorMinHeight,
      fontSize: 14,
      growsWithContent: true,
      linksWebAddresses: true,
      onFocusChange: { writing = $0 }
    )
    .padding(.horizontal, LorvexDesign.Spacing.s)
    .padding(.vertical, LorvexDesign.Spacing.xs)
    .workspaceWritingSurface(focused: writing, embedded: true)
    .padding(.horizontal, -LorvexDesign.Spacing.s)
    .accessibilityLabel(
      String(
        localized: "task_detail.notes.a11y", defaultValue: "Task notes", table: "Localizable", bundle: LorvexL10n.bundle
      )
    )
    .accessibilityIdentifier("task.detail.notes.editor")
  }
}
