import LorvexCore
import SwiftUI

extension AssistantActivity {
  /// The names of the items, or the kind where an item goes by a day or its name is not known.
  var title: String {
    let names = items.compactMap { item -> String? in
      switch subject {
      case .memory: item.name.map { MemoryEntry.displayTitle(forKey: $0) }
      case .review, .briefing, .schedule, .setting: nil
      case .task, .list, .habit, .event, .tag: item.name
      }
    }
    return names.isEmpty ? subject.label : names.formatted(.list(type: .and))
  }

  /// What happened, then what the title leaves open: how many, which day, or which kind. A task that
  /// was finished and is open again says so.
  func facts(logicalDay: String) -> [String] {
    let count = items.count > 1 ? "\(action.label) (\(items.count.formatted()))" : action.label
    switch subject {
    case .task:
      return items.allSatisfy(wasReopened) ? [count, Action.reopened.label] : [count]
    case .setting:
      return [count]
    case .review, .briefing, .schedule:
      let day = items.first.flatMap { LorvexDateFormatters.ymdUTC.date(from: $0.id) }
      return [count] + (day.map { [LorvexDayPhrase.phrase(for: $0, logicalDay: logicalDay, position: .leading)] } ?? [])
    case .list, .habit, .event, .tag, .memory:
      return title == subject.label ? [count] : [count, subject.label]
    }
  }
}

extension AssistantActivity.Subject {
  var systemImage: String {
    switch self {
    case .task: "checkmark.circle"
    case .list: LorvexWindowID.lists.systemImage
    case .habit: LorvexWindowID.habits.systemImage
    case .event, .schedule: LorvexWindowID.calendar.systemImage
    case .tag: "tag"
    case .memory: SidebarSelection.memory.systemImage
    case .review: LorvexWindowID.reviews.systemImage
    case .briefing: "text.alignleft"
    case .setting: "gearshape"
    }
  }

  var label: String {
    switch self {
    case .task:
      String(localized: "app.command_menu.task", defaultValue: "Task", table: "Localizable", bundle: LorvexL10n.bundle)
    case .list:
      String(localized: "tasks.column.list", defaultValue: "List", table: "Localizable", bundle: LorvexL10n.bundle)
    case .habit:
      String(
        localized: "assistant.activity.kind.habit", defaultValue: "Habit", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .event:
      String(
        localized: "assistant.activity.kind.event", defaultValue: "Event", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .tag:
      String(
        localized: "assistant.activity.kind.tag", defaultValue: "Tag", table: "Localizable", bundle: LorvexL10n.bundle)
    case .memory:
      String(localized: "sidebar.item.memory", defaultValue: "Memory", table: "Localizable", bundle: LorvexL10n.bundle)
    case .review:
      String(localized: "sidebar.item.reviews", defaultValue: "Review", table: "Localizable", bundle: LorvexL10n.bundle)
    case .briefing:
      String(
        localized: "assistant.activity.kind.briefing", defaultValue: "Daily Briefing", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .schedule:
      String(
        localized: "today.calm.schedule.title", defaultValue: "Schedule", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .setting:
      String(
        localized: "assistant.activity.kind.setting", defaultValue: "Setting", table: "Localizable",
        bundle: LorvexL10n.bundle)
    }
  }
}

extension AssistantActivity.Action {
  var label: String {
    switch self {
    case .created:
      String(
        localized: "assistant.activity.action.created", defaultValue: "Created", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .changed:
      String(
        localized: "assistant.activity.action.changed", defaultValue: "Changed", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .completed:
      String(
        localized: "assistant.activity.action.completed", defaultValue: "Completed", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .reopened:
      String(
        localized: "assistant.activity.action.reopened", defaultValue: "Reopened", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .cancelled:
      String(
        localized: "assistant.activity.action.cancelled", defaultValue: "Cancelled", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .deleted:
      String(
        localized: "assistant.activity.action.deleted", defaultValue: "Deleted", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .archived:
      String(
        localized: "assistant.activity.action.archived", defaultValue: "Archived", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .restored:
      String(
        localized: "assistant.activity.action.restored", defaultValue: "Restored", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .rescheduled:
      String(
        localized: "assistant.activity.action.rescheduled", defaultValue: "Moved to another day",
        table: "Localizable", bundle: LorvexL10n.bundle)
    case .movedToList:
      String(
        localized: "assistant.activity.action.moved_to_list", defaultValue: "Moved to another list",
        table: "Localizable", bundle: LorvexL10n.bundle)
    case .started:
      String(
        localized: "assistant.activity.action.started", defaultValue: "Started", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .paused:
      String(
        localized: "assistant.activity.action.paused", defaultValue: "Paused", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .someday:
      String(
        localized: "assistant.activity.action.someday", defaultValue: "Moved to Someday", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .handedBack:
      String(
        localized: "assistant.activity.action.handed_back", defaultValue: "Handed back", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .checkedIn:
      String(
        localized: "assistant.activity.action.checked_in", defaultValue: "Checked in", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .checkInRemoved:
      String(
        localized: "assistant.activity.action.check_in_removed", defaultValue: "Check-in removed",
        table: "Localizable", bundle: LorvexL10n.bundle)
    case .skipped:
      String(
        localized: "habits.heatmap.legend.skipped", defaultValue: "Skipped", table: "Localizable",
        bundle: LorvexL10n.bundle)
    }
  }
}
