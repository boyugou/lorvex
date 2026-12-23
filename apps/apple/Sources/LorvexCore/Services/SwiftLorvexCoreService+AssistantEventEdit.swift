import GRDB
import LorvexDomain
import LorvexStore
import LorvexWorkflow

extension SwiftLorvexCoreService {
  /// The parts of an event the app shows, so a person can judge each before putting it back. An
  /// assistant can also set an event's type and the person it is about; those stay as they are.
  static let reviewedEventFields = undoableEventFields.filter {
    !["event_type", "person_name"].contains($0.name)
  }

  static func eventEdit(_ db: Database, id: String, change: RecordedUpdate) throws -> AssistantEdit {
    guard let row = try CalendarTimelineQueries.getStoredCalendarEvent(db, id: change.entityID),
      case .object(let now)? = try CalendarEventLoad.loadCalendarEventJSON(db, eventId: change.entityID)
    else { throw StoreError.staleVersion(entity: EntityName.calendarEvent, id: change.entityID) }
    let moved = reviewedEventFields.filter { $0.moved(change.before, change.after) }
    guard !moved.isEmpty, [change.before, change.after, now].allSatisfy(isOneOffEvent) else {
      throw LorvexCoreError.unsupportedOperation("That change has nothing to compare.")
    }
    return AssistantEdit(
      id: id,
      before: .calendarEvent(try SwiftLorvexCalendarDeserializers.event(.object(change.before))),
      after: .calendarEvent(try SwiftLorvexCalendarDeserializers.event(.object(change.after))),
      current: .calendarEvent(SwiftLorvexCalendarDeserializers.event(row)),
      fields: moved.map(\.name),
      protected: Set(moved.filter { !$0.holds(now, matching: change.after) }.map(\.name)),
      version: row.version, undone: Set(moved.filter { $0.holds(now, matching: change.before) }.map(\.name)))
  }
}
