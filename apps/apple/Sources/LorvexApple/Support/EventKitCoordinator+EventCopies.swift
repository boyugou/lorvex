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

/// A copy that was written: near which day, and when.
struct EventCopyWrite: Sendable, Equatable {
  let day: String
  let date: Date
}

/// Brings the copies in the system calendar in line with the stored events
/// after a change the app's own window did not make.
extension EventKitCoordinator {
  /// The time between two devices' turns to write a new copy after a change
  /// made on another one. It covers how long the calendar account takes to
  /// carry a copy from one Mac to another.
  static let turnLength: TimeInterval = 45

  /// Records that the copies of `eventIDs` match the stored events, and that
  /// `skippedDay` was removed from them. A failure is harmless: the next pass
  /// writes the same copies again.
  func settleEventCopies(_ eventIDs: Set<String>, skipping skippedDay: String? = nil) {
    try? provider.settleEventCopies(eventIDs, skipping: skippedDay)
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
  /// them. The devices take turns for those, and for writing a series anew
  /// after a day came back.
  func catchUpEventCopies(now: Date = Date()) async -> EventCopyCatchUpReport {
    var report = await bringCopiesUpToDate(now: now)
    if !writtenInTurn.isEmpty {
      report.retryAfter = min(report.retryAfter ?? Self.turnLength, Self.turnLength)
    }
    return report
  }

  private func bringCopiesUpToDate(now: Date) async -> EventCopyCatchUpReport {
    var report = EventCopyCatchUpReport()
    do {
      guard await isEnabled() else {
        try provider.forgetEventCopies()
        return report
      }
      guard access.isReadAuthorized() else { return report }
      if !writtenInTurn.isEmpty {
        let written = writtenInTurn
        writtenInTurn = written.filter {
          now.timeIntervalSince($0.value.date) < 4 * Self.turnLength
        }
        // An extra copy that stays must not keep the other copies from
        // following their events.
        do {
          try await access.removeExtraLorvexEvents(written)
        } catch {
          report.error = error
        }
      }
      let plan = try provider.eventCopyPlan()
      turnsFirstSeen = turnsFirstSeen.filter { id, _ in
        plan.changes.contains { $0.eventID == id }
      }
      guard !plan.changes.isEmpty else { return report }
      var pass = EventCopyPass(copied: await copiedEvents(of: plan.changes))
      pass.report = report
      let arrived = Set(
        plan.changes.filter { $0.isOlderThanTheRecord && !$0.isFromThisDevice }.map(\.eventID)
      ).intersection(pass.copied.keys)
      if !arrived.isEmpty {
        pass.current = await access.lorvexEvents(arrived, copiedOnOrAfter: plan.firstDay)
      }
      // New copies first: a series gives up a day only once the part that
      // replaces it is in the calendar.
      for change in Self.originsFirst(plan.changes.filter { $0.event != nil && $0.previous == nil }) {
        await addCopy(change, turn: plan.turn, now: now, pass: &pass)
      }
      for change in plan.changes where change.event != nil && change.previous != nil {
        await updateCopy(change, turn: plan.turn, now: now, pass: &pass)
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
    /// The events that have a copy, each with a day on which it was found.
    var copied: [String: String]
    /// Older events from another device whose copy has a day the record covers.
    var current: Set<String> = []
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

    mutating func wait(_ time: TimeInterval) {
      report.retryAfter = min(report.retryAfter ?? time, time)
    }

    /// Leaves a new event for a later pass, and its series as it is until then.
    mutating func hold(_ change: EventCopyChange) {
      unwritten.insert(change.eventID)
      if let origin = change.splitFromID { held.insert(origin) }
    }
  }

  /// The events among `changes`, and the series they were split from, that have
  /// a copy.
  private func copiedEvents(of changes: [EventCopyChange]) async -> [String: String] {
    var days: [String: [String]] = [:]
    var searchedEverywhere: Set<String> = []
    for change in changes {
      days[change.eventID, default: []] += [change.previous?.day, change.record.day].compactMap { $0 }
      // The copy of a new event can only be where the event is.
      if change.previous != nil || change.isOlderThanTheRecord {
        searchedEverywhere.insert(change.eventID)
      }
      if let origin = change.splitFromID {
        // The occurrence before the split is near it; the series may be older.
        days[origin, default: []].append(change.record.day)
        searchedEverywhere.insert(origin)
      }
    }
    return await access.copiedLorvexEvents(near: days, searchedEverywhere: searchedEverywhere)
  }

  /// How long this device still leaves `change`, made on another one, to the
  /// devices before it, or nil once it is its turn. The first turn waits too:
  /// the device that made the change writes the copy at once.
  private func timeUntilTurn(
    _ turn: Int, for change: EventCopyChange, now: Date
  ) -> TimeInterval? {
    let firstSeen = turnsFirstSeen[change.eventID] ?? now
    turnsFirstSeen[change.eventID] = firstSeen
    let time = Double(turn + 1) * Self.turnLength - now.timeIntervalSince(firstSeen)
    return time > 0 ? time : nil
  }

  private func addCopy(
    _ change: EventCopyChange, turn: Int, now: Date, pass: inout EventCopyPass
  ) async {
    guard let event = change.event else { return }
    let foundDay = pass.copied[change.eventID]
    // The copy another Mac wrote is that Mac's to keep up to date, and a person
    // may have edited it, unless it is still where the event was before it left
    // the record.
    if foundDay != nil, !change.isFromThisDevice,
      !change.isOlderThanTheRecord || pass.current.contains(change.eventID)
    {
      return pass.settle(change, .present)
    }
    if foundDay == nil {
      if let origin = change.splitFromID {
        if pass.unwritten.contains(origin) { return pass.hold(change) }
        guard pass.copied[origin] != nil else { return pass.settle(change, .absent) }
        if !change.isFromThisDevice, let time = timeUntilTurn(turn, for: change, now: now) {
          pass.hold(change)
          return pass.wait(time)
        }
      } else if !change.isFromThisDevice {
        return pass.settle(change, .absent)
      }
    }
    guard let export = CalendarEventExport(event: event, notes: event.notes) else {
      return pass.settle(change, .absent)
    }
    do {
      if let foundDay {
        try await update(
          change.eventID, with: export,
          notes: change.isOlderThanTheRecord ? .preserve : .replace(export.notes),
          near: [foundDay, change.record.day])
      } else {
        try await access.createLorvexEvent(
          export, lorvexEventID: change.eventID,
          target: await target(besides: change.splitFromID, near: change.record.day))
        if !change.isFromThisDevice {
          writtenInTurn[change.eventID] = EventCopyWrite(day: change.record.day, date: now)
        }
      }
      try await skipDays(change.allSkippedDays, of: event, id: change.eventID)
      pass.copied[change.eventID] = change.record.day
      pass.settle(change, .present)
      pass.report.written += 1
    } catch {
      pass.hold(change)
      pass.report.error = error
    }
  }

  private func updateCopy(
    _ change: EventCopyChange, turn: Int, now: Date, pass: inout EventCopyPass
  ) async {
    guard let event = change.event, let previous = change.previous,
      !pass.held.contains(change.eventID)
    else { return }
    guard let foundDay = pass.copied[change.eventID],
      let export = CalendarEventExport(event: event, notes: event.notes)
    else { return pass.settle(change, .absent) }
    let days = [foundDay, previous.day]
    let notes: EventKitNotesPatch =
      change.record.notes == previous.notes ? .preserve : .replace(export.notes)
    do {
      // Another Mac may have given the days back already.
      let missing =
        change.returnedDays.isEmpty
        ? [] : await access.missingOccurrences(of: change.eventID, on: change.returnedDays)
      let time =
        missing.isEmpty || change.wasReturnedHere ? nil : timeUntilTurn(turn, for: change, now: now)
      if !missing.isEmpty, time == nil,
        try await access.rewriteLorvexEvent(
          export, notesPatch: notes, lorvexEventID: change.eventID, dayHints: days)
      {
        // The new copy leaves no day out yet. The record says so, in case the
        // pass stops before they are removed.
        var rewritten = change.record
        rewritten.skippedDays = []
        rewritten.presence = .present
        try provider.recordEventCopies([change.eventID: rewritten], forgetting: [])
        if !change.wasReturnedHere {
          writtenInTurn[change.eventID] = EventCopyWrite(day: change.record.day, date: now)
        }
        try await skipDays(change.allSkippedDays, of: event, id: change.eventID)
        pass.report.written += 1
        return pass.settle(change, .present)
      }
      if change.record.content != previous.content || change.record.notes != previous.notes {
        try await update(change.eventID, with: export, notes: notes, near: days)
        try await skipDays(change.record.skippedDays, of: event, id: change.eventID)
        pass.report.written += 1
      } else {
        let newlySkipped = Set(change.record.skippedDays).subtracting(previous.skippedDays)
        try await skipDays(newlySkipped.sorted(), of: event, id: change.eventID)
        if !newlySkipped.isEmpty { pass.report.written += 1 }
      }
      pass.settle(change, .present)
      if let time {
        // The copy still leaves these days out, so the next pass returns to them.
        pass.records[change.eventID]?.skippedDays = (change.record.skippedDays + missing).sorted()
        pass.wait(time)
      }
    } catch {
      pass.report.error = error
    }
  }

  private func removeCopy(_ change: EventCopyChange, pass: inout EventCopyPass) async {
    do {
      if let day = pass.copied[change.eventID] {
        try await access.deleteLorvexEvent(
          lorvexEventID: change.eventID, dayHints: [day, change.record.day])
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
