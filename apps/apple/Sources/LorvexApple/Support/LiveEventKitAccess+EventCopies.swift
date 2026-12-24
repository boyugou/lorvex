@preconcurrency import EventKit
import Foundation
import LorvexCore

extension LiveEventKitAccess {
  func createLorvexEvent(
    _ export: CalendarEventExport, lorvexEventID: String, target: EventKitWriteTarget
  ) async throws {
    guard try await requestAccess() else { throw EventKitAccessError.writeAccessDenied }
    // An edit in the window may have written the copy since the caller looked.
    let day: TimeInterval = 24 * 3600
    let nearby = markedEvents(
      from: export.startDate.addingTimeInterval(-day), to: export.startDate.addingTimeInterval(day))
    guard nearby[lorvexEventID] == nil else { return }
    _ = try await save(
      export, lorvexEventID: lorvexEventID, into: nil, target: target, span: .thisEvent)
  }

  func copiedLorvexEvents(
    near days: [String: [String]], searchedEverywhere: Set<String>
  ) async -> [String: String] {
    guard isReadAuthorized() else { return [:] }
    // A search near a day costs little; one over several years reads every
    // occurrence of every repeating event, so each runs at most once.
    var idsByDay: [String: Set<String>] = [:]
    for (id, labels) in days {
      for label in labels { idsByDay[label, default: []].insert(id) }
    }
    let day: TimeInterval = 24 * 3600
    let asked = Set(days.keys).union(searchedEverywhere)
    var found: [String: String] = [:]
    func search(from start: Date, to end: Date) {
      for (id, events) in markedEvents(from: start, to: end) where asked.contains(id) && found[id] == nil {
        found[id] = events.first.map { Self.ymdString(from: $0.startDate) }
      }
    }
    for (label, ids) in idsByDay where !ids.allSatisfy({ found[$0] != nil }) {
      guard let center = LorvexDateFormatters.ymdUTC.date(from: label) else { continue }
      search(from: center.addingTimeInterval(-2 * day), to: center.addingTimeInterval(2 * day))
    }
    let now = Date()
    // EventKit reads at most four years at a time.
    for (from, to) in [(-90.0, Self.daysAhead), (-1440.0, -90.0)]
    where !searchedEverywhere.allSatisfy({ found[$0] != nil }) {
      search(from: now.addingTimeInterval(from * day), to: now.addingTimeInterval(to * day))
    }
    return found
  }

  /// How far ahead a copy is looked for.
  private static let daysAhead = 1350.0

  func lorvexEvents(
    _ lorvexEventIDs: Set<String>, copiedOnOrAfter day: String
  ) async -> Set<String> {
    guard isReadAuthorized(), let start = LorvexDateFormatters.ymdUTC.date(from: day) else { return [] }
    let end = Date().addingTimeInterval(Self.daysAhead * 24 * 3600)
    return lorvexEventIDs.intersection(markedEvents(from: start, to: end).keys)
  }

  func missingOccurrences(of lorvexEventID: String, on days: [String]) async -> [String] {
    guard isReadAuthorized() else { return [] }
    return days.filter { day in
      guard let date = LorvexDateFormatters.ymdUTC.date(from: day) else { return false }
      return resolveLorvexOccurrence(
        lorvexID: lorvexEventID, occurrenceDate: date, occurrenceDay: day) == nil
    }
  }

  func rewriteLorvexEvent(
    _ export: CalendarEventExport, notesPatch: EventKitNotesPatch, lorvexEventID: String,
    dayHints: [String]
  ) async throws -> Bool {
    guard try await requestAccess() else { throw EventKitAccessError.writeAccessDenied }
    guard let found = resolveLorvexEvent(key: nil, lorvexID: lorvexEventID, dayHints: dayHints)
    else { return false }
    let old = seriesMaster(for: found)
    guard !old.hasAttendees else { return false }
    var export = export
    if notesPatch == .preserve {
      export.notes = Self.userNotes(fromMarkedNotes: old.notes, lorvexID: lorvexEventID)
    }
    let new = store.makeEvent()
    try fill(new, with: export, lorvexEventID: lorvexEventID)
    new.calendar = old.calendar
    new.alarms = old.alarms?.compactMap { $0.copy() as? EKAlarm }
    new.url = old.url
    if old.availability != .notSupported { new.availability = old.availability }
    if new.location == old.location {
      new.structuredLocation = old.structuredLocation?.copy() as? EKStructuredLocation
    }
    do {
      try store.save(new, span: .futureEvents, commit: false)
      try store.remove(old, span: .futureEvents, commit: false)
      try store.commit()
    } catch {
      store.reset()
      throw error
    }
    return true
  }

  func removeExtraLorvexEvents(_ writes: [String: EventCopyWrite]) async throws {
    guard try await requestAccess() else { throw EventKitAccessError.writeAccessDenied }
    let day: TimeInterval = 24 * 3600
    for (id, write) in writes {
      guard let center = LorvexDateFormatters.ymdUTC.date(from: write.day) else { continue }
      let events =
        markedEvents(
          from: center.addingTimeInterval(-2 * day), to: center.addingTimeInterval(2 * day))[id] ?? []
      let series = Dictionary(events.map { ($0.calendarItemIdentifier, seriesMaster(for: $0)) }) { first, _ in first }
      let copies = series.map { identifier, event in
        WrittenCopy(
          identifier: identifier, sharedIdentifier: event.calendarItemExternalIdentifier ?? "",
          calendar: event.calendar?.calendarIdentifier, start: event.startDate,
          created: event.creationDate)
      }
      for identifier in Self.extraCopies(copies, of: write) {
        if let event = series[identifier] { try removeWholeSeries(event) }
      }
    }
  }

  /// One copy of a Lorvex event as the calendar holds it.
  struct WrittenCopy: Equatable {
    /// The identifier on this device.
    let identifier: String
    /// The identifier every device of the calendar account sees.
    let sharedIdentifier: String
    let calendar: String?
    let start: Date?
    let created: Date?
  }

  /// The identifiers of the copies to delete because another device wrote them
  /// at the same time as `write`. A copy a person made of the event, or one that
  /// was there before, is older, elsewhere or at another time.
  static func extraCopies(_ copies: [WrittenCopy], of write: EventCopyWrite) -> [String] {
    let since = write.date.addingTimeInterval(-600)
    let recent = copies.filter { copy in copy.created.map { $0 >= since } ?? false }
    let kept = recent.min { $0.sharedIdentifier < $1.sharedIdentifier }
    return recent.filter { copy in
      copy.sharedIdentifier != kept?.sharedIdentifier && copy.calendar == kept?.calendar
        && copy.start == kept?.start
    }.map(\.identifier)
  }

  /// The occurrences of the copies between two instants, by Lorvex event.
  private func markedEvents(from start: Date, to end: Date) -> [String: [EKEvent]] {
    let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
    var events: [String: [EKEvent]] = [:]
    for event in store.events(matching: predicate) {
      guard let notes = event.notes, notes.contains(lorvexCalendarEventPrefix) else { continue }
      for line in notes.split(whereSeparator: \.isNewline) where line.hasPrefix(lorvexCalendarEventPrefix) {
        events[String(line.dropFirst(lorvexCalendarEventPrefix.count)), default: []].append(event)
      }
    }
    return events
  }
}
