import Foundation
import GRDB
import LorvexDomain
import LorvexRuntime
import LorvexStore
import LorvexSync
import LorvexWorkflow

/// The device-local record of the copies the Mac app keeps in the system
/// calendar, and its comparison with the stored events.
///
/// The app writes a copy itself when a person edits an event in its window.
/// Every other change, by the assistant, a shortcut or another device, reaches
/// the database only. The record says what each copy was last known to say, so
/// the app can find those changes and carry them over.
extension SwiftLorvexCoreService {
  /// How long after its last day an event's copy is still kept up to date.
  static let eventCopyPastDays = 30

  /// The copies that no longer match the stored events.
  ///
  /// The first call records the events as they are and returns nothing: what
  /// the calendar held before that is unknown, and a person may have edited it
  /// there on purpose.
  public func eventCopyPlan() throws -> EventCopyPlan {
    guard let comparison = try read({ db in try Self.compareEventCopies(db) }) else {
      try withLocalMaintenanceWrite { db in
        try Self.writeEventCopies(db, Self.storedEventCopies(db).mapValues(\.record))
      }
      return EventCopyPlan()
    }
    if !comparison.settled.isEmpty || !comparison.forgotten.isEmpty {
      try recordEventCopies(comparison.settled, forgetting: comparison.forgotten)
    }
    return comparison.plan
  }

  /// Records what copies now say, and drops the records of `forgotten` events.
  /// Does nothing while there is no record.
  public func recordEventCopies(
    _ records: [String: EventCopyRecord], forgetting forgotten: Set<String> = []
  ) throws {
    try withLocalMaintenanceWrite { db in
      guard var recorded = try Self.readEventCopies(db) else { return }
      for id in forgotten { recorded[id] = nil }
      recorded.merge(records) { _, new in new }
      try Self.writeEventCopies(db, recorded)
    }
  }

  /// Records that the copies of `eventIDs` match the stored events, after the
  /// app wrote them itself and removed `skippedDay` from them. Does nothing
  /// while there is no record.
  ///
  /// Writing a copy does not give it back a day it left out before, so the
  /// record keeps those days: the next pass finds the ones that returned.
  public func settleEventCopies(_ eventIDs: Set<String>, skipping skippedDay: String? = nil) throws {
    try withLocalMaintenanceWrite { db in
      guard var recorded = try Self.readEventCopies(db) else { return }
      let rows = try eventIDs.compactMap { try CalendarTimelineQueries.getCalendarEvent(db, id: $0) }
      let stored = try Self.eventCopies(db, of: rows, cutoff: Self.eventCopyCutoff(db))
      for id in eventIDs {
        let old = recorded[id]
        recorded[id] = stored[id].map { copy in
          var record = copy.record
          if let old { record.skippedDays = Set(old.skippedDays + [skippedDay].compactMap { $0 }).sorted() }
          record.presence = .present
          return record
        }
      }
      try Self.writeEventCopies(db, recorded)
    }
  }

  /// Drops the whole record, so that the next ``eventCopyPlan()`` starts over
  /// from the events as they are then.
  public func forgetEventCopies() throws {
    try withLocalMaintenanceWrite { db in
      try db.execute(
        sql: "DELETE FROM device_state WHERE key = ?1", arguments: [PreferenceKeys.devEventCopies])
    }
  }
}

extension SwiftLorvexCoreService {
  /// One stored event in the form its copy takes.
  private struct StoredEventCopy {
    let row: CalendarEventRow
    let event: CalendarTimelineEvent
    let record: EventCopyRecord
    let allSkippedDays: [String]
  }

  private struct EventCopyComparison {
    var plan = EventCopyPlan()
    /// Records to adopt without touching the calendar.
    var settled: [String: EventCopyRecord] = [:]
    var forgotten: Set<String> = []
  }

  /// Compares the record with the stored events, or returns nil when there is
  /// no record to compare with.
  private static func compareEventCopies(_ db: Database) throws -> EventCopyComparison? {
    guard let recorded = try readEventCopies(db) else { return nil }
    let cutoff = try eventCopyCutoff(db)
    var stored = try storedEventCopies(db)
    let current = Set(stored.keys)
    let deviceID = try SyncCheckpoints.get(db, key: SyncCheckpoints.keyDeviceId) ?? ""
    let ownSuffixes = Set(
      HlcSurface.allSurfaces.map { DeviceIdentity.deviceIdToHlcSuffix(deviceID, surface: $0) })

    var comparison = EventCopyComparison()
    comparison.plan.firstDay = cutoff
    comparison.plan.turn =
      Int(DeviceIdentity.deviceIdToHlcSuffix(deviceID, surface: .app).prefix(2), radix: 16)
      .map { $0 % EventCopyPlan.turnCount } ?? 0

    // An event that left the dates the record covers, or that is gone.
    let outside = recorded.keys.filter { !current.contains($0) }
    let outsideRows = try outside.compactMap {
      try CalendarTimelineQueries.getCalendarEvent(db, id: $0)
    }
    stored.merge(try eventCopies(db, of: outsideRows, cutoff: cutoff)) { inside, _ in inside }

    for id in outside where stored[id] == nil {
      guard let old = recorded[id] else { continue }
      switch try eventCopyFate(db, id: id) {
      case .undecided: break
      case .unknown: comparison.forgotten.insert(id)
      case .deleted where old.presence == .absent: comparison.forgotten.insert(id)
      case .deleted:
        comparison.plan.changes.append(
          EventCopyChange(eventID: id, event: nil, record: old, previous: old))
      }
    }

    func isWrittenHere(_ row: CalendarEventRow) -> Bool {
      (try? Hlc.parse(row.version)).map { ownSuffixes.contains($0.deviceSuffix) } ?? false
    }
    for (id, copy) in stored {
      let isFromThisDevice = isWrittenHere(copy.row)
      if var old = recorded[id] {
        // Skipped days leave the record with the dates it covers.
        old.skippedDays.removeAll { $0 < cutoff }
        if !old.differs(from: copy.record) {
          if !current.contains(id) { comparison.forgotten.insert(id) }
        } else if old.presence == .absent {
          var record = copy.record
          record.presence = .absent
          comparison.settled[id] = record
        } else {
          let returnedDays = try Self.returnedDays(of: copy, since: old)
          comparison.plan.changes.append(
            EventCopyChange(
              eventID: id, event: copy.event, record: copy.record, previous: old,
              isFromThisDevice: isFromThisDevice, allSkippedDays: copy.allSkippedDays,
              returnedDays: returnedDays,
              wasReturnedHere: try returnedDays.contains { day in
                isWrittenHere(try decision(db, on: day, of: copy.row) ?? copy.row)
              }))
        }
        continue
      }
      let splitFromID = try splitOrigin(db, of: copy.row)
      // An older event that came from another device now is known by its change.
      let isOlder = copy.row.createdAt.prefix(10) < cutoff
      if isFromThisDevice || splitFromID != nil || (isOlder && copy.row.updatedAt.prefix(10) >= cutoff) {
        comparison.plan.changes.append(
          EventCopyChange(
            eventID: id, event: copy.event, record: copy.record, previous: nil,
            splitFromID: splitFromID, isFromThisDevice: isFromThisDevice,
            isOlderThanTheRecord: isOlder, allSkippedDays: copy.allSkippedDays))
      } else {
        comparison.settled[id] = copy.record
      }
    }
    comparison.plan.changes.sort { $0.eventID < $1.eventID }
    return comparison
  }

  /// The days `old` left out and on which the event takes place now.
  private static func returnedDays(
    of copy: StoredEventCopy, since old: EventCopyRecord
  ) throws -> [String] {
    guard let rule = copy.event.recurrenceRule else { return [] }
    return try Set(old.skippedDays).subtracting(copy.record.skippedDays).filter { day in
      try CalendarRecurrence.recursOnDate(
        recurrenceJson: rule, baseDateYmd: copy.event.startDate, targetDateYmd: day)
    }.sorted()
  }

  /// What the person decided about the occurrence of `series` on `day`.
  private static func decision(
    _ db: Database, on day: String, of series: CalendarEventRow
  ) throws -> CalendarEventRow? {
    guard let generation = series.recurrenceGeneration else { return nil }
    return try CalendarTimelineQueries.getStoredCalendarEvent(
      db,
      id: CalendarOccurrenceDecisionID.make(
        seriesId: series.id, recurrenceGeneration: generation, recurrenceInstanceDate: day))
  }

  private enum EventCopyFate {
    case deleted
    /// The event is not here and nothing says it was deleted: another database.
    case unknown
    /// The event is here, and what decides whether it shows has not arrived.
    case undecided
  }

  /// What became of a recorded event that no calendar shows any more.
  private static func eventCopyFate(_ db: Database, id: String) throws -> EventCopyFate {
    func isDeleted(_ id: String) throws -> Bool {
      try Tombstone.isTombstoned(db, entityType: EntityName.calendarEvent, entityId: id)
    }
    guard let row = try CalendarTimelineQueries.getStoredCalendarEvent(db, id: id) else {
      return try isDeleted(id) ? .deleted : .unknown
    }
    if let seriesID = row.seriesId {
      let hasSeries = try CalendarTimelineQueries.getStoredCalendarEvent(db, id: seriesID) != nil
      return try hasSeries || isDeleted(seriesID) ? .deleted : .undecided
    }
    // A later part whose start has not arrived has no ownership yet. One that
    // was deleted has an inactive one, and an earlier part a later one took
    // over entirely has no day left.
    let ownership = try CalendarTimelineQueries.getCalendarSeriesOwnership(db, eventId: id)
    return ownership == nil ? .undecided : .deleted
  }

  /// The repeating event `row` was split from, or nil for any other event.
  private static func splitOrigin(_ db: Database, of row: CalendarEventRow) throws -> String? {
    if let seriesID = row.seriesId { return seriesID }
    guard row.seriesCutoverId != nil,
      let ownership = try CalendarTimelineQueries.getCalendarSeriesOwnership(db, eventId: row.id),
      let start = ownership.lowerBoundCutoverDate
    else { return nil }
    return try String.fetchOne(
      db,
      sql: """
        SELECT id FROM calendar_series_cutovers
        WHERE lineage_root_id = ? AND cutover_date < ?
        ORDER BY cutover_date DESC LIMIT 1
        """,
      arguments: [ownership.lineageRootId, start]) ?? ownership.lineageRootId
  }

  // MARK: - Reading the events

  private static func eventCopyCutoff(_ db: Database) throws -> String {
    let today = try WorkflowTimezone.todayYmdForConn(db)
    return LorvexDateFormatters.ymdUTCAddingDays(today, days: -eventCopyPastDays) ?? today
  }

  /// Every event with a day on or after the cutoff.
  private static func storedEventCopies(_ db: Database) throws -> [String: StoredEventCopy] {
    let cutoff = try eventCopyCutoff(db)
    let rows = try CalendarTimelineQueries.listCalendarEvents(
      db, from: cutoff, to: "9999-12-31", limit: 100_000, offset: 0)
    return try eventCopies(db, of: rows, cutoff: cutoff)
  }

  /// `rows` in the form their copies take. Leaves out an earlier part whose
  /// days a later part took over entirely.
  private static func eventCopies(
    _ db: Database, of rows: [CalendarEventRow], cutoff: String
  ) throws -> [String: StoredEventCopy] {
    let series = rows.filter { $0.seriesId == nil && $0.recurrence != nil }
    let decisions = try CalendarTimelineQueries.listActiveCalendarOccurrenceDecisions(
      db, seriesIds: series.map(\.id))
    let ownerships = try CalendarTimelineQueries.getCalendarSeriesOwnerships(db, baseEvents: series)
    var copies: [String: StoredEventCopy] = [:]
    for row in rows {
      var event = SwiftLorvexCalendarDeserializers.event(row)
      var skippedDays: [String] = []
      if row.seriesId == nil, row.recurrence != nil {
        let ownership = ownerships[row.id]
        if let next = ownership?.nextCutoverDate, next <= row.startDate.asString { continue }
        event.recurrenceRule = try effectiveExternalCalendarRecurrence(row: row, ownership: ownership)
        skippedDays = (decisions[row.id] ?? [])
          .filter { $0.occurrenceState == .cancelled || $0.occurrenceState == .replacement }
          .compactMap(\.recurrenceInstanceDate)
          .sorted()
      }
      copies[row.id] = StoredEventCopy(
        row: row, event: event,
        record: EventCopyRecord(
          content: try eventCopyDigest([
            event.title, event.startDate, event.startTime, event.endDate, event.endTime,
            event.allDay ? "all-day" : nil, event.location, event.timezone, event.recurrenceRule,
          ]),
          notes: try eventCopyDigest([event.notes]),
          day: event.startDate, skippedDays: skippedDays.filter { $0 >= cutoff }),
        allSkippedDays: skippedDays)
    }
    return copies
  }

  private static func eventCopyDigest(_ fields: [String?]) throws -> String {
    String(Sha256Checksum.hexDigest(try JSONEncoder().encode(fields)).prefix(16))
  }

  // MARK: - The record

  /// The recorded copies, or nil when there is no readable record.
  private static func readEventCopies(_ db: Database) throws -> [String: EventCopyRecord]? {
    guard
      let raw = try String.fetchOne(
        db, sql: "SELECT value FROM device_state WHERE key = ?1",
        arguments: [PreferenceKeys.devEventCopies])
    else { return nil }
    return try? JSONDecoder().decode([String: EventCopyRecord].self, from: Data(raw.utf8))
  }

  private static func writeEventCopies(
    _ db: Database, _ records: [String: EventCopyRecord]
  ) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    try db.execute(
      sql: """
        INSERT INTO device_state (key, value) VALUES (?1, ?2) \
        ON CONFLICT(key) DO UPDATE SET value = excluded.value
        """,
      arguments: [
        PreferenceKeys.devEventCopies, String(decoding: try encoder.encode(records), as: UTF8.self),
      ])
  }
}
