import LorvexCore
import SwiftUI

/// What a list's own screen adds to the scoped Tasks workspace: the list's
/// description under its title, and a List Actions menu with Edit List,
/// Archive List, and Delete List. A list has this one screen however it opens —
/// from the Tasks home, a deep link, Handoff, or right after it is created.
///
/// Archive List and Delete List appear for every list but the Inbox, which the
/// core never deletes or archives. Archiving keeps the list's tasks and closes
/// the screen. The core refuses to delete a list that still holds tasks, so for
/// one Delete List stays disabled and says why, and an empty list asks once
/// before it goes; the screen then closes because deleting a list pops its
/// routes. While
/// the workspace is batch selecting, the menu steps aside so the toolbar holds
/// only the selection's Done. A scope that is not a list
/// passes through unchanged. The page of a list's completed, cancelled or
/// someday tasks names the list under its title and has no menu.
struct MobileListScopeChrome: ViewModifier {
  @Bindable var store: MobileStore
  let scope: MobileTasksScope
  let isBatchSelecting: Bool
  let isSearching: Bool
  @State private var editingList: LorvexList?
  @State private var listAwaitingDelete: LorvexList?

  private var list: LorvexList? {
    guard let listID = scope.listID else { return nil }
    return store.lists?.lists.first { $0.id == listID }
  }

  private var isHistory: Bool { scope.baseStatus != .open }

  func body(content: Content) -> some View {
    subtitle(content)
      .toolbar {
        if let list, !isHistory, !isBatchSelecting {
          ToolbarItem(placement: .primaryAction) {
            actionsMenu(list)
          }
        }
      }
      .sheet(item: $editingList) { list in
        MobileStoreEditListSheet(
          list: list,
          store: store,
          isPresented: Binding(get: { editingList != nil }, set: { if !$0 { editingList = nil } })
        )
      }
  }

  @ViewBuilder
  private func subtitle(_ content: Content) -> some View {
    if #available(iOS 26, *) {
      content.navigationSubtitle((isHistory ? list?.displayName : list?.description) ?? "")
    } else {
      content
    }
  }

  private func actionsMenu(_ list: LorvexList) -> some View {
    Menu {
      if !isSearching {
        // Some menu presentations omit inline picker headings. Each choice
        // should still be clear next to the actions that edit this list.
        Picker(
          String(
            localized: "tasks.list.sort_by", defaultValue: "Sort by", table: "Localizable", bundle: MobileL10n.bundle),
          selection: Binding(
            get: { store.listOrdering[list.id] },
            set: { store.listOrdering[list.id] = $0 })
        ) {
          Text(
            String(
              localized: "tasks.list.sort_by_date", defaultValue: "Sort by Date",
              table: "Localizable", bundle: MobileL10n.bundle)
          )
          .tag(TaskListOrdering.Order.date)
          Text(
            String(
              localized: "tasks.list.sort_by_priority", defaultValue: "Sort by Priority",
              table: "Localizable", bundle: MobileL10n.bundle)
          )
          .tag(TaskListOrdering.Order.priority)
        }
        .pickerStyle(.inline)
        .accessibilityIdentifier("mobileTasks.list.order")
        Divider()
      }
      Button {
        store.prepareListDraft(for: list)
        editingList = list
      } label: {
        Label(
          String(
            localized: "list_detail.edit_list", defaultValue: "Edit List", table: "Localizable",
            bundle: MobileL10n.bundle), systemImage: "pencil")
      }
      .accessibilityIdentifier("mobileTasks.list.edit")

      if !list.isInbox {
        Button {
          Task { _ = await store.setListArchived(list, archived: true) }
        } label: {
          Label(MobileListArchiveCopy.archiveList, systemImage: "archivebox")
        }
        .disabled(store.isArchivingList)
        .accessibilityIdentifier("mobileTasks.list.archive")

        Button(role: .destructive) {
          listAwaitingDelete = list
        } label: {
          Label {
            Text(
              String(
                localized: "list_detail.delete_list", defaultValue: "Delete List",
                table: "Localizable", bundle: MobileL10n.bundle))
            if list.totalCount > 0 {
              Text(
                String(
                  localized: "list_detail.delete_list.needs_empty",
                  defaultValue: "Only an empty list can be deleted",
                  table: "Localizable", bundle: MobileL10n.bundle))
            }
          } icon: {
            Image(systemName: "trash")
          }
        }
        .disabled(list.totalCount > 0 || store.isDeletingList)
        .accessibilityIdentifier("mobileTasks.list.delete")
      }
    } label: {
      Label(
        String(
          localized: "list_detail.actions", defaultValue: "List Actions", table: "Localizable",
          bundle: MobileL10n.bundle), systemImage: "ellipsis")
    }
    .lorvexToolbarHoverEffect()
    .accessibilityIdentifier("mobileTasks.list.actions")
    // The confirmation hangs off the menu that raised it, so on the iPhone it
    // points at the ellipsis button rather than opening away from it.
    .mobileDeleteConfirmation(
      of: list, pending: $listAwaitingDelete,
      title: String(
        localized: "list_detail.delete_confirm.title", defaultValue: "Delete this list?",
        table: "Localizable", bundle: MobileL10n.bundle),
      confirmTitle: String(
        localized: "list_detail.delete_list", defaultValue: "Delete List", table: "Localizable",
        bundle: MobileL10n.bundle)
    ) { list in
      Task { _ = await store.deleteList(list) }
    }
  }
}
