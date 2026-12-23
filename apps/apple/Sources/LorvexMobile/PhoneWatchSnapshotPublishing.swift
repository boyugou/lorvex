import Foundation
import LorvexCore
import LorvexWidgetKitSupport
import OSLog

/// Final phone→watch transport for a workspace-fenced replica envelope.
public protocol WatchReplicaPublishing: Sendable {
  @MainActor
  func publish(replicaEnvelope: LorvexWatchReplicaEnvelope) async
}

enum WatchReplicaSnapshotProjectionError: Error, Equatable {
  case essentialFieldsExceedLimit
  case invalidSemanticField(String)
}

/// Converts the shared widget snapshot into the bounded subset the Watch app
/// reads: the head of Today's list with each task's saved time and whether it
/// waits on an unfinished task, today's habits, the day's counts, and the same
/// of the day after, which the watch turns to at midnight. Source
/// order is stable, so a constrained replica always holds the same leading
/// tasks and habits for the same source value. The briefing and the list
/// catalog stay on the phone; the watch shows neither.
struct WatchReplicaSnapshotProjector: Sendable {
  /// The most tasks the replica carries. The watch counts the rest from the
  /// uncapped `stats.today_count` ("3 more today").
  static let maximumTasks = 20
  /// Tasks kept before habits give way to the transfer budget.
  static let minimumTasksBeforeHabits = 6
  static let maximumVisibleHabits = 16

  func encodedSnapshot(from source: WidgetSnapshot) throws -> Data {
    guard source.version == WidgetSnapshot.supportedVersion else {
      throw WatchReplicaSnapshotProjectionError.invalidSemanticField("version")
    }
    try Self.requireCanonicalTimestamp(source.generatedAt, field: "generated_at")
    if let timezone = source.timezone, TimeZone(identifier: timezone) == nil {
      throw WatchReplicaSnapshotProjectionError.invalidSemanticField("timezone")
    }
    if let logicalDay = source.logicalDay {
      try Self.requireCanonicalDate(logicalDay, field: "logical_day")
    }

    let tasks = try Self.projected(source.tasks)
    let habits = try Self.projected(source.habits)
    var nextDay = try source.nextDay.map(Self.projected)
    var taskCount = tasks.count
    var habitCount = habits.count

    // The direct reply and application context can deliver the same revision.
    // Identical bytes let the watch preserve its original receipt timestamp.
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    while true {
      let projected = WidgetSnapshot(
        version: source.version,
        generatedAt: source.generatedAt,
        storageGeneration: source.storageGeneration,
        focusFilterRevision: source.focusFilterRevision,
        // The envelope fence carries the canonical lowercase id, and the watch
        // pairs the two, so the embedded snapshot carries the same spelling.
        workspaceInstanceID: source.workspaceInstanceID.lowercased(),
        localChangeSequence: source.localChangeSequence,
        timezone: source.timezone,
        logicalDay: source.logicalDay,
        stats: source.stats,
        briefing: nil,
        tasks: Array(tasks.prefix(taskCount)),
        habits: Array(habits.prefix(habitCount)),
        lists: [],
        // The Watch draws no events.
        listStats: [],
        watchTerminalSequences: source.watchTerminalSequences,
        nextDay: nextDay)
      let data = try encoder.encode(projected)
      if data.count <= LorvexWatchReplicaEnvelope.maximumSnapshotBytes {
        return data
      }
      if let day = nextDay {
        nextDay = Self.shortened(day)
      } else if taskCount > Self.minimumTasksBeforeHabits {
        taskCount -= 1
      } else if habitCount > 0 {
        habitCount -= 1
      } else if taskCount > 0 {
        taskCount -= 1
      } else {
        throw WatchReplicaSnapshotProjectionError.essentialFieldsExceedLimit
      }
    }
  }

  private static func projected(_ day: WidgetSnapshot.NextDay) throws -> WidgetSnapshot.NextDay {
    try requireCanonicalDate(day.logicalDay, field: "next_day.logical_day")
    return WidgetSnapshot.NextDay(
      logicalDay: day.logicalDay, stats: day.stats, tasks: try projected(day.tasks),
      habits: try projected(day.habits))
  }

  /// The next day with one task less, or nil once it would no longer show the
  /// head of the list. It gives way to the transfer budget before anything of
  /// the day itself does.
  private static func shortened(_ day: WidgetSnapshot.NextDay) -> WidgetSnapshot.NextDay? {
    guard day.tasks.count > minimumTasksBeforeHabits else { return nil }
    return WidgetSnapshot.NextDay(
      logicalDay: day.logicalDay, stats: day.stats, tasks: day.tasks.dropLast(),
      habits: day.habits)
  }

  private static func projected(
    _ tasks: [WidgetSnapshot.TodayTask]
  ) throws -> [WidgetSnapshot.TodayTask] {
    try tasks.prefix(Self.maximumTasks).map { task in
      try Self.requireCanonicalUUID(task.id, field: "tasks.id")
      guard task.isActionable else {
        throw WatchReplicaSnapshotProjectionError.invalidSemanticField("tasks.status")
      }
      if let dueDate = task.dueDate {
        try Self.requireCanonicalDate(dueDate, field: "tasks.due_date")
      }
      // A saved time reaches the watch only as a well-formed pair; anything
      // else is dropped rather than failing the whole replica.
      let time = Self.clockPair(task.scheduledStart, task.scheduledEnd)
      return WidgetSnapshot.TodayTask(
        id: task.id,
        title: Self.bounded(task.title, maximumUTF8Bytes: 1_024),
        status: task.status,
        dueDate: task.dueDate,
        priority: task.priority,
        // The Watch never consumes list identity. Omitting it avoids carrying a
        // second mutation-capable identifier through a contract that does not
        // need it, and is safer than truncating an opaque identity.
        listID: nil,
        estimatedMinutes: task.estimatedMinutes,
        scheduledStart: time?.start,
        scheduledEnd: time?.end,
        isBlocked: task.isBlocked,
        // Only ownership travels. Never include requests or reply bodies.
        delegation: task.delegationMarker)
    }
  }

  private static func projected(
    _ habits: [WidgetSnapshot.HabitSummary]
  ) throws -> [WidgetSnapshot.HabitSummary] {
    try habits.prefix(Self.maximumVisibleHabits).map { habit in
      try Self.requireCanonicalUUID(habit.id, field: "habits.id")
      return WidgetSnapshot.HabitSummary(
        id: habit.id,
        name: Self.bounded(habit.name, maximumUTF8Bytes: 1_024),
        // An icon is an SF Symbol identifier, not prose. Preserve a bounded
        // identifier exactly; drop an impossible oversized value instead of
        // truncating it into a different symbol name.
        icon: habit.icon.flatMap { $0.utf8.count <= 128 ? $0 : nil },
        completedToday: habit.completedToday,
        target: habit.target,
        // A color is a `#RRGGBB` token; anything longer is not one.
        color: habit.color.flatMap { $0.utf8.count <= 16 ? $0 : nil },
        isSkipped: habit.isSkipped)
    }
  }

  /// Watch mutations use these ids as database identities. They must survive
  /// byte-for-byte; accepting and shortening a malformed value could fabricate
  /// a different entity on the wrist.
  private static func requireCanonicalUUID(_ value: String, field: String) throws {
    guard LorvexWatchWire.isCanonicalUUID(value) else {
      throw WatchReplicaSnapshotProjectionError.invalidSemanticField(field)
    }
  }

  /// A same-day `HH:mm` time whose end follows its start, or `nil`. A time
  /// that ends at midnight ends at `24:00`.
  static func clockPair(_ start: String?, _ end: String?) -> (start: String, end: String)? {
    guard let start, let end, start.utf8.count == 5, end.utf8.count == 5,
      let startMinutes = lorvexMinutesSinceMidnight(start),
      let endMinutes = lorvexEndMinutesSinceMidnight(end), endMinutes > startMinutes
    else { return nil }
    return (start, end)
  }

  /// Semantic date fields are routing/freshness inputs, not display strings.
  /// Validate the exact canonical shape and preserve the original bytes.
  private static func requireCanonicalDate(_ value: String, field: String) throws {
    guard let date = LorvexDateFormatters.ymdUTC.date(from: value),
      LorvexDateFormatters.ymdUTC.string(from: date) == value
    else {
      throw WatchReplicaSnapshotProjectionError.invalidSemanticField(field)
    }
  }

  /// The phone projector emits the second-precision UTC ISO-8601 shape. A
  /// merely parseable alternative is not the wire contract: preserve that
  /// canonical value exactly so freshness ordering has one representation.
  private static func requireCanonicalTimestamp(_ value: String, field: String) throws {
    guard let date = LorvexDateFormatters.iso8601.date(from: value),
      LorvexDateFormatters.iso8601.string(from: date) == value
    else {
      throw WatchReplicaSnapshotProjectionError.invalidSemanticField(field)
    }
  }

  /// Truncate on extended-grapheme boundaries and reserve the final three bytes
  /// for an ellipsis, so every bounded value remains valid Unicode.
  private static func bounded(_ value: String, maximumUTF8Bytes: Int) -> String {
    guard value.utf8.count > maximumUTF8Bytes else { return value }
    let suffix = "…"
    let contentBudget = max(0, maximumUTF8Bytes - suffix.utf8.count)
    var result = ""
    var byteCount = 0
    for character in value {
      let fragment = String(character)
      let fragmentBytes = fragment.utf8.count
      guard byteCount + fragmentBytes <= contentBudget else { break }
      result.append(character)
      byteCount += fragmentBytes
    }
    return result + suffix
  }
}

/// Projects the shared widget value into a bounded Watch replica and binds it
/// to the exact database instance that produced it before transport. The same
/// core instance backs the mobile store and resolves the workspace identity, so
/// a replica cannot pair one store's snapshot with another store's fence.
public struct WatchSnapshotReplicaMirror: Sendable {
  private static let log = Logger(
    subsystem: "com.lorvex.mobile", category: "watch-snapshot")

  private let commandService: any LorvexWatchCommandServicing
  private let publisher: any WatchReplicaPublishing

  public init(
    commandService: any LorvexWatchCommandServicing,
    publisher: any WatchReplicaPublishing
  ) {
    self.commandService = commandService
    self.publisher = publisher
  }

  @MainActor
  public func publish(snapshot: WidgetSnapshot) async {
    do {
      let envelope = try await Self.envelope(for: snapshot, commandService: commandService)
      await publisher.publish(replicaEnvelope: envelope)
    } catch {
      Self.log.error(
        "Watch replica envelope creation failed; replica not sent: \(String(describing: error), privacy: .public)"
      )
    }
  }

  static func envelope(
    for snapshot: WidgetSnapshot, commandService: any LorvexWatchCommandServicing
  ) async throws -> LorvexWatchReplicaEnvelope {
    let snapshotData = try WatchReplicaSnapshotProjector().encodedSnapshot(from: snapshot)
    let workspaceInstanceID = try await commandService.currentWatchWorkspaceInstanceID()
    // The ledger canonicalizes the id to lowercase while the snapshot carries
    // the stored spelling (an uppercase UUID string), so compare canonical forms.
    guard workspaceInstanceID == snapshot.workspaceInstanceID.lowercased() else {
      throw WatchReplicaSnapshotProjectionError.invalidSemanticField(
        "workspace_instance_id")
    }
    return try LorvexWatchReplicaEnvelope(
      workspaceInstanceID: workspaceInstanceID,
      snapshotData: snapshotData)
  }
}

extension MobileStore {
  /// Answer from the same locally committed, Focus-filtered snapshot that widgets
  /// publish. Never substitute a transport cache from an earlier day or workspace.
  func watchReplicaReply(commandService: any LorvexWatchCommandServicing) async throws -> Data {
    let snapshot = try await publishWidgetSnapshot()
    return try await WatchSnapshotReplicaMirror.envelope(
      for: snapshot, commandService: commandService
    ).wireData()
  }
}

#if canImport(WatchConnectivity)
  import WidgetKit

  /// Triggers a WidgetKit timeline reload for the watch complication after a
  /// mutation-driven snapshot update.
  public protocol WatchComplicationReloading: Sendable {
    func reloadTimelines()
  }

  /// Reloads the watch complication timeline via `WidgetCenter`.
  public struct WidgetCenterComplicationReloader: WatchComplicationReloading {
    public init() {}

    public func reloadTimelines() {
      WidgetCenter.shared.reloadTimelines(
        ofKind: LorvexProductMetadata.watchComplicationKind
      )
    }
  }
#endif
