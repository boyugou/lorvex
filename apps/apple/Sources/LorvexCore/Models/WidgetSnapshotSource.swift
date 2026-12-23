import Foundation

/// The complete database-backed input to one widget/watch projection, captured
/// from a single SQLite transaction.
///
/// `storageGeneration` is the durable physical-store generation for the managed
/// store. A snapshot writer compares it before workspace identity or local
/// sequence, preventing a delayed pre-reset or pre-quarantine projection from
/// resurrecting superseded titles after a fresh workspace has been published.
/// `logicalDay` is the exact day key used by every date-sensitive query in the
/// transaction. Projectors must not recompute it later from wall time: a source
/// read that straddles midnight still represents the day it was asked to load.
public struct WidgetSnapshotSource: Sendable, Equatable {
  public let storageGeneration: Int
  public let logicalDay: String
  /// IANA timezone that owns ``logicalDay`` and every bounded day query in this
  /// transaction. Projectors and readers must use it for freshness/midnight.
  public let timezone: String
  /// The day's list in Today's order, with the day's briefing.
  public let today: TodaySnapshot
  public let habits: HabitCatalogSnapshot?
  public let lists: ListCatalogSnapshot?
  public let stats: WidgetStatsSource?
  /// The calendar events that occur on ``logicalDay``, in the order of the
  /// day's agenda (``Swift/Sequence/sortedForAgenda(on:)``), read as the
  /// app's calendar reads them.
  public let events: [CalendarTimelineEvent]
  /// Last terminal Watch command by installation, read alongside the same
  /// revision's tasks and habits. Nil means the bounds are unavailable.
  public let watchTerminalSequences: [String: Int64]?
  /// The day after ``logicalDay`` as the same revision holds it, when the
  /// reader asked for it.
  public let nextDay: WidgetSnapshotNextDaySource?

  public init(
    storageGeneration: Int,
    logicalDay: String,
    timezone: String,
    today: TodaySnapshot,
    habits: HabitCatalogSnapshot?,
    lists: ListCatalogSnapshot?,
    stats: WidgetStatsSource?,
    events: [CalendarTimelineEvent] = [],
    watchTerminalSequences: [String: Int64]? = nil,
    nextDay: WidgetSnapshotNextDaySource? = nil
  ) {
    self.storageGeneration = max(0, storageGeneration)
    self.logicalDay = logicalDay
    self.timezone = timezone
    self.today = today
    self.habits = habits
    self.lists = lists
    self.stats = stats
    self.events = events
    self.watchTerminalSequences = watchTerminalSequences
    self.nextDay = nextDay
  }
}

/// What Today will list on the day after a ``WidgetSnapshotSource``'s own if
/// nothing changes until then: the tasks still open and the ones planned or due
/// that day, its habits with nothing checked in, and its counts. The Watch
/// turns to it at midnight, when the phone may be asleep.
public struct WidgetSnapshotNextDaySource: Sendable, Equatable {
  public let logicalDay: String
  public let today: TodaySnapshot
  public let habits: HabitCatalogSnapshot?
  public let stats: WidgetStatsSource?

  public init(
    logicalDay: String, today: TodaySnapshot, habits: HabitCatalogSnapshot?,
    stats: WidgetStatsSource?
  ) {
    self.logicalDay = logicalDay
    self.today = today
    self.habits = habits
    self.stats = stats
  }
}

/// Atomic source read used by every production widget/watch publisher.
///
/// This is a refinement rather than another requirement on the large app core
/// facade: production's `SwiftLorvexCoreService` is the sole implementation,
/// while narrow test doubles can remain intentionally lightweight. Publishers
/// fail if a shipping core lacks this contract instead of silently rebuilding a
/// mixed-revision snapshot through several independent reads.
public protocol LorvexWidgetSnapshotSourceServicing: Sendable {
  /// `date == nil` is the production path: the core captures the configured
  /// product day from SQLite inside the same transaction as every dependent
  /// query. A concrete day is a deterministic test/backfill seam only.
  /// `includesNextDay` reads the day after it as well, for a paired Watch.
  func loadWidgetSnapshotSource(
    date: String?, includesNextDay: Bool
  ) async throws -> WidgetSnapshotSource
}

extension LorvexWidgetSnapshotSourceServicing {
  public func loadWidgetSnapshotSource(date: String?) async throws -> WidgetSnapshotSource {
    try await loadWidgetSnapshotSource(date: date, includesNextDay: false)
  }
}
