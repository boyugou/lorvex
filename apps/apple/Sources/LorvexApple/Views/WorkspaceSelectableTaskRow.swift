import AppKit
import LorvexCore
import SwiftUI

enum WorkspaceSelectableTaskRowMetrics {
  static let batchControlTrailingPadding: CGFloat = 6
  static let batchControlTopPadding: CGFloat = LorvexDesign.Spacing.s + 1
  static let trailingControlSpacing: CGFloat = 4
  static let controlSize: CGFloat = 17

  /// What a batch's selection circle takes at the row's trailing edge.
  static let batchControlWidth = controlSize + batchControlTrailingPadding

  static func reservedWidth(today: Bool) -> CGFloat {
    batchControlWidth + (today ? 2 * (controlSize + trailingControlSpacing) : 0)
  }
}

enum WorkspaceTaskRowStyle {
  case row, featured

  var cornerRadius: CGFloat {
    self == .featured ? LorvexDesign.Radius.card : LorvexDesign.Radius.s
  }

  var padding: CGFloat { self == .featured ? LorvexDesign.Spacing.s : 0 }
  var fill: Color { self == .featured ? LorvexDesign.Palette.card : .clear }
}

struct WorkspaceSelectableTaskRow<Supplement: View>: View {
  let task: LorvexTask
  let store: AppStore
  let selectionSurface: AppStoreBatchCancelSurface
  let isBatchSelected: Bool
  let batchAccessibilityIdentifier: String
  let toggleBatchSelection: () -> Void
  let openTask: () -> Void
  /// See ``LorvexTaskRow/isBlocked``.
  var isBlocked = false
  /// Show the task's owning list — set on cross-list surfaces (Tasks, Today),
  /// left off in a single list's detail pane.
  var showsOwningList = false
  /// Reveal the Start or Pause and defer controls on hover: set on the Today
  /// list, where starting a task and pushing it to another day are the
  /// dominant inline actions.
  var showsTodayActions = false
  var showsRowStart = true
  /// See ``LorvexTaskRow/timeLabel``.
  var timeLabel: String? = nil
  /// See ``LorvexTaskRow/timeIsRunning``.
  var timeIsRunning = false
  /// See ``LorvexTaskRow/pushedLabel``.
  var pushedLabel: String? = nil
  /// See ``TaskRowItem/searchQuery``.
  var searchQuery = ""

  var style: WorkspaceTaskRowStyle
  let supplement: Supplement

  init(
    task: LorvexTask, store: AppStore, selectionSurface: AppStoreBatchCancelSurface,
    isBatchSelected: Bool, batchAccessibilityIdentifier: String,
    toggleBatchSelection: @escaping () -> Void, openTask: @escaping () -> Void,
    isBlocked: Bool = false, showsOwningList: Bool = false, showsTodayActions: Bool = false,
    showsRowStart: Bool = true, timeLabel: String? = nil, timeIsRunning: Bool = false,
    pushedLabel: String? = nil, searchQuery: String = "",
    style: WorkspaceTaskRowStyle = .row,
    @ViewBuilder supplement: () -> Supplement = { EmptyView() }
  ) {
    self.task = task
    self.store = store
    self.selectionSurface = selectionSurface
    self.isBatchSelected = isBatchSelected
    self.batchAccessibilityIdentifier = batchAccessibilityIdentifier
    self.toggleBatchSelection = toggleBatchSelection
    self.openTask = openTask
    self.isBlocked = isBlocked
    self.showsOwningList = showsOwningList
    self.showsTodayActions = showsTodayActions
    self.showsRowStart = showsRowStart
    self.timeLabel = timeLabel
    self.timeIsRunning = timeIsRunning
    self.pushedLabel = pushedLabel
    self.searchQuery = searchQuery
    self.style = style
    self.supplement = supplement()
  }

  @Environment(\.taskListHover) private var listHover
  @State private var hover = TaskRowHover()
  @FocusState private var batchButtonIsFocused: Bool
  private var isSelected: Bool { store.selectedTaskID == task.id }

  /// More than one task is selected. A plain click selects the task it opens,
  /// so a single selected task is just the open one; only a real batch shows
  /// the trailing selection controls.
  private var batchIsActive: Bool {
    store.taskSelectionCount(on: selectionSurface) > 1
  }

  /// Select adds the row to the selection, as ⌘-click does; Deselect takes it
  /// out of a batch. The open task outside a batch gets neither.
  private var batchMenuItem: WorkspaceTaskBatchMenuItem? {
    if !isBatchSelected {
      return WorkspaceTaskBatchMenuItem(
        title: String(
          localized: "tasks.row.select", defaultValue: "Select", table: "Localizable", bundle: LorvexL10n.bundle),
        toggle: toggleBatchSelection)
    }
    guard batchIsActive else { return nil }
    return WorkspaceTaskBatchMenuItem(
      title: String(
        localized: "tasks.row.deselect", defaultValue: "Deselect", table: "Localizable", bundle: LorvexL10n.bundle),
      toggle: toggleBatchSelection)
  }

  private func batchButton(isHovering: Bool) -> some View {
    WorkspaceBatchSelectionButton(
      isSelected: isBatchSelected && batchIsActive,
      isVisible: isHovering,
      accessibilityIdentifier: batchAccessibilityIdentifier,
      focus: $batchButtonIsFocused,
      action: {
        let hadFocus = batchButtonIsFocused
        toggleBatchSelection()
        // The first and last choice of a batch move the button, which would
        // drop the keyboard's place.
        if hadFocus { Task { batchButtonIsFocused = true } }
      }
    )
  }

  private func updateHover(_ inside: Bool) {
    if let listHover {
      listHover.update(hover, inside: inside)
    } else {
      hover.visible = inside
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      TaskRowItem(
        store: store, task: task, isBlocked: isBlocked,
        listPlacement: showsOwningList ? .column : .archivedOnly, timeLabel: timeLabel, timeIsRunning: timeIsRunning,
        pushedLabel: pushedLabel, searchQuery: searchQuery,
        dragPayload: { store.taskDragPayload(for: task, on: selectionSurface) },
        dragCount: isBatchSelected && batchIsActive
          ? store.taskSelectionCount(on: selectionSurface) : 1,
        // Every row keeps the same room clear of text, so hover and keyboard
        // focus never cover or move a title.
        actionsWidth: WorkspaceSelectableTaskRowMetrics.reservedWidth(today: showsTodayActions),
        contextInset: batchIsActive ? WorkspaceSelectableTaskRowMetrics.batchControlWidth : 0,
        showsSelectionBackground: false
      )
      // The inspector follows one task, but every checked row belongs to the selection.
      .accessibilityAddTraits(isBatchSelected && batchIsActive ? .isSelected : [])
      .environment(\.lorvexFeaturedTask, style == .featured)
      .overlay(alignment: Alignment(horizontal: .taskRowActions, vertical: .top)) {
        TaskRowControls(showsActions: showsTodayActions, hover: hover) { isHovering in
          // Trailing affordances are secondary. Keep them out of the leading scan
          // path so selected rows do not grow a noisy gutter beside the completion
          // circle. Start and defer sit left of batch-select and reveal on hover;
          // batch-select shows only during a batch, since outside one its circle
          // would read as a second completion circle.
          HStack(spacing: WorkspaceSelectableTaskRowMetrics.trailingControlSpacing) {
            // Outside a batch only the keyboard and assistive technologies
            // reach this button. It leads, so the others stay beside the name.
            if !batchIsActive { batchButton(isHovering: false) }
            if showsTodayActions, task.status.isActionable {
              // A task held up by an unfinished one shows no Start: its
              // blocked badge already says why. Every caller that shows these
              // controls passes the store's answer for an open task in
              // `isBlocked`, so the row reads none of the store's task
              // collections to decide it and is not redrawn when another
              // task changes.
              if showsRowStart, !(task.status == .open && isBlocked) {
                WorkspaceRowStartButton(store: store, task: task, isVisible: isHovering)
              }
              WorkspaceRowDeferButton(store: store, task: task, isVisible: isHovering)
            }
          }
          .environment(\.isFocusEffectEnabled, true)
          .padding(.top, WorkspaceSelectableTaskRowMetrics.batchControlTopPadding)
        }
      }
      // A batch's circles stand in one column, whatever the list names' widths.
      .overlay(alignment: .topTrailing) {
        if batchIsActive {
          TaskRowControls(showsActions: true, hover: hover) { isHovering in
            batchButton(isHovering: isHovering)
              .environment(\.isFocusEffectEnabled, true)
              .padding(.top, WorkspaceSelectableTaskRowMetrics.batchControlTopPadding)
              .padding(.trailing, WorkspaceSelectableTaskRowMetrics.batchControlTrailingPadding)
          }
        }
      }
      supplement
        .environment(\.isFocusEffectEnabled, true)
    }
    .padding(.vertical, style.padding)
    .background {
      TaskRowBackdrop(
        style: style, isSelected: isSelected, isBatchSelected: isBatchSelected,
        hover: hover)
    }
    .contentShape(RoundedRectangle(cornerRadius: style.cornerRadius))
    // macOS multi-select conventions: ⌘-click toggles a row in/out of the
    // batch, ⇧-click extends the range from the last plain-clicked anchor, a
    // plain click opens the task or closes it when it is open. Modifiers are
    // read at click time via `NSEvent` because SwiftUI's `TapGesture` doesn't
    // surface them.
    .onTapGesture {
      let flags = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
      if flags.contains(.command) {
        toggleBatchSelection()
      } else if flags.contains(.shift) {
        store.extendTaskSelection(on: selectionSurface, to: task.id)
      } else if case .selectedList = selectionSurface {
        // The detached list presents a sheet. A selected row does not
        // mean its editor is still open after the sheet is dismissed.
        openTask()
      } else {
        store.toggleTaskInspector(task.id, open: openTask)
      }
    }
    // VoiceOver: the default activation opens the task detail inspector,
    // matching a plain mouse click. The "Complete" named action remains on
    // the row via `LorvexTaskRow`'s accessibilityAction.
    .accessibilityAction(.default, openTask)
    // Full Keyboard Access: Tab reaches the row and Return or Space opens it.
    .lorvexKeyboardActivation(focusRingCornerRadius: style.cornerRadius, openTask)
    .workspaceTaskRowFocusTarget(task.id)
    .onHover(perform: updateHover)
    .onDisappear { updateHover(false) }
    .contextMenu {
      WorkspaceTaskContextMenu(store: store, task: task, batchItem: batchMenuItem)
    }
    .reduceMotionAnimation(LorvexDesign.Motion.quick, value: isSelected)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Hidden batch buttons still participate in keyboard navigation and
/// assistive technologies. Only build them for those users, an active
/// batch or a row with its own actions. Keep these environment reads in
/// the overlay so switching windows doesn't rebuild each task label.
private struct TaskRowControls<Content: View>: View {
  let showsActions: Bool
  let hover: TaskRowHover
  @ViewBuilder let content: (Bool) -> Content

  @Environment(\.accessibilityEnabled) private var accessibilityEnabled
  @Environment(\.isFocused) private var isFocused
  @Environment(\.controlActiveState) private var controlActiveState

  var body: some View {
    // AppKit's keyboard navigation preference isn't observable. Check
    // again on return from System Settings and when focus reaches us.
    let _ = controlActiveState
    if showsActions || accessibilityEnabled || isFocused || NSApp?.isFullKeyboardAccessEnabled == true {
      content(showsActions && hover.visible)
    }
  }
}

/// Only these layers read hover state. Moving the pointer between rows
/// must not rebuild the task text, drag preview or context menu.
private struct TaskRowBackdrop: View {
  let style: WorkspaceTaskRowStyle
  let isSelected: Bool
  let isBatchSelected: Bool
  let hover: TaskRowHover

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: style.cornerRadius)
    if isSelected || hover.visible || style == .featured {
      shape.fill(
        isSelected
          ? LorvexDesign.Palette.selectionFill
          : hover.visible && style == .row ? LorvexDesign.Palette.insetFill : style.fill)
    }
    if isBatchSelected && !isSelected {
      shape.fill(LorvexDesign.Palette.selectionFill.opacity(0.6))
    }
    if style == .featured {
      shape.strokeBorder(LorvexDesign.Palette.separator.opacity(0.5), lineWidth: 0.5)
        .allowsHitTesting(false)
    }
  }
}
