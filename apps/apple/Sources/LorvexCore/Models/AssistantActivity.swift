import Foundation
import LorvexDomain
import LorvexStore

/// One thing an assistant did, for a person to read: which item, and what happened to it. The words
/// are the interface's, because the log's own summary is English and may name an item by its
/// identifier.
public struct AssistantActivity: Identifiable, Equatable, Sendable {
  public enum Subject: String, CaseIterable, Sendable {
    case task, list, habit, event, tag, memory, review, briefing, schedule, setting
  }

  public enum Action: String, CaseIterable, Sendable {
    case created, changed, completed, reopened, cancelled, deleted, archived, restored
    case rescheduled, movedToList, started, paused, someday, handedBack
    case checkedIn, checkInRemoved, skipped
  }

  public struct Item: Identifiable, Equatable, Sendable {
    public let id: String
    /// Nil when the item is gone and the log did not keep its name.
    public let name: String?
    /// True for a task an assistant put in the Trash. No list of tasks shows it, so it can only be
    /// brought back from here or by an assistant.
    public let isArchived: Bool
    /// True for a task that is completed or cancelled now, whoever finished it.
    public let isFinished: Bool
    /// True when it was deleted since. The log may still know its name.
    public let isGone: Bool
    /// What to compare and put back its change by (`previewAssistantEdit(id:)`); nil when that is
    /// not possible.
    public let changeID: String?
    /// The log row that holds a task as it was before this write completed or cancelled it, for
    /// `tasksBeforeAssistantFinished(_:)`; nil when the log did not keep it.
    public let finishID: String?

    public init(
      id: String, name: String?, isArchived: Bool = false, isFinished: Bool = false,
      isGone: Bool = false, changeID: String? = nil, finishID: String? = nil
    ) {
      self.id = id
      self.name = name
      self.isArchived = isArchived
      self.isFinished = isFinished
      self.isGone = isGone
      self.changeID = changeID
      self.finishID = finishID
    }
  }

  public let id: String
  public let date: Date
  public let subject: Subject
  public let action: Action
  public let items: [Item]

  public init(id: String, date: Date, subject: Subject, action: Action, items: [Item]) {
    self.id = id
    self.date = date
    self.subject = subject
    self.action = action
    self.items = items
  }

  init?(_ row: AiChangelogActivityRow) {
    guard let subject = Subject(row.entityType), let date = TaskReminderDateTime.instant(from: row.timestamp)
    else { return nil }
    // A habit's reminder goes by the name of its habit, which such a write only changes.
    let action =
      row.entityType == .habitReminderPolicy
      ? .changed : Action(operation: row.operation, subject: subject, tool: row.mcpTool)
    let isUndoable =
      SwiftLorvexCoreService.RecordedUpdate.Kind(operation: row.operation, entityType: row.entityType.rawValue) != nil
    self.init(
      id: row.id, date: date, subject: subject, action: action,
      items: row.items.map { item in
        Item(
          id: item.id,
          name: subject == .list
            ? item.name.map { LorvexListNaming.displayName(id: item.id, name: $0) } : item.name,
          isArchived: item.isArchived, isFinished: item.isFinished, isGone: item.isGone,
          changeID: isUndoable && !item.isGone ? item.changeID : nil,
          finishID: subject == .task && action.finishes && !item.isGone ? item.changeID : nil)
      })
  }
}

extension AssistantActivity {
  /// Where one of the items can be looked at; nil when it is gone, in the Trash or has no place of
  /// its own. Only the briefing of `today` is shown anywhere.
  public func route(to item: Item, today: String? = nil) -> LorvexDeepLinkRoute? {
    guard item.name != nil, !item.isGone, !item.isArchived, action != .deleted else { return nil }
    switch subject {
    case .task: return .task(item.id)
    case .list: return .list(item.id)
    case .habit: return .habit(item.id)
    case .event: return .event(item.id)
    case .memory: return .destination(.memory)
    case .review: return .review(date: item.id)
    case .schedule: return .calendarDay(item.id)
    case .briefing: return item.id == today ? .destination(.today) : nil
    case .tag, .setting: return nil
    }
  }

  /// True for a task this write completed or cancelled that is still finished.
  public func canReopen(_ item: Item) -> Bool {
    finishedTasks && item.isFinished && !item.isArchived
  }

  /// True for a task this write completed or cancelled that is unfinished again.
  public func wasReopened(_ item: Item) -> Bool {
    finishedTasks && !item.isFinished && !item.isArchived && !item.isGone
  }

  /// True for a task this write created that is still to be done, which can be put away again.
  public func canArchive(_ item: Item) -> Bool {
    subject == .task && action == .created && !item.isArchived && !item.isGone && !item.isFinished
  }

  private var finishedTasks: Bool { subject == .task && action.finishes }

  /// True for an item a daily backup can bring back.
  public func isRecoverable(_ item: Item) -> Bool {
    action == .deleted && item.isGone && [.task, .habit, .event, .memory].contains(subject)
  }
}

extension AssistantActivity.Subject {
  init?(_ kind: EntityKind) {
    switch kind {
    case .task: self = .task
    case .list: self = .list
    case .habit, .habitReminderPolicy: self = .habit
    case .calendarEvent: self = .event
    case .tag: self = .tag
    case .memory: self = .memory
    case .dailyReview: self = .review
    case .dailyBriefing: self = .briefing
    case .dailySchedule: self = .schedule
    case .preference: self = .setting
    default: return nil
    }
  }
}

extension AssistantActivity.Action {
  /// True for one after which a task is done with.
  var finishes: Bool { self == .completed || self == .cancelled }

  /// What a recorded write means to a person. An operation without a word of its own changed the
  /// item in some other way.
  init(operation: String, subject: AssistantActivity.Subject, tool: String?) {
    // A list goes to the archive and comes back as an update of the list.
    if tool == "archive_list" {
      self = .archived
      return
    }
    if tool == "unarchive_list" {
      self = .restored
      return
    }
    switch operation {
    case SyncNaming.opUpsert:
      // The log uses one word for a new item, a rewritten one and a new link between two items.
      let makesItem = tool.map { $0.hasPrefix("create_") || $0.hasPrefix("batch_create_") } ?? true
      self = makesItem && [.task, .list, .habit, .event].contains(subject) ? .created : .changed
    case SyncNaming.opDelete:
      self = tool?.hasPrefix("unlink_") == true ? .changed : .deleted
    case "batch_create", "batch_create_calendar_events": self = .created
    case "complete", "batch_complete": self = subject == .habit ? .checkedIn : .completed
    case "uncomplete": self = .checkInRemoved
    case "skip": self = .skipped
    case "reopen", "batch_reopen": self = .reopened
    case "cancel", "batch_cancel", "batch_cancel_in_list": self = .cancelled
    case "defer", "batch_defer", "undo_defer": self = .rescheduled
    case "move", "batch_move": self = .movedToList
    case "start": self = .started
    case "pause": self = .paused
    case "someday": self = .someday
    case "archive": self = .archived
    case "unarchive": self = .restored
    case "return_task": self = .handedBack
    default: self = operation.hasPrefix("delete_calendar_series") ? .deleted : .changed
    }
  }
}

/// The newest things assistants did here, newest first.
public struct AssistantActivityPage: Equatable, Sendable {
  public let entries: [AssistantActivity]
  /// Whether the log holds earlier ones.
  public let hasEarlier: Bool

  public init(entries: [AssistantActivity], hasEarlier: Bool) {
    self.entries = entries
    self.hasEarlier = hasEarlier
  }
}
