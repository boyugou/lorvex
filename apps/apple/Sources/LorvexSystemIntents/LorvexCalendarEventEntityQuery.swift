import AppIntents
import Foundation
import LorvexCore

struct LorvexCalendarEventEntityQuery: EntityQuery, EntityStringQuery {
  func entities(for identifiers: [LorvexCalendarEventEntity.ID]) async throws
    -> [LorvexCalendarEventEntity]
  {
    let core = LorvexCoreRuntimeFactory.makeForAppIntent()
    return try await LorvexIntentFailure.rewording(core: core) {
      try await Self.entities(for: identifiers, core: core)
    }
  }

  func suggestedEntities() async throws -> [LorvexCalendarEventEntity] {
    let core = LorvexCoreRuntimeFactory.makeForAppIntent()
    return try await LorvexIntentFailure.rewording(core: core) {
      try await Self.suggestedEntities(core: core)
    }
  }

  func entities(matching string: String) async throws -> [LorvexCalendarEventEntity] {
    let core = LorvexCoreRuntimeFactory.makeForAppIntent()
    return try await LorvexIntentFailure.rewording(core: core) {
      try await Self.entities(matching: string, core: core)
    }
  }

  static func suggestedEntities(core: any LorvexCoreServicing) async throws
    -> [LorvexCalendarEventEntity]
  {
    try await allCalendarEventEntities(core: core)
  }

  static func entities(
    for identifiers: [LorvexCalendarEventEntity.ID],
    core: any LorvexCoreServicing
  ) async throws -> [LorvexCalendarEventEntity] {
    var seen = Set<LorvexCalendarEventEntity.ID>()
    let unique = identifiers.filter { seen.insert($0).inserted }
    let events = try await core.getCalendarEvents(ids: unique)
    return unique.compactMap { identifier in
      guard let event = events[identifier], event.editable else { return nil }
      return LorvexCalendarEventEntity(event: event)
    }
  }

  static func entities(
    matching string: String,
    core: any LorvexCoreServicing
  ) async throws -> [LorvexCalendarEventEntity] {
    let query = string.trimmingCharacters(in: .whitespacesAndNewlines)
    let entities = try await allCalendarEventEntities(core: core)
    guard !query.isEmpty else { return entities }
    return entities.filter { entity in
      entity.title.containsSearchTerm(query)
        || entity.scheduleSummary.localizedStandardContains(query)
    }
  }

  /// The events a person can change: those of today and the coming year in the
  /// order they come, then those of the last 30 days, the latest first.
  private static func allCalendarEventEntities(core: any LorvexCoreServicing) async throws
    -> [LorvexCalendarEventEntity]
  {
    let logicalDay = try await core.getSessionContext().date
    guard
      let from = LorvexDateFormatters.ymdUTCAddingDays(logicalDay, days: -30),
      let to = LorvexDateFormatters.ymdUTCAddingDays(logicalDay, days: 365)
    else {
      throw LorvexCoreError.validation(
        field: "date", message: "The configured logical day is invalid.")
    }
    let events = try await core.loadCalendarTimeline(from: from, to: to).events
      .filter(\.editable)
    let ahead = events.filter { ($0.endDate ?? $0.startDate) >= logicalDay }
    let past = events.filter { ($0.endDate ?? $0.startDate) < logicalDay }
    let stableIDs = CalendarTimelineEvent.stableSourceRepresentatives(in: ahead + past.reversed())
      .map(\.eventID)
    // A window can contain only a moved/replaced occurrence. Rehydrate each
    // stable address from the canonical row so the entity's title and schedule
    // describe the same series segment that Update/Delete will mutate.
    return try await entities(for: stableIDs, core: core)
  }

}
