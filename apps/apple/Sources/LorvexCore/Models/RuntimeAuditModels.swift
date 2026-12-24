import LorvexDomain
public struct AIChangelogSnapshot: Equatable, Sendable {
  public var entries: [AIChangelogEntry]
  public var truncated: Bool
  public var nextOffset: Int?

  public init(entries: [AIChangelogEntry], truncated: Bool, nextOffset: Int?) {
    self.entries = entries
    self.truncated = truncated
    self.nextOffset = nextOffset
  }
}

public struct AIChangelogEntry: Identifiable, Equatable, Sendable {
  public var id: String
  public var timestamp: String?
  public var entityType: String
  public var operation: String
  public var entityId: String?
  public var summary: String
  public var initiatedBy: String?
  public var mcpTool: String?
  /// True when the row recorded the entity as it was before the change.
  public var hasBefore: Bool
  /// True when the row recorded the entity as it was after the change.
  public var hasAfter: Bool
  /// The current title of the task the row is about; nil for other entity
  /// kinds, a batch, or a task that no longer exists.
  public var entityTitle: String?

  public init(
    id: String,
    timestamp: String?,
    entityType: String,
    operation: String,
    entityId: String? = nil,
    summary: String,
    initiatedBy: String?,
    mcpTool: String?,
    hasBefore: Bool = false,
    hasAfter: Bool = false,
    entityTitle: String? = nil
  ) {
    self.id = id
    self.timestamp = timestamp
    self.entityType = entityType
    self.operation = operation
    self.entityId = entityId
    self.summary = summary
    self.initiatedBy = initiatedBy
    self.mcpTool = mcpTool
    self.hasBefore = hasBefore
    self.hasAfter = hasAfter
    self.entityTitle = entityTitle
  }
}

/// The item after an undo of an assistant's update or deferral, with the
/// restored fields and the fields left in their current state.
public struct UndoAIChangeResult: Equatable, Sendable {
  /// The item the change was about, as it is now.
  public enum Subject: Equatable, Sendable {
    case task(LorvexTask)
    case calendarEvent(CalendarTimelineEvent)
    case list(LorvexList)
    case habit(LorvexHabit)
    case memory(MemoryEntry)

    public var task: LorvexTask? {
      if case .task(let task) = self { return task }
      return nil
    }

    public var event: CalendarTimelineEvent? {
      if case .calendarEvent(let event) = self { return event }
      return nil
    }

    public var list: LorvexList? {
      if case .list(let list) = self { return list }
      return nil
    }

    public var habit: LorvexHabit? {
      if case .habit(let habit) = self { return habit }
      return nil
    }

    public var memory: MemoryEntry? {
      if case .memory(let memory) = self { return memory }
      return nil
    }

    /// The color a person gave the item, for those that have one.
    public var color: String? { event?.color ?? list?.color ?? habit?.color }
  }

  public var subject: Subject
  /// Restored field names, including `reminders.<id>` for individual reminders.
  public var reverted: [String]
  /// Fields the change touched that could not be restored safely.
  public var kept: [String]

  public init(subject: Subject, reverted: [String], kept: [String]) {
    self.subject = subject
    self.reverted = reverted
    self.kept = kept
  }

  public init(task: LorvexTask, reverted: [String], kept: [String]) {
    self.init(subject: .task(task), reverted: reverted, kept: kept)
  }

  public init(event: CalendarTimelineEvent, reverted: [String], kept: [String]) {
    self.init(subject: .calendarEvent(event), reverted: reverted, kept: kept)
  }

  public var task: LorvexTask? { subject.task }
  public var event: CalendarTimelineEvent? { subject.event }
}
