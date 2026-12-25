import LorvexCore
import SwiftUI

/// One list's working set — its open and started tasks — as the detached list
/// window shows it: the list's identity header, an inline quick-add that files
/// into the list, and the rows, loaded a page at a time behind a Load More
/// control. The header names the list and carries its description; it never
/// counts the rows below it. With two or more rows selected, a Selection
/// Actions menu joins the header's trailing edge. The window's title is the
/// list's name, so the Window menu tells list windows apart, but the titlebar
/// shows no text and the window has no toolbar: the name appears once, in the
/// header, and the titlebar stays a thin strip.
struct ListDetailPane: View {
  @Bindable var store: AppStore

  @State private var editor: TaskEditorSheet.Selection?

  /// This window has no inspector. Keep its selection and editing session
  /// independent from any task already open in the main window.
  private func openEditor(_ task: LorvexTask) {
    editor = .init(id: task.id, from: store, undoManager: nil)
  }

  private var selectedListTint: Color {
    Color(lorvexHex: store.selectedListDetail?.list.color) ?? .accentColor
  }

  var body: some View {
    Group {
      if let detail = store.selectedListDetail {
        VStack(spacing: 0) {
          detailHeader(detail)

          Divider()

          WorkspaceReviewLane {
            QuickAddRow(
              draft: store.inlineDraft(for: .list(detail.list.id)),
              placeholder: AppStore.quickAddPlaceholder(listName: detail.list.displayName),
              openTask: openEditor, store: store
            ) { line in
              await store.createInlineTask(
                line.text, destination: .list(detail.list.id), keepOriginalTitle: line.keepOriginal,
                corrections: line.corrections)
            }
            .padding(.horizontal, LorvexDesign.Spacing.m)
            .padding(.vertical, LorvexDesign.Spacing.s)
          }

          WorkspaceReviewList(taskNavigation: store.arrowKeyTaskNavigation(on: .selectedList)) {
            ForEach(store.selectedListTasks) { task in
              ListDetailTaskResultRow(task: task, store: store, openEditor: openEditor)
                .padding(.horizontal, LorvexDesign.Spacing.m)
            }

            if store.selectedListHasMoreTasks {
              WorkspaceTaskLoadMoreButton(isLoading: store.isLoadingMoreSelectedListTasks) {
                Task { await store.loadMoreSelectedListTasks() }
              }
            }
          }
          .cancelSelectedTaskOnDelete(store, on: .selectedList)
          .copySelectedTasksAsText(store, on: .selectedList)
          .selectAllTasksOnCommand(store, on: .selectedList)
          .overlay {
            if let state = listDetailEmptyState(for: detail) {
              LorvexEmptyStatePanel(model: state)
            }
          }
        }
      } else {
        DetachedWindowPlaceholder(
          systemImage: "tray",
          title: String(
            localized: "detached_window.placeholder.no_list_title",
            defaultValue: "No List Selected",
            table: "Localizable",
            bundle: LorvexL10n.bundle
          )
        )
      }
    }
    .navigationTitle(store.selectedListDetail?.list.displayName ?? LorvexWindowID.detachedListTitle)
    .toolbar(removing: .title)
    .sheet(
      item: $editor,
      onDismiss: {
        Task { await store.loadSelectedListDetailForUI() }
      }
    ) { item in
      TaskEditorSheet(selection: item, identifier: "listDetail.taskDetail")
    }
    .userActivity(
      LorvexActivityType.openList,
      isActive: store.selectedListDetail != nil
    ) { activity in
      guard let listID = store.selectedListDetail?.list.id else { return }
      configureOpenListActivity(activity, listID: listID, title: store.selectedListDetail?.list.displayName)
    }
  }

  /// The list's icon in its color, its name, and its description when it has
  /// one — the same identity the main window's list scope shows — plus the
  /// batch menu while two or more rows are selected.
  private func detailHeader(_ detail: ListDetailSnapshot) -> some View {
    WorkspacePlanHeaderChrome {
      HStack(alignment: .center, spacing: LorvexDesign.Spacing.m) {
        WorkspaceHeaderIdentity(
          title: detail.list.displayName,
          subtitle: detail.list.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
          icon: detail.list.icon ?? "folder",
          accessibilityIdentifier: "listDetail.header.identity",
          sharesSpaceWithSelection: store.selectedListTaskSelectionCount > 1
        )
        .tint(selectedListTint)

        Spacer(minLength: 0)

        if store.selectedListTaskSelectionCount > 1 {
          TaskSelectionControls(store: store, surface: .selectedList).layoutPriority(1)
        }
      }
    }
  }

  /// The calm panel over a list with no open or started task: finished when
  /// the list has completed work, empty when it never had any.
  private func listDetailEmptyState(for detail: ListDetailSnapshot) -> LorvexEmptyStateModel? {
    guard detail.tasks.isEmpty else { return nil }
    let isAllDone = detail.list.completedCount > 0
    return LorvexEmptyStateModel(
      title: isAllDone
        ? String(
          localized: "list_detail.empty.all_done_title", defaultValue: "All Done", table: "Localizable",
          bundle: LorvexL10n.bundle)
        : String(
          localized: "list_detail.empty.no_tasks_title", defaultValue: "No Tasks", table: "Localizable",
          bundle: LorvexL10n.bundle),
      message: isAllDone
        ? String(
          localized: "list_detail.empty.all_done_description",
          defaultValue: "Every task in this list is done.",
          table: "Localizable",
          bundle: LorvexL10n.bundle
        )
        : String(
          localized: "list_detail.empty.no_tasks_description",
          defaultValue: "Tasks assigned to this list will appear here.",
          table: "Localizable",
          bundle: LorvexL10n.bundle
        ),
      systemImage: isAllDone
        ? "checkmark.circle"
        : LorvexListIconView.symbolName(for: detail.list.icon) ?? "checklist",
      tint: selectedListTint,
      action: nil
    )
  }
}

private struct ListDetailTaskResultRow: View {
  let task: LorvexTask
  @Bindable var store: AppStore
  let openEditor: (LorvexTask) -> Void

  private var isBatchSelected: Bool {
    store.selectedListTaskIDs.contains(task.id)
  }

  var body: some View {
    WorkspaceSelectableTaskRow(
      task: task,
      store: store,
      selectionSurface: .selectedList,
      isBatchSelected: isBatchSelected,
      batchAccessibilityIdentifier: "listDetail.row.batchSelect.\(task.id)",
      toggleBatchSelection: { store.toggleSelectedListTaskBatchSelection(task.id) },
      openTask: {
        store.selectOnlySelectedListTask(task.id)
        openEditor(task)
      },
      isBlocked: store.isBlocked(task)
    )
  }
}
