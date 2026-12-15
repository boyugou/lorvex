import LorvexCore
import SwiftUI

private struct WindowQuickAddKey: FocusedValueKey {
  typealias Value = () -> Void
}

extension FocusedValues {
  var focusWindowQuickAdd: (() -> Void)? {
    get { self[WindowQuickAddKey.self] }
    set { self[WindowQuickAddKey.self] = newValue }
  }
}

/// Inline quick-add beside a task lane: type a line, press Return, and
/// the task is created in place. The field is never disabled and keeps focus
/// across a submit, so consecutive entries flow while the host commits and
/// publishes the previous line; the host serializes those commits.
///
/// The line may carry details ("Call the caterer tomorrow 20 min #offsite").
/// While the user types, `preview` reads them out and the row shows the title
/// it will create and each detail as a tinted word, so what Return does is
/// visible before it happens. The caller owns parsing and creation and answers
/// whether the task was created; a line that was not comes back into the field
/// when nothing has been typed since, or stays available in Unsent drafts.
///
/// An active window handles ⌘N directly. If the dispatcher had to bring
/// up Tasks first, the main window can claim a pending focus request.
struct QuickAddRow: View {
  @Bindable var draft: InlineCaptureDraft
  let placeholder: String
  var edge: VerticalEdge = .top
  var focusToken: Int? = nil
  var claimFocus: ((Int, InlineCaptureDraft) -> Bool)? = nil
  let openTask: (LorvexTask) -> Void
  let preview: (String) -> LorvexCapturePreview
  let submit: @MainActor (String, Bool) async -> Bool

  @Environment(MainWindowLayout.self) private var mainLayout: MainWindowLayout?
  @FocusState private var isFocused: Bool
  @State private var selection: TextSelection?
  @State private var awaitingCaret = false

  private var canAdd: Bool { draft.title.trimmedNilIfEmpty != nil }

  private func focusAtEnd() {
    if isFocused {
      selection = TextSelection(insertionPoint: draft.title.endIndex)
    } else {
      // AppKit selects the whole draft while attaching the field editor.
      // Wait for command focus to land. A mouse click keeps its own caret.
      awaitingCaret = true
      isFocused = true
    }
  }

  var body: some View {
    let current = preview(draft.title)
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      // Details always grow toward the list, keeping the field under
      // the pointer as a date, list, or duration is recognized.
      if edge == .top { field }
      if !current.words.isEmpty || draft.keepsOriginalTitle {
        QuickAddCaptureOptions(
          preview: current, keepsOriginalTitle: $draft.keepsOriginalTitle,
          previewLimit: QuickAddRowMetrics.previewLimit)
          .padding(.leading, QuickAddRowMetrics.previewLeading)
          .transition(.opacity)
      }
      if !draft.unsent.isEmpty {
        Menu {
          ForEach(draft.unsent) { line in
            Button {
              draft.resume(line)
              focusAtEnd()
            } label: {
              Text(verbatim: line.text)
            }
          }
        } label: {
          Label(String(localized: "capture.unsent_drafts", defaultValue: "Unsent drafts",
            table: "Localizable", bundle: LorvexL10n.bundle), systemImage: "tray")
        }
        .fixedSize()
        .padding(.leading, QuickAddRowMetrics.previewLeading)
        .accessibilityIdentifier("workspace.quickAdd.unsent")
      }
      if edge == .bottom { field }
    }
    .reduceMotionAnimation(LorvexDesign.Motion.quick, value: current.words.isEmpty)
    // The panel's horizontal inset equals a task row's inner padding, so in a
    // lane of task rows the plus sits in their marker column and the typed
    // text starts on their title column.
    .padding(LorvexDesign.Spacing.s)
    .workspaceWritingSurface(focused: isFocused)
    .contentShape(Rectangle())
    .onTapGesture { isFocused = true }
    .focusedSceneValue(\.focusWindowQuickAdd, focusAtEnd)
    .onChange(of: focusToken, initial: true) { _, token in
      guard mainLayout != nil, let token, claimFocus?(token, draft) == true else { return }
      focusAtEnd()
    }
    .onChange(of: isFocused) { _, focused in
      if focused && awaitingCaret {
        selection = TextSelection(insertionPoint: draft.title.endIndex)
      }
      awaitingCaret = false
    }
    .onChange(of: draft.title) { _, title in
      if case .selection(let range)? = selection?.indices, range.upperBound > title.endIndex {
        selection = TextSelection(insertionPoint: title.endIndex)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("workspace.quickAdd")
  }

  private var field: some View {
    HStack(spacing: WorkspaceTaskColumns.markerSpacing) {
      Image(systemName: "plus.circle.fill")
        .imageScale(.large)
        .font(LorvexDesign.Typography.primaryText.weight(.semibold))
        .foregroundStyle(LorvexDesign.Palette.accent)
        .frame(width: WorkspaceTaskColumns.markerWidth)
        .accessibilityHidden(true)

      TextField(placeholder, text: $draft.title, selection: $selection,
        prompt: Text(verbatim: placeholder).foregroundColor(LorvexDesign.Palette.taskMetadata))
        .textFieldStyle(.plain)
        .font(LorvexDesign.Typography.primaryText)
        .focused($isFocused)
        .onSubmit(submitTitle)
        .lorvexSingleLine($draft.title)
        .accessibilityIdentifier("workspace.quickAdd.field")

      if canAdd {
        Button(action: submitTitle) {
          Label(String(localized: "capture.add", defaultValue: "Add", table: "Localizable",
            bundle: LorvexL10n.bundle), systemImage: "return")
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .fixedSize()
        .accessibilityIdentifier("workspace.quickAdd.submit")
      } else if let receipt = draft.receipt {
        confirmation(receipt)
      } else {
        Text(verbatim: "⌘N")
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
          .padding(.horizontal, LorvexDesign.Spacing.sm)
          .padding(.vertical, LorvexDesign.Spacing.xxs)
          .background(LorvexDesign.Palette.insetFill, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
          .accessibilityHidden(true)
      }
    }
    .frame(minHeight: 28)
  }

  private func confirmation(_ receipt: InlineCaptureDraft.Receipt) -> some View {
    let open = String(localized: "calendar.task.open", defaultValue: "Open Task",
      table: "Localizable", bundle: LorvexL10n.bundle)
    let message = receipt.listName.map { AppStore.captureToastMessage(count: 1, listName: $0) }
      ?? receipt.task.title
    return Button {
      draft.dismissReceipt()
      openTask(receipt.task)
    } label: {
      HStack(spacing: LorvexDesign.Spacing.xs) {
        Image(systemName: "checkmark.circle.fill")
          .foregroundStyle(LorvexDesign.Palette.done)
        ViewThatFits(in: .horizontal) {
          if let list = receipt.listName {
            HStack(spacing: LorvexDesign.Spacing.xs) {
              Text(verbatim: receipt.task.title)
                .fontWeight(.semibold)
              Text(verbatim: "·")
              Text(verbatim: list)
            }
            .fixedSize()
          }
          Text(verbatim: receipt.listName ?? receipt.task.title)
            .lineLimit(1)
            .truncationMode(.middle)
        }
        .lineLimit(1)
        Image(systemName: "chevron.forward")
          .imageScale(.small)
      }
      .font(LorvexDesign.Typography.secondaryText)
    }
    .buttonStyle(WorkspaceToolbarButtonStyle())
    .help(Text(verbatim: "\(open) · \(receipt.task.title)\n\(message)"))
    .accessibilityLabel(Text(verbatim: "\(open) · \(receipt.task.title) · \(message)"))
    .accessibilityIdentifier("workspace.quickAdd.receipt")
    .id(receipt.task.id)
    .onAppear { AccessibilityNotification.Announcement(message).post() }
  }

  /// Clears the field and keeps it focused before handing the line to the
  /// host. Focus is asserted now, not after the host's `await` returns: that
  /// return can trail a sync cycle, and reclaiming focus then would pull the
  /// cursor out of wherever the user went next. A line the host did not create
  /// is put back as text only, with no focus change.
  private func submitTitle() {
    guard draft.submit(using: submit) != nil else { return }
    isFocused = true
  }
}

enum QuickAddRowMetrics {
  static let previewLimit: CGFloat = 88
  /// Lines the preview up with the field's text, past the leading plus symbol.
  static let previewLeading = WorkspaceTaskColumns.markerWidth + WorkspaceTaskColumns.markerSpacing
}
