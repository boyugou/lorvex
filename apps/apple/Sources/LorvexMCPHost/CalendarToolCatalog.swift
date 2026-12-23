import MCP

enum CalendarToolCatalog {
  /// The `url` property of every tool that writes a Lorvex-owned event: the sync wire carries an
  /// event's link as an http, https, or webcal URL, so no other scheme is stored.
  static let urlProperty: Value = .object([
    "type": .string("string"),
    "description": .string("Optional link for the event: an http, https, or webcal URL."),
  ])

  static let timelineTool = Tool(
    name: "get_calendar_timeline",
    title: "Get Calendar Timeline",
    description:
      "Read calendar events in a date range: Lorvex's own and those mirrored from the device's other "
      + "calendars, which are read-only. The user's calendar setting decides what a mirrored event shows: "
      + "fullDetails everything, busyOnly an opaque busy block, off nothing. Rows are compact; include adds "
      + "details, attendees or recurrence. The result's timezone defines from/to and the display frame, and "
      + "pages follow the displayed day and actual start time."
      + CalendarEventRowCopy.identity + CalendarEventRowCopy.cache
      + CalendarEventTimeContext.readDescription,
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object(
        RowShapeSchema.event.merging([
          "from": .object([
            "type": .string("string"),
            "description": .string("Inclusive lower bound date, YYYY-MM-DD"),
          ]),
          "to": .object([
            "type": .string("string"),
            "description": .string("Inclusive upper bound date, YYYY-MM-DD"),
          ]),
          "limit": .object([
            "type": .string("integer"),
            "description": .string("Maximum events to return, 1-500. Defaults to 100."),
          ]),
          "offset": .object([
            "type": .string("integer"),
            "description": .string("Zero-based event offset for paging through a large date range."),
          ]),
        ]) { _, own in own }),
      "required": .array([.string("from"), .string("to")]),
    ]),
    annotations: .init(readOnlyHint: true, openWorldHint: false)
  )

  static let createEventTool = Tool(
    name: "create_calendar_event",
    title: "Create Calendar Event",
    description:
      "Create a Lorvex-owned canonical calendar event. Lorvex events are editable, synced, and support scoped recurring-occurrence edits and cancellations — unlike provider-mirror events from EventKit which are read-only. Optional fields: end_date, start_time, end_time, location, notes, recurrence (a typed recurrence object — the same shape set_task_recurrence takes, minus anchor), timezone, url, color, event_type (event/birthday/anniversary/memorial), person_name, attendees, original_id (restore at a caller-supplied id for id-preserving re-create). Returns the created event."
      + " Timing fields use the supplied source timezone; the returned event uses source clocks.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
        "original_id": .object([
          "type": .string("string"),
          "description": .string(
            "Restore this event at a caller-supplied id instead of minting a new one, so exported task↔event links resolve on re-create. Omit for an ordinary new event."
          ),
        ]),
        "title": .object(["type": .string("string")]),
        "start_date": .object([
          "type": .string("string"),
          "description": .string("YYYY-MM-DD"),
        ]),
        "end_date": .object([
          "type": .string("string"),
          "description": .string(
            "YYYY-MM-DD. Set to a date after start_date for a multi-day event; omit for a single-day event. A timed multi-day event also needs end_time."
          ),
        ]),
        "start_time": .object([
          "type": .string("string"),
          "description": .string("HH:MM. Omit for all-day events."),
        ]),
        "end_time": .object([
          "type": .string("string"),
          "description": .string(
            "HH:MM. Required when end_date is after start_date, unless the event is all-day."),
        ]),
        "all_day": .object(["type": .string("boolean")]),
        "recurrence": RecurrenceRuleSchema.calendarRecurrenceProperty,
        "timezone": .object([
          "type": .string("string"),
          "description": .string("Optional IANA timezone, e.g. America/Los_Angeles."),
        ]),
        "location": .object(["type": .string("string")]),
        "notes": .object(["type": .string("string")]),
        "url": urlProperty,
        "color": .object([
          "type": .string("string"),
          "description": .string("Optional hex color."),
        ]),
        "event_type": .object([
          "type": .string("string"),
          "enum": .array([
            .string("event"), .string("birthday"), .string("anniversary"), .string("memorial"),
          ]),
        ]),
        "person_name": .object(["type": .string("string")]),
        "attendees": .object([
          "type": .string("array"),
          "items": .object([
            "type": .string("object"),
            "description": .string(
              "A lightweight {name?, email?} annotation — no RSVP status. Each attendee must carry an email, a name, or both; a fully empty attendee is rejected."
            ),
            "properties": .object([
              "email": .object(["type": .string("string")]),
              "name": .object(["type": .string("string")]),
            ]),
          ]),
        ]),
      ]),
      "required": .array([.string("title"), .string("start_date")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )

  static let batchCreateEventsTool = Tool(
    name: "batch_create_calendar_events",
    title: "Batch Create Calendar Events",
    description:
      "Create multiple Lorvex calendar events in one call. Each event uses the same fields as create_calendar_event (including original_id for id-preserving re-create). Use when importing a schedule, creating a series of related meetings, or setting up a week's worth of time blocks. Validates and creates each event independently: a bad event is reported and the rest still land, except that a repeated original_id in one call refuses the whole call and creates nothing. Returns {results, count, skipped} where results is the full created event object for each event and skipped is per-item failures as [{id, reason}].",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "events": .object([
          "type": .string("array"),
          "maxItems": .int(MCPBatchLimits.maxItems),
          "description": .string(
            "Array of event objects; each has the same fields as create_calendar_event."),
          "items": .object([
            "type": .string("object"),
            "properties": .object([
              "original_id": .object([
                "type": .string("string"),
                "description": .string(
                  "Restore this event at a caller-supplied id (id-preserving re-create) instead of minting a new one."
                ),
              ]),
              "title": .object(["type": .string("string")]),
              "start_date": .object(["type": .string("string")]),
              "end_date": .object(["type": .string("string")]),
              "start_time": .object(["type": .string("string")]),
              "end_time": .object(["type": .string("string")]),
              "all_day": .object(["type": .string("boolean")]),
              "location": .object(["type": .string("string")]),
              "notes": .object(["type": .string("string")]),
              "url": urlProperty,
              "color": .object([
                "type": .string("string"),
                "description": .string("Optional hex color."),
              ]),
              "recurrence": RecurrenceRuleSchema.calendarRecurrenceProperty,
              "timezone": .object(["type": .string("string")]),
              "event_type": .object([
                "type": .string("string"),
                "enum": .array([
                  .string("event"), .string("birthday"), .string("anniversary"),
                  .string("memorial"),
                ]),
              ]),
              "person_name": .object(["type": .string("string")]),
              "attendees": .object([
                "type": .string("array"),
                "items": .object([
                  "type": .string("object"),
                  "description": .string(
                    "A lightweight {name?, email?} annotation — no RSVP status. Each attendee must carry an email, a name, or both; a fully empty attendee is rejected."
                  ),
                  "properties": .object([
                    "email": .object(["type": .string("string")]),
                    "name": .object(["type": .string("string")]),
                  ]),
                ]),
              ]),
            ]),
            "required": .array([.string("title"), .string("start_date")]),
          ]),
          "minItems": .int(1),
        ]),
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("events")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )
}
