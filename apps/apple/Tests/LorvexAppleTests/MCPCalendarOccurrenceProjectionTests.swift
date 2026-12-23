import LorvexCore
import Testing

@testable import LorvexMCPHost

@Test
func calendarOccurrenceProjectionSeparatesUniqueIDFromMutationAddress() throws {
  let event = CalendarTimelineEvent(
    id: "decision-id",
    eventID: "series-id",
    seriesID: "series-id",
    recurrenceGeneration: "1770000000000-0-device",
    occurrenceDate: "2026-06-23",
    occurrenceState: .replacement,
    title: "Moved occurrence",
    source: "canonical",
    editable: true,
    startDate: "2026-06-25",
    startTime: "10:00",
    endDate: nil,
    endTime: "10:30",
    allDay: false,
    location: nil,
    color: nil,
    eventType: "event",
    timezone: nil,
    isRecurring: false)

  let full = try #require(
    CoreBridgeClient.calendarEventValue(from: event).objectValue)
  #expect(full["id"]?.stringValue == "decision-id")
  #expect(full["event_id"]?.stringValue == "series-id")
  #expect(full["series_id"]?.stringValue == "series-id")
  #expect(full["occurrence_date"]?.stringValue == "2026-06-23")
  #expect(full["occurrence_state"]?.stringValue == "replacement")
  #expect(full["start_date"]?.stringValue == "2026-06-25")

  let compact = try #require(
    CoreBridgeClient.calendarEventValue(from: event, options: .compact).objectValue)
  #expect(
    Set(compact.keys) == [
      "event_id", "title", "start_date", "start_time", "end_time", "occurrence_date", "occurrence_state",
      "timezone", "time_context",
    ])
  #expect(compact["event_id"]?.stringValue == "series-id")
  #expect(compact["occurrence_date"]?.stringValue == "2026-06-23")
  #expect(compact["occurrence_state"]?.stringValue == "replacement")

  let explicit = try #require(
    CoreBridgeClient.calendarEventValue(
      from: event,
      options: CalendarEventValueOptions(fields: ["title"])
    )
    .objectValue)
  #expect(explicit["title"]?.stringValue == "Moved occurrence")
  #expect(explicit["event_id"]?.stringValue == "series-id")
  #expect(explicit["occurrence_date"]?.stringValue == "2026-06-23")
  #expect(explicit["occurrence_state"]?.stringValue == "replacement")
}

@Test
func explicitCalendarFieldsKeepOneOffEventWireShapeCompact() throws {
  let event = CalendarTimelineEvent(
    id: "one-off", title: "One off", source: "canonical", editable: true,
    startDate: "2026-06-25", startTime: nil, endDate: nil, endTime: nil,
    allDay: true, location: nil, color: nil, eventType: "event", timezone: nil,
    isRecurring: false)

  let explicit = try #require(
    CoreBridgeClient.calendarEventValue(
      from: event,
      options: CalendarEventValueOptions(fields: ["title"])
    )
    .objectValue)

  #expect(explicit == ["event_id": "one-off", "title": "One off"])

  let full = try #require(CoreBridgeClient.calendarEventValue(from: event).objectValue)
  #expect(full["event_id"]?.stringValue == "one-off")
  #expect(full["series_id"] == nil)
  #expect(full["recurrence_generation"] == nil)
  #expect(full["occurrence_date"] == nil)
  #expect(full["occurrence_state"] == nil)
}

@Test
func fullCalendarProjectionSeparatesProviderOccurrenceIDFromLinkAddress() throws {
  let provider = CalendarTimelineEvent(
    id: "eventkit:device:opaque:key:occurrence:2026-06-25",
    eventID: "eventkit:device:opaque:key",
    title: "External standup", source: "provider", editable: false,
    startDate: "2026-06-25", startTime: "09:00", endDate: "2026-06-25",
    endTime: "09:30", allDay: false, location: nil, color: nil,
    eventType: "event", timezone: "UTC", isRecurring: true)

  let full = try #require(CoreBridgeClient.calendarEventValue(from: provider).objectValue)

  #expect(full["id"]?.stringValue == "eventkit:device:opaque:key:occurrence:2026-06-25")
  #expect(full["event_id"]?.stringValue == "eventkit:device:opaque:key")
  #expect(full["series_id"] == nil)
  #expect(full["recurrence_generation"] == nil)
  #expect(full["occurrence_date"] == nil)
  #expect(full["occurrence_state"] == nil)
}

@Test
func compactAndNarrowOccurrencesKeepTheAddressTheScopedToolsTake() throws {
  let occurrence = CalendarTimelineEvent(
    id: "decision-id", eventID: "series-id", seriesID: "series-id",
    recurrenceGeneration: "1770000000000-0-device", occurrenceDate: "2026-06-25",
    title: "Natural occurrence", source: "canonical", editable: true,
    startDate: "2026-06-25", startTime: "09:00", endDate: "2026-06-25",
    endTime: "09:30", allDay: false, location: nil, color: nil,
    eventType: "event", timezone: "UTC", isRecurring: true,
    recurrenceRule: #"{"FREQ":"DAILY"}"#)

  let narrow = try #require(
    CoreBridgeClient.calendarEventValue(
      from: occurrence,
      options: CalendarEventValueOptions(fields: ["title"])
    )
    .objectValue)

  #expect(narrow == ["event_id": "series-id", "occurrence_date": "2026-06-25", "title": "Natural occurrence"])

  var inResult = CalendarEventValueOptions.compact
  inResult.resultTimezone = "UTC"
  let compact = try #require(
    CoreBridgeClient.calendarEventValue(from: occurrence, options: inResult).objectValue)
  #expect(compact["is_recurring"] == true)
  #expect(compact["occurrence_date"]?.stringValue == "2026-06-25")
  for key in ["id", "series_id", "recurrence_generation", "occurrence_state", "timezone", "source", "editable"] {
    #expect(compact[key] == nil, "\(key)")
  }
  inResult.include = ["editable", "id", "time"]
  let asked = try #require(
    CoreBridgeClient.calendarEventValue(from: occurrence, options: inResult).objectValue)
  #expect(asked["editable"] == true)
  #expect(asked["id"]?.stringValue == "decision-id")
  #expect(asked["all_day"] == false)
  #expect(asked["timezone"]?.stringValue == "UTC")
}
