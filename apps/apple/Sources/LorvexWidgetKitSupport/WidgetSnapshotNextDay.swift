import Foundation
import LorvexCore

extension WidgetSnapshot {
  /// What Today lists on the day after a snapshot's own, as far as was known
  /// when the snapshot was made.
  public struct NextDay: Codable, Equatable, Sendable {
    public let logicalDay: String
    public let stats: Stats
    public let tasks: [TodayTask]
    public let habits: [HabitSummary]

    enum CodingKeys: String, CodingKey {
      case logicalDay = "logical_day"
      case stats, tasks, habits
    }

    public init(logicalDay: String, stats: Stats, tasks: [TodayTask], habits: [HabitSummary]) {
      self.logicalDay = logicalDay
      self.stats = stats
      self.tasks = tasks
      self.habits = habits
    }
  }

  /// This snapshot with `nextDay` beside its own day.
  public func carrying(nextDay: NextDay?) -> WidgetSnapshot {
    WidgetSnapshot(
      version: version, generatedAt: generatedAt, storageGeneration: storageGeneration,
      focusFilterRevision: focusFilterRevision, workspaceInstanceID: workspaceInstanceID,
      localChangeSequence: localChangeSequence, timezone: timezone, logicalDay: logicalDay,
      stats: stats, briefing: briefing, tasks: tasks, habits: habits, lists: lists,
      listStats: listStats, events: events, scopeList: scopeList,
      watchTerminalSequences: watchTerminalSequences, nextDay: nextDay)
  }

  /// The snapshot once its next day has begun, or nil when it carries none. It
  /// keeps the time it was made, so its age still says how old the data is, and
  /// drops what belonged to the day before: the briefing and the events.
  public func turnedToNextDay() -> WidgetSnapshot? {
    guard let nextDay else { return nil }
    return WidgetSnapshot(
      version: version, generatedAt: generatedAt, storageGeneration: storageGeneration,
      focusFilterRevision: focusFilterRevision, workspaceInstanceID: workspaceInstanceID,
      localChangeSequence: localChangeSequence, timezone: timezone,
      logicalDay: nextDay.logicalDay, stats: nextDay.stats, briefing: nil, tasks: nextDay.tasks,
      habits: nextDay.habits, watchTerminalSequences: watchTerminalSequences)
  }

  /// Whether `other` was read from the same revision of the same store for the
  /// same day, so a day read beside one belongs with the other.
  func isSameRevision(as other: WidgetSnapshot) -> Bool {
    storageGeneration == other.storageGeneration && focusFilterRevision == other.focusFilterRevision
      && workspaceInstanceID == other.workspaceInstanceID
      && localChangeSequence == other.localChangeSequence && logicalDay == other.logicalDay
  }
}
