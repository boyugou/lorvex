import LorvexCore
import SwiftUI

/// Direct actions apply to the whole selection. For a mix of open and
/// finished tasks, keep the status-specific actions in the menu.
struct TaskBatchChoices {
  let active: Bool
  let resolved: Bool
  let canPark: Bool
  let destinations: [LorvexList]
  let allActive: Bool
  let allResolved: Bool

  init(tasks: [LorvexTask], lists: [LorvexList]) {
    active = tasks.contains { $0.status.isActive }
    resolved = tasks.contains { $0.status.isResolved }
    canPark = tasks.contains { $0.status == .open }
    allActive = !tasks.isEmpty && tasks.allSatisfy { $0.status.isActive }
    allResolved = !tasks.isEmpty && tasks.allSatisfy { $0.status.isResolved }
    let origins = Set(tasks.map { $0.listID ?? LorvexListNaming.inboxID })
    destinations = lists.filter {
      !$0.isArchived && !origins.isEmpty && (origins.count > 1 || !origins.contains($0.id))
    }
  }
}

struct TaskSelectionControls: View {
  let store: AppStore
  let surface: AppStoreBatchCancelSurface
  /// The table's context menu describes the rows under the click.
  var contextTasks: [LorvexTask]? = nil
  @Environment(\.undoManager) private var undoManager

  private var identifier: String {
    switch surface {
    case .today: "today.selection.menu"
    case .taskWorkspace: "tasks.header.selectionActions"
    case .selectedList: "listDetail.batchTaskSelection"
    }
  }

  var body: some View {
    let tasks = contextTasks ?? surface.selectedTasks(store)
    let choices = TaskBatchChoices(tasks: tasks, lists: store.lists?.lists ?? [])
    if contextTasks != nil {
      menu(choices, inline: false)
    } else {
      ViewThatFits(in: .horizontal) {
        actions(choices, count: tasks.count, inline: true, compact: false)
        actions(choices, count: tasks.count, inline: true, compact: true)
        actions(choices, count: tasks.count, inline: false, compact: false)
        actions(choices, count: tasks.count, inline: false, compact: true)
      }
    }
  }

  private func actions(_ choices: TaskBatchChoices, count: Int, inline: Bool, compact: Bool) -> some View {
    let selected = String(
      localized: "tasks.selection.count", defaultValue: "\(count) selected",
      table: "Localizable", bundle: LorvexL10n.bundle)
    let help = String(
      localized: "tasks.header.selection_actions", defaultValue: "Selection Actions",
      table: "Localizable", bundle: LorvexL10n.bundle)
    return HStack(spacing: LorvexDesign.Spacing.xxs) {
      Menu {
        menu(choices, inline: inline)
      } label: {
        HStack(spacing: LorvexDesign.Spacing.xs) {
          if compact { Image(systemName: "checklist.checked").accessibilityHidden(true) }
          Text(verbatim: compact ? count.formatted() : selected).monospacedDigit()
          Image(systemName: "chevron.down").imageScale(.small).accessibilityHidden(true)
        }
        .font(LorvexDesign.Typography.secondaryText.weight(.semibold))
        .foregroundStyle(.tint)
      }
      .menuStyle(.button)
      .menuIndicator(.hidden)
      .buttonStyle(WorkspaceToolbarButtonStyle(selected: true))
      .help(lorvexPairLabel(selected, help))
      .accessibilityLabel(selected)
      .accessibilityIdentifier(identifier)
      if inline {
        Group {
          if choices.allActive {
            complete
            tomorrow
          } else if choices.allResolved {
            reopen
          }
          if !choices.destinations.isEmpty {
            move(choices)
              .menuStyle(.button)
              .menuIndicator(.hidden)
          }
        }.labelStyle(BatchLabelStyle(compact: compact))
      }
      Button {
        clear()
      } label: {
        Image(systemName: "xmark")
          .imageScale(.small)
          .foregroundStyle(.secondary)
      }
      .accessibilityLabel(clearTitle)
      .help(clearTitle)
      .accessibilityIdentifier(surface == .today ? "today.selection.clear" : "\(identifier).clear")
    }
    .buttonStyle(WorkspaceToolbarButtonStyle())
    .font(LorvexDesign.Typography.secondaryText.weight(.medium))
    .fixedSize()
  }

  @ViewBuilder
  private func menu(_ choices: TaskBatchChoices, inline: Bool) -> some View {
    Button {
      store.selectAllTasks(on: surface)
    } label: {
      Label(
        String(
          localized: "selection.select_all", defaultValue: "Select All", table: "Localizable", bundle: LorvexL10n.bundle
        ),
        systemImage: "checklist.checked")
    }
    Button(clearTitle, systemImage: "xmark", action: clear)
    Divider()
    if !inline || (choices.active && !choices.allActive) {
      complete.disabled(!choices.active)
      tomorrow.disabled(!choices.active)
    }
    if !inline || (choices.resolved && !choices.allResolved) {
      reopen.disabled(!choices.resolved)
    }
    Button {
      Task { await store.markBatchSomeday(on: surface, undoManager: undoManager) }
    } label: {
      Label(
        String(
          localized: "task.action.move_to_someday", defaultValue: "Move to Someday", table: "Localizable",
          bundle: LorvexL10n.bundle),
        systemImage: "moon")
    }
    .disabled(!choices.canPark)
    if !inline { move(choices).disabled(choices.destinations.isEmpty) }
    Divider()
    Button(role: .destructive) {
      Task { await store.cancelBatch(on: surface) }
    } label: {
      Label(
        String(
          localized: "batch_cancel.plain_confirm", defaultValue: "Cancel Tasks", table: "Localizable",
          bundle: LorvexL10n.bundle),
        systemImage: "xmark.circle")
    }
    .disabled(!choices.active)
  }

  private var clearTitle: String {
    String(
      localized: "selection.clear", defaultValue: "Clear Selection", table: "Localizable", bundle: LorvexL10n.bundle)
  }

  private func clear() { store.setTaskSelection([], on: surface) }

  private var complete: some View {
    let title = String(
      localized: "common.complete", defaultValue: "Complete", table: "Localizable", bundle: LorvexL10n.bundle)
    return Button(title, systemImage: "checkmark.circle") {
      Task { await store.completeBatch(on: surface, undoManager: undoManager) }
    }
    .help(title)
    .accessibilityLabel(title)
  }

  private var tomorrow: some View {
    let title = String(
      localized: "notification.action.defer_tomorrow", defaultValue: "Move to Tomorrow", table: "Localizable",
      bundle: LorvexL10n.bundle)
    return Button(title, systemImage: "calendar.badge.clock") {
      Task { await store.deferBatch(on: surface, undoManager: undoManager) }
    }
    .help(title)
    .accessibilityLabel(title)
  }

  private var reopen: some View {
    let title = String(
      localized: "common.reopen", defaultValue: "Reopen", table: "Localizable", bundle: LorvexL10n.bundle)
    return Button(title, systemImage: "arrow.counterclockwise") {
      Task { await store.reopenBatch(on: surface) }
    }
    .help(title)
    .accessibilityLabel(title)
  }

  private func move(_ choices: TaskBatchChoices) -> some View {
    Menu {
      ForEach(choices.destinations) { list in
        Button {
          Task { await store.moveBatch(on: surface, toListID: list.id, undoManager: undoManager) }
        } label: {
          LorvexListMenuLabel(list: list)
        }
      }
    } label: {
      Label(AppStore.moveToListTitle, systemImage: "folder")
    }
    .help(AppStore.moveToListTitle)
    .accessibilityLabel(AppStore.moveToListTitle)
  }
}

private struct BatchLabelStyle: LabelStyle {
  let compact: Bool

  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: LorvexDesign.Spacing.xs) {
      configuration.icon
      if !compact { configuration.title }
    }
  }
}
