import Foundation
import LorvexCore
import Observation

/// Holds runtime state for the lists domain: the loaded catalog and the
/// selected list with its detail snapshot. A list sheet's form is its own
/// ``ListDraft``.
@MainActor
@Observable
final class AppStoreListsStorage {
  var lists: ListCatalogSnapshot?
  /// Lists retired via archive: hidden from the main Lists section but kept,
  /// with all their tasks, so completed history stays under the list's name.
  var archivedLists: ListCatalogSnapshot?
  /// What a task row shows of the list that owns its task, for every list,
  /// active or archived. It is stored apart from the catalogs because a
  /// list's counts change with every task completed or added: a row that
  /// reads this is redrawn when a list is renamed, recoloured or archived,
  /// and not when a count moves. ``AppStore`` rebuilds it on every write of a
  /// catalog.
  var taskRowLists: [LorvexList.ID: TaskRowOwningList] = [:]
  var selectedListID: LorvexList.ID?
  var selectedListDetail: ListDetailSnapshot?
  /// True while the next page of the selected list's tasks is in flight.
  var isLoadingMoreSelectedListTasks = false
  var selectedListTaskIDs = Set<LorvexTask.ID>()

  func reset() {
    lists = nil
    archivedLists = nil
    taskRowLists = [:]
    selectedListID = nil
    selectedListDetail = nil
    isLoadingMoreSelectedListTasks = false
    selectedListTaskIDs.removeAll()
  }
}

/// The part of a list that a task row shows beside a task the list owns.
struct TaskRowOwningList: Equatable {
  /// The list's name as rows show it, with an archived list marked as such.
  var name: String
  /// The list's icon, or the archive glyph for an archived list.
  var icon: String?
  /// `#RRGGBB` hex; nil leaves the row's own secondary tint.
  var color: String?
  var isArchived: Bool
}
