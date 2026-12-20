import LorvexCore
import SwiftUI

extension TaskDetailView {
  func checklistSection(task: LorvexTask) -> some View {
    let completedCount = task.checklistItems.filter { $0.completedAt != nil }.count
    let totalCount = task.checklistItems.count
    let completionFraction = totalCount == 0 ? 0 : Double(completedCount) / Double(totalCount)

    return InspectorPanel(accessibilityIdentifier: "task.detail.checklist.panel") {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        // Keep the heading and entry in place when the first step is added.
        HStack(spacing: LorvexDesign.Spacing.s) {
          Label(
            String(
              localized: "task_detail.checklist.title", defaultValue: "Checklist", table: "Localizable",
              bundle: LorvexL10n.bundle),
            systemImage: "checklist"
          )
          .labelStyle(.inspectorPanelTitle)
          .font(LorvexDesign.Typography.primaryEmphasis)
          .accessibilityAddTraits(.isHeader)
          .fixedSize(horizontal: false, vertical: true)

          Spacer(minLength: 0)
          // Reserve room even in a language whose heading wraps beside the count.
          HStack(spacing: LorvexDesign.Spacing.s) {
            LorvexProgressBar(value: completionFraction)
              .frame(minWidth: 32, maxWidth: 68)
              .accessibilityHidden(true)
              .accessibilityIdentifier("task.detail.checklist.progress")

            Text("\(completedCount)/\(totalCount)")
              .font(LorvexDesign.Typography.secondaryText)
              .foregroundStyle(.secondary)
              .monospacedDigit()
              .accessibilityIdentifier("task.detail.checklist.count")
              .fixedSize()
          }
          .opacity(totalCount == 0 ? 0 : 1)
          .accessibilityHidden(totalCount == 0)
        }

        HStack(spacing: LorvexDesign.Spacing.s) {
          Image(systemName: "plus")
            .font(LorvexDesign.Typography.secondaryText.weight(.semibold))
            .foregroundStyle(LorvexDesign.Palette.accent)
            .frame(width: 14)
            .accessibilityHidden(true)
          let placeholder = String(
            localized: "task_detail.checklist.new_placeholder",
            defaultValue: "New checklist item", table: "Localizable", bundle: LorvexL10n.bundle)
          TextField(
            placeholder, text: newChecklistBinding(for: task),
            prompt: Text(verbatim: placeholder).foregroundColor(.secondary)
          )
          .font(LorvexDesign.Typography.primaryText)
          .textFieldStyle(.plain)
          .frame(minWidth: 0, maxWidth: .infinity)
          .layoutPriority(1)
          .focused($newStepFocused)
          .accessibilityLabel(
            String(
              localized: "task_detail.checklist.new_a11y", defaultValue: "New checklist item", table: "Localizable",
              bundle: LorvexL10n.bundle)
          )
          .onSubmit {
            Task { await store.addChecklistItem(to: task.id) }
          }
          if !newChecklistBinding(for: task).wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Button {
              Task { await store.addChecklistItem(to: task.id) }
            } label: {
              Label(
                String(
                  localized: "task_detail.checklist.add", defaultValue: "Add",
                  table: "Localizable", bundle: LorvexL10n.bundle), systemImage: "return")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .fixedSize()
            .help(
              String(
                localized: "task_detail.checklist.add_help", defaultValue: "Add checklist item",
                table: "Localizable", bundle: LorvexL10n.bundle))
          }
        }
        .frame(minHeight: 24)
        .padding(.horizontal, LorvexDesign.Spacing.s)
        .padding(.vertical, LorvexDesign.Spacing.sm)
        .workspaceWritingSurface(focused: newStepFocused)
        .contentShape(Rectangle())
        .onTapGesture { newStepFocused = true }
        .accessibilityIdentifier(totalCount == 0 ? "task.detail.checklist.emptyInput" : "task.detail.checklist.newRow")
        .help(
          totalCount == 0
            ? String(
              localized: "task_detail.checklist.empty",
              defaultValue: "Add the first checklist item to break this task into concrete steps.",
              table: "Localizable", bundle: LorvexL10n.bundle)
            : String(
              localized: "task_detail.checklist.add_help", defaultValue: "Add checklist item",
              table: "Localizable", bundle: LorvexL10n.bundle))

        ForEach(task.checklistItems) { item in
          ChecklistItemRow(
            store: store,
            item: item,
            isFirst: item.id == task.checklistItems.first?.id,
            isLast: item.id == task.checklistItems.last?.id
          )
        }
      }
    }
  }
}

/// One editable checklist item: a checkbox, full-width inline text field, and a
/// hover-revealed drag handle. The row owns the visual container so the text
/// editor stays inline instead of looking like a form nested inside a card.
///
/// Reordering is drag-and-drop (grab the trailing handle) with Move Up / Move
/// Down in the right-click menu as the keyboard- and accessibility-reachable
/// fallback. Edits save automatically on Return or when the field loses focus —
/// there is no explicit save control. Delete lives in the right-click menu, not
/// a persistent trailing button, to keep the row uncluttered.
///
/// A completed item reads from the filled green check and dimmed text. It is
/// not struck through: `.strikethrough` does not reach an editable field's
/// content, and rendering the text as a `Text` until it is clicked would cost
/// inline click-to-edit and Tab traversal between items.
///
/// The text colours are explicit `Color` values, not the hierarchical
/// `.primary` / `.secondary` shape styles: inside a macOS `TextField` those two
/// resolve to the same mid-grey, which both flattened the completed state and
/// left open items below full text contrast.
private struct ChecklistItemRow: View {
  @Bindable var store: AppStore
  let item: TaskChecklistItem
  let isFirst: Bool
  let isLast: Bool
  /// Commit the edit when the field loses focus, not only on Return — clicking
  /// elsewhere should save rather than strand the draft.
  @FocusState private var isFieldFocused: Bool
  @State private var isHovering = false
  @State private var isDropTargeted = false

  private var rowFill: Color {
    if isFieldFocused { return LorvexDesign.Palette.card }
    return isHovering ? LorvexDesign.Palette.hoverFill : .clear
  }

  var body: some View {
    let draft = store.taskDetailChecklistDrafts[item.id] ?? item.text
    HStack(spacing: LorvexDesign.Spacing.s) {
      Button {
        Task { await store.toggleChecklistItem(item) }
      } label: {
        Image(systemName: item.completedAt == nil ? "circle" : "checkmark.circle.fill")
          .contentTransition(.symbolEffect(.replace))
          .foregroundStyle(
            item.completedAt == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(LorvexDesign.Palette.done))
      }
      .buttonStyle(.plain)
      .help(
        item.completedAt == nil
          ? String(
            localized: "task_detail.checklist.mark_complete", defaultValue: "Mark Complete", table: "Localizable",
            bundle: LorvexL10n.bundle)
          : String(
            localized: "task_detail.checklist.mark_incomplete", defaultValue: "Mark Incomplete", table: "Localizable",
            bundle: LorvexL10n.bundle)
      )
      .accessibilityLabel(
        Text(
          verbatim: draft.trimmedNilIfEmpty
            ?? String(
              localized: "task_detail.checklist.item_a11y", defaultValue: "Checklist item",
              table: "Localizable",
              bundle: LorvexL10n.bundle))
      )
      .accessibilityValue(
        Text(
          item.completedAt == nil
            ? LocalizedStringResource(
              "task_detail.checklist.open_a11y", defaultValue: "Not completed", table: "Localizable",
              bundle: LorvexL10n.bundle)
            : LocalizedStringResource(
              "task_detail.checklist.completed_a11y", defaultValue: "Completed", table: "Localizable",
              bundle: LorvexL10n.bundle))
      )
      .accessibilityAddTraits(item.completedAt == nil ? [] : .isSelected)

      // Wrapping to as many lines as the item needs, not scrolling: a plain
      // single-line field clips its overflow at the frame edge with no
      // ellipsis, and a capped one clips after its last line, so in the
      // inspector's narrow column an ordinary item such as "Confirm session
      // topics with the facilitators" would be readable only by clicking into
      // it and scrolling. The same `axis: .vertical` shape carries the task
      // title in this inspector.
      TextField(
        String(
          localized: "task_detail.checklist.item_placeholder", defaultValue: "Checklist item", table: "Localizable",
          bundle: LorvexL10n.bundle),
        text: store.checklistDraftBinding(for: item),
        axis: .vertical
      )
      .font(LorvexDesign.Typography.primaryText)
      .textFieldStyle(.plain)
      .foregroundStyle(item.completedAt == nil ? Color.primary : Color.secondary)
      .lineLimit(1...)
      .fixedSize(horizontal: false, vertical: true)
      .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
      .layoutPriority(1)
      .accessibilityLabel(
        String(
          localized: "task_detail.checklist.item_a11y", defaultValue: "Checklist item", table: "Localizable",
          bundle: LorvexL10n.bundle)
      )
      .focused($isFieldFocused)
      .onSubmit {
        Task { await store.updateChecklistItem(item) }
      }
      .onChange(of: isFieldFocused) { _, focused in
        guard !focused else { return }
        Task { await store.updateChecklistItem(item) }
      }

      dragHandle(draft: draft)
    }
    .padding(.horizontal, LorvexDesign.Spacing.s)
    .padding(.vertical, LorvexDesign.Spacing.xs)
    .frame(maxWidth: .infinity)
    .background(rowFill, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
    .overlay {
      if isDropTargeted {
        RoundedRectangle(cornerRadius: LorvexDesign.Radius.s)
          .stroke(.tint, lineWidth: 1.5)
      }
    }
    .onHover { isHovering = $0 }
    .dropDestination(for: LorvexChecklistItemRef.self) { refs, _ in
      guard let draggedID = refs.first?.id else { return false }
      Task { await store.reorderChecklistItem(draggedID, toPositionOf: item.id) }
      return true
    } isTargeted: {
      isDropTargeted = $0
    }
    .contextMenu {
      Button {
        Task { await store.moveChecklistItem(item, direction: -1) }
      } label: {
        Label(
          String(
            localized: "task_detail.checklist.move_up", defaultValue: "Move Up", table: "Localizable",
            bundle: LorvexL10n.bundle),
          systemImage: "chevron.up"
        )
      }
      .disabled(isFirst)

      Button {
        Task { await store.moveChecklistItem(item, direction: 1) }
      } label: {
        Label(
          String(
            localized: "task_detail.checklist.move_down", defaultValue: "Move Down", table: "Localizable",
            bundle: LorvexL10n.bundle),
          systemImage: "chevron.down"
        )
      }
      .disabled(isLast)

      Divider()

      Button(role: .destructive) {
        Task { await store.removeChecklistItem(item) }
      } label: {
        Label(
          String(
            localized: "task_detail.checklist.remove_item", defaultValue: "Remove Checklist Item", table: "Localizable",
            bundle: LorvexL10n.bundle),
          systemImage: "trash"
        )
      }
    }
  }

  /// Trailing reorder grip — visible on hover, the drag source for reordering.
  /// The drag payload is a typed `LorvexChecklistItemRef`, so only genuine
  /// checklist drags satisfy a row's `dropDestination`.
  private func dragHandle(draft: String) -> some View {
    Image(systemName: "line.3.horizontal")
      .font(LorvexDesign.Typography.secondaryText)
      .foregroundStyle(.tertiary)
      .frame(width: 18, height: 18)
      .contentShape(Rectangle())
      .opacity(isHovering ? 0.7 : 0)
      .help(
        String(
          localized: "task_detail.checklist.reorder", defaultValue: "Drag to reorder", table: "Localizable",
          bundle: LorvexL10n.bundle)
      )
      .accessibilityHidden(true)
      .draggable(LorvexChecklistItemRef(id: item.id)) {
        Label(
          draft.isEmpty
            ? String(
              localized: "task_detail.checklist.item_placeholder", defaultValue: "Checklist item", table: "Localizable",
              bundle: LorvexL10n.bundle)
            : draft,
          systemImage: "checklist"
        )
        .font(LorvexDesign.Typography.primaryText)
        .padding(.horizontal, LorvexDesign.Spacing.s)
        .padding(.vertical, LorvexDesign.Spacing.xs)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
      }
  }
}
