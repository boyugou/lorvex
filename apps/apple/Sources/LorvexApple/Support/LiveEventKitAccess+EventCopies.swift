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
    let nearby = markedEventIDs(
      from: export.startDate.addingTimeInterval(-day), to: export.startDate.addingTimeInterval(day))
    guard !nearby.contains(lorvexEventID) else { return }
    _ = try await save(
      export, lorvexEventID: lorvexEventID, into: nil, target: target, span: .thisEvent)
  }

  func copiedLorvexEventIDs(
    near days: [String: [String]], searchedEverywhere: Set<String>
  ) async -> Set<String> {
    guard isReadAuthorized() else { return [] }
    // A search near a day costs little; one over the coming years reads every
    // occurrence of every repeating event, so it runs at most once.
    var idsByDay: [String: Set<String>] = [:]
    for (id, labels) in days {
      for label in labels { idsByDay[label, default: []].insert(id) }
    }
    let day: TimeInterval = 24 * 3600
    var found: Set<String> = []
    for (label, ids) in idsByDay where !ids.isSubset(of: found) {
      guard let center = LorvexDateFormatters.ymdUTC.date(from: label) else { continue }
      found.formUnion(
        markedEventIDs(
          from: center.addingTimeInterval(-2 * day), to: center.addingTimeInterval(2 * day)))
    }
    if !searchedEverywhere.isSubset(of: found) {
      let now = Date()
      found.formUnion(
        markedEventIDs(from: now.addingTimeInterval(-90 * day), to: now.addingTimeInterval(1350 * day)))
    }
    return found.intersection(Set(days.keys).union(searchedEverywhere))
  }

  /// The Lorvex events whose copies have an occurrence between two instants.
  private func markedEventIDs(from start: Date, to end: Date) -> Set<String> {
    let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
    var ids: Set<String> = []
    for event in store.events(matching: predicate) {
      guard let notes = event.notes, notes.contains(lorvexCalendarEventPrefix) else { continue }
      for line in notes.split(whereSeparator: \.isNewline) where line.hasPrefix(lorvexCalendarEventPrefix) {
        ids.insert(String(line.dropFirst(lorvexCalendarEventPrefix.count)))
      }
    }
    return ids
  }
}
