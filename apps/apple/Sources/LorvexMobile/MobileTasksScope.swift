import LorvexCore
import SwiftUI

/// What slice of the task corpus the Tasks workspace is showing. The Tasks tab
/// is a home of smart collections + lists; drilling into any of them pushes the
/// workspace scoped to one of these.
public enum MobileTasksScope: Hashable, Sendable {
  /// All open tasks.
  case all
  /// Open tasks with a planned day or deadline.
  case scheduled
  /// Open top-priority tasks.
  case priority
  /// Parked "someday" tasks.
  case someday
  /// Resolved (completed) tasks, for review.
  case completed
  /// Cancelled tasks, kept inspectable so old decisions stay reviewable.
  case cancelled
  /// Open tasks in a specific list.
  case list(LorvexList.ID)
  /// The someday, completed or cancelled tasks of a specific list, opened from
  /// the end of its page.
  case listHistory(LorvexList.ID, MobileTaskWorkspaceStatus)

  /// The underlying status filter this scope queries.
  var baseStatus: MobileTaskWorkspaceStatus {
    switch self {
    case .all, .scheduled, .priority, .list: .open
    case .someday: .someday
    case .completed: .completed
    case .cancelled: .cancelled
    case .listHistory(_, let status): status
    }
  }

  /// The empty-state title for this scope. Scheduled and Priority can be empty
  /// while open tasks exist (none has a date, none is high priority), so
  /// they name what they hold; every other scope shows its status lane's title.
  var emptyTitle: String {
    switch self {
    case .scheduled:
      String(
        localized: "tasks.empty.scheduled.title", defaultValue: "No Scheduled Tasks",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .priority:
      String(
        localized: "tasks.empty.priority.title", defaultValue: "No High-Priority Tasks",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .all, .someday, .completed, .cancelled, .list, .listHistory:
      baseStatus.emptyTitle
    }
  }

  /// The empty-state message for this scope, paired with ``emptyTitle``.
  /// Scheduled and Priority explain which open tasks they collect; every other
  /// scope shows its status lane's message.
  var emptyMessage: String {
    switch self {
    case .scheduled:
      String(
        localized: "tasks.empty.scheduled.message",
        defaultValue: "Open tasks with a planned day or a deadline appear here.",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .priority:
      String(
        localized: "tasks.empty.priority.message",
        defaultValue: "Open tasks with high priority appear here.",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .all, .someday, .completed, .cancelled, .list, .listHistory:
      baseStatus.emptyMessage
    }
  }

  /// The list filter, when scoped to a single list.
  var listID: LorvexList.ID? {
    switch self {
    case .list(let id), .listHistory(let id, _): id
    case .all, .scheduled, .priority, .someday, .completed, .cancelled: nil
    }
  }

  /// The navigation-title name for this scope. For a list, resolves the live
  /// list name from the store (falling back to "Lists").
  @MainActor
  func displayTitle(store: MobileStore) -> String {
    switch self {
    case .all:
      String(
        localized: "tasks.scope.all", defaultValue: "All", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .scheduled:
      String(
        localized: "tasks.scope.scheduled", defaultValue: "Scheduled", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .priority:
      String(
        localized: "tasks.scope.priority", defaultValue: "Priority", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .someday:
      String(
        localized: "tasks.scope.someday", defaultValue: "Someday", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .completed:
      String(
        localized: "tasks.scope.completed", defaultValue: "Completed", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .cancelled:
      String(
        localized: "tasks.scope.cancelled", defaultValue: "Cancelled", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .list(let id):
      store.lists?.lists.first(where: { $0.id == id })?.displayName
        ?? String(
          localized: "destination.lists", defaultValue: "Lists", table: "Localizable",
          bundle: MobileL10n.bundle)
    case .listHistory(_, let status):
      status.collection.displayTitle(store: store)
    }
  }
}

/// A smart collection card on the Tasks home (a fixed, cross-list cut).
struct MobileTaskSmartCollection: Identifiable {
  let scope: MobileTasksScope
  let title: String
  let systemImage: String
  let tint: Color
  var id: String { title }

  static let grid: [MobileTaskSmartCollection] = [.all, .scheduled, .priority, .someday]

  static let all = MobileTaskSmartCollection(
    scope: .all,
    title: String(
      localized: "tasks.scope.all", defaultValue: "All", table: "Localizable",
      bundle: MobileL10n.bundle),
    systemImage: "rectangle.stack.fill", tint: LorvexDesign.Palette.Destination.all)

  static let scheduled = MobileTaskSmartCollection(
    scope: .scheduled,
    title: String(
      localized: "tasks.scope.scheduled", defaultValue: "Scheduled", table: "Localizable",
      bundle: MobileL10n.bundle),
    systemImage: "calendar", tint: LorvexDesign.Palette.Destination.scheduled)

  static let priority = MobileTaskSmartCollection(
    scope: .priority,
    title: String(
      localized: "tasks.scope.priority", defaultValue: "Priority", table: "Localizable",
      bundle: MobileL10n.bundle),
    systemImage: "exclamationmark.circle.fill", tint: LorvexDesign.Palette.Destination.priority)

  static let someday = MobileTaskSmartCollection(
    scope: .someday,
    title: String(
      localized: "tasks.scope.someday", defaultValue: "Someday", table: "Localizable",
      bundle: MobileL10n.bundle),
    systemImage: "moon.stars.fill", tint: LorvexDesign.Palette.Destination.someday)
}
