import Foundation
import LorvexCore

/// What one pass over the calendar's copies did.
struct EventCopyCatchUpReport: Sendable {
  var written = 0
  var removed = 0
  /// How long until a copy that waits for its turn can be written.
  var retryAfter: TimeInterval?
  var error: (any Error)?
}

/// Brings the copies in the system calendar in line with the stored events
/// after a change the app's own window did not make.
extension EventKitCoordinator {
  /// The time between two devices' turns to write the copy of a part split off
  /// on a third one. It covers how long the calendar account takes to carry a
  /// copy from one Mac to another.
  static let splitTurnLength: TimeInterval = 45

  /// Records that the copies of `eventIDs` match the stored events. A failure
  /// is harmless: the next pass writes the same copies again.
  func settleEventCopies(_ eventIDs: Set<String>) {
    try? provider.settleEventCopies(eventIDs)
  }

  /// Starts the record over, so that no event stored until now is written to
  /// the calendar as new.
  func forgetEventCopies() throws {
    try provider.forgetEventCopies()
  }

  /// Writes, moves and deletes the copies that no longer match.
  ///
  /// An event gets its first copy only when it was written on this Mac, so two
  /// Macs that share a calendar account do not each add one. A part split from
  /// a repeating event that has a copy is the exception: without a copy of its
  /// own, its days would vanish from the calendar once the series lets go of
  /// them. The devices take turns for those.
  func catchUpEventCopies(now: Date = Date()) async -> EventCopyCatchUpReport {
    var report = EventCopyCatchUpReport()
    do {
      guard await isEnabled() else {
        try provider.forgetEventCopies()
        return report
      }
      guard access.isReadAuthorized() else { return report }
      let plan = try provider.eventCopyPlan()
      splitsFirstSeen = splitsFirstSeen.filter { id, _ in
        plan.changes.contains { $0.eventID == id }
      }
      guard !plan.changes.isEmpty else { return report }
      var pass = EventCopyPass(copied: await copiedEvents(of: plan.changes))
      // New copies first: a series gives up a day only once the part that
      // replaces it is in the calendar.
      for change in Self.originsFirst(plan.changes.filter { $0.event != nil && $0.previous == nil }) {
        await addCopy(change, turn: plan.turn, now: now, pass: &pass)
      }
      for change in plan.changes where change.event != nil && change.previous != nil {
        await updateCopy(change, pass: &pass)
      }
      for change in plan.changes where change.event == nil {
        await removeCopy(change, pass: &pass)
      }
      try provider.recordEventCopies(pass.records, forgetting: pass.forgotten)
      return pass.report
    } catch {
      report.error = error
      return report
    }
  }

  /// `changes` with every part behind the one it was split from.
  private static func originsFirst(_ changes: [EventCopyChange]) -> [EventCopyChange] {
    var ordered: [EventCopyChange] = []
    var remaining = changes
    while !remaining.isEmpty {
      let ids = Set(remaining.map(\.eventID))
      let ready = remaining.filter { $0.splitFromID.map(ids.contains) != true }
      guard !ready.isEmpty else { return ordered + remaining }
      ordered += ready
      remaining.removeAll { $0.splitFromID.map(ids.contains) != true }
    }
    return ordered
  }

  private struct EventCopyPass {
    var copied: Set<String>
    /// New events whose copy failed or waits for its turn.
    var unwritten: Set<String> = []
    /// Series that keep their days until every part split from them is copied.
    var held: Set<String> = []
    var records: [String: EventCopyRecord] = [:]
    var forgotten: Set<String> = []
    var report = EventCopyCatchUpReport()

    mutating func settle(_ change: EventCopyChange, _ presence: EventCopyRecord.Presence) {
      var record = change.record
      record.presence = presence
      records[change.eventID] = record
    }

    /// Leaves a new event for a later pass, and its series as it is until then.
    mutating func hold(_ change: EventCopyChange) {
      unwritten.insert(change.eventID)
      if let origin = change.splitFromID { held.insert(origin) }
    }
  }

  /// The events among `changes`, and the series they were split from, that have
  /// a copy.
  private func copiedEvents(of changes: [EventCopyChange]) async -> Set<String> {
    var days: [String: [String]] = [:]
    var searchedEverywhere: Set<String> = []
    for change in changes {
      days[change.eventID, default: []] += [change.previous?.day, change.record.day].compactMap { $0 }
      // The copy of a new event can only be where the event is.
      if change.previous != nil { searchedEverywhere.insert(change.eventID) }
      if let origin = change.splitFromID {
        // The occurrence before the split is near it; the series may be older.
        days[origin, default: []].append(change.record.day)
        searchedEverywhere.insert(origin)
      }
    }
    return await access.copiedLorvexEventIDs(near: days, searchedEverywhere: searchedEverywhere)
  }

  private func addCopy(
    _ change: EventCopyChange, turn: Int, now: Date, pass: inout EventCopyPass
  ) async {
    guard let event = change.event else { return }
    let isCopied = pass.copied.contains(change.eventID)
    // The copy another Mac wrote is that Mac's to keep up to date.
    if isCopied, !change.isFromThisDevice { return pass.settle(change, .present) }
    if !isCopied, let origin = change.splitFromID {
      if pass.unwritten.contains(origin) { return pass.hold(change) }
      guard pass.copied.contains(origin) else { return pass.settle(change, .absent) }
      if !change.isFromThisDevice {
        let firstSeen = splitsFirstSeen[change.eventID] ?? now
        splitsFirstSeen[change.eventID] = firstSeen
        let wait = Double(turn) * Self.splitTurnLength - now.timeIntervalSince(firstSeen)
        if wait > 0 {
          pass.hold(change)
          pass.report.retryAfter = min(pass.report.retryAfter ?? wait, wait)
          return
        }
      }
    }
    guard let export = CalendarEventExport(event: event, notes: event.notes) else {
      return pass.settle(change, .absent)
    }
    do {
      if isCopied {
        try await update(change.eventID, with: export, notes: .replace(export.notes), near: [change.record.day])
      } else {
        try await access.createLorvexEvent(
          export, lorvexEventID: change.eventID,
          target: await target(besides: change.splitFromID, near: change.record.day))
      }
      try await skipDays(change.record.skippedDays, of: event, id: change.eventID)
      pass.copied.insert(change.eventID)
      pass.settle(change, .present)
      pass.report.written += 1
    } catch {
      pass.hold(change)
      pass.report.error = error
    }
  }

  private func updateCopy(_ change: EventCopyChange, pass: inout EventCopyPass) async {
    guard let event = change.event, let previous = change.previous,
      !pass.held.contains(change.eventID)
    else { return }
    let isWanted = previous.presence == .wanted
    guard isWanted || pass.copied.contains(change.eventID),
      let export = CalendarEventExport(event: event, notes: event.notes)
    else { return pass.settle(change, .absent) }
    do {
      let skipped = Set(change.record.skippedDays)
      let newlySkipped = skipped.subtracting(previous.skippedDays)
      if isWanted || !skipped.isSuperset(of: previous.skippedDays) {
        // EventKit has no way to give a series back a day it lost, so the copy
        // is written anew where it was.
        try await writeAgain(change, export: export)
        try await skipDays(change.record.skippedDays, of: event, id: change.eventID)
      } else if change.record.content != previous.content || change.record.notes != previous.notes {
        try await update(
          change.eventID, with: export,
          notes: change.record.notes == previous.notes ? .preserve : .replace(export.notes),
          near: [previous.day])
        try await skipDays(change.record.skippedDays, of: event, id: change.eventID)
      } else {
        try await skipDays(newlySkipped.sorted(), of: event, id: change.eventID)
      }
      pass.settle(change, .present)
      pass.report.written += 1
    } catch {
      pass.report.error = error
    }
  }

  private func removeCopy(_ change: EventCopyChange, pass: inout EventCopyPass) async {
    do {
      if pass.copied.contains(change.eventID) {
        try await access.deleteLorvexEvent(
          lorvexEventID: change.eventID, dayHints: [change.record.day])
        pass.report.removed += 1
      }
      pass.forgotten.insert(change.eventID)
    } catch {
      pass.report.error = error
    }
  }

  private func update(
    _ eventID: String, with export: CalendarEventExport, notes: EventKitNotesPatch, near days: [String]
  ) async throws {
    _ = try await access.upsertLorvexEvent(
      existingKey: nil, title: export.title, start: export.startDate, end: export.endDate,
      isAllDay: export.isAllDay, location: export.location, notesPatch: notes,
      recurrence: export.recurrence, lorvexEventID: eventID, target: .keepExisting,
      timeZone: export.timeZone, previousDays: days)
  }

  /// Deletes the copy and writes it again in the same calendar. The record
  /// says so in between: a pass that stops there would otherwise take the
  /// missing copy for one a person deleted.
  private func writeAgain(_ change: EventCopyChange, export: CalendarEventExport) async throws {
    let day = change.previous?.day ?? change.record.day
    let calendar = await target(besides: change.eventID, near: day)
    var wanted = change.record
    wanted.presence = .wanted
    try provider.recordEventCopies([change.eventID: wanted], forgetting: [])
    try await access.deleteLorvexEvent(
      lorvexEventID: change.eventID, dayHints: [day, change.record.day])
    try await access.createLorvexEvent(export, lorvexEventID: change.eventID, target: calendar)
  }

  /// The calendar that holds the copy of `eventID`, or the Lorvex calendar.
  private func target(besides eventID: String?, near day: String) async -> EventKitWriteTarget {
    guard let eventID,
      let id = await access.lorvexEventCalendarID(lorvexEventID: eventID, dayHint: day)
    else { return .lorvexDefault }
    return .calendar(id: id)
  }

  /// Removes the occurrences of `days` from the copy of a repeating event.
  private func skipDays(_ days: [String], of event: CalendarTimelineEvent, id: String) async throws {
    for day in days {
      var occurrence = event
      occurrence.startDate = day
      occurrence.endDate = nil
      occurrence.endTime = nil
      guard let start = CalendarEventExport(event: occurrence, notes: nil)?.startDate else { continue }
      try await access.removeLorvexEventOccurrence(
        lorvexEventID: id, occurrenceDate: start, occurrenceDay: day)
    }
  }
}
