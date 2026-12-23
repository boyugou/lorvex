import LorvexCore
import SwiftUI

extension MobileTaskWorkspaceStatus {
  /// The tasks a list's page leaves out, in the order it offers them.
  static let history: [Self] = [.someday, .completed, .cancelled]

  /// The collection of the tasks in this status across every list.
  var collection: MobileTasksScope {
    switch self {
    case .open: .all
    case .someday: .someday
    case .completed: .completed
    case .cancelled: .cancelled
    }
  }
}

extension MobileStore {
  /// How many someday, completed and cancelled tasks list `id` holds, or nil
  /// when one of the counts could not be read.
  func listHistoryCounts(_ id: LorvexList.ID) async -> [MobileTaskWorkspaceStatus: Int]? {
    var counts: [MobileTaskWorkspaceStatus: Int] = [:]
    for status in MobileTaskWorkspaceStatus.history {
      guard let page = await readTaskWorkspacePage(scope: .listHistory(id, status), query: "", limit: 1)
      else { return nil }
      counts[status] = page.totalMatching
    }
    return counts
  }
}

/// The end of a list's page: what the list holds besides its open tasks. A list
/// can be deleted only when it is empty, so a page that shows no open task has
/// to show what is left.
struct MobileListHistorySection: View {
  let store: MobileStore
  let listID: LorvexList.ID
  let counts: [MobileTaskWorkspaceStatus: Int]

  private var statuses: [MobileTaskWorkspaceStatus] {
    MobileTaskWorkspaceStatus.history.filter { counts[$0, default: 0] > 0 }
  }

  var body: some View {
    if !statuses.isEmpty {
      Section {
        // By the status itself: its string identifier would make the row a
        // choice in a list whose selection is a task identifier.
        ForEach(statuses, id: \.self) { status in
          // Not a link: one tap on a link here opened its page twice on
          // iOS 26.5. The list's selection is a task, and this row is none.
          Button {
            store.openTasksScopeOnCurrentStack(.listHistory(listID, status))
          } label: {
            HStack(spacing: LorvexDesign.Spacing.s) {
              MobileNavigationRow(
                title: status.collection.displayTitle(store: store),
                systemImage: symbol(status), tint: tint(status), count: counts[status])
              Image(systemName: "chevron.forward")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier("mobileTasks.listHistory.\(status.rawValue)")
        }
      }
    }
  }

  private func symbol(_ status: MobileTaskWorkspaceStatus) -> String {
    switch status {
    case .open: MobileTaskSmartCollection.all.systemImage
    case .someday: MobileTaskSmartCollection.someday.systemImage
    case .completed: "checkmark"
    case .cancelled: "xmark"
    }
  }

  private func tint(_ status: MobileTaskWorkspaceStatus) -> Color {
    switch status {
    case .open: MobileTaskSmartCollection.all.tint
    case .someday: MobileTaskSmartCollection.someday.tint
    case .completed: LorvexDesign.Palette.done
    case .cancelled: LorvexDesign.Palette.cancelled
    }
  }
}
