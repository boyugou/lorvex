import MCP

extension DayPlanningToolCatalog {
  /// The most days one call reads.
  static let maxFreeTimeDays = 31

  static let getFreeTimeTool = Tool(
    name: "get_free_time",
    title: "Get Free Time",
    description:
      "When the user is free between two dates. For each day, the openings left in the working "
      + "hours after calendar events and unfinished tasks that have a time; today starts now. "
      + "Use it to answer \"when can we meet\" or to find room for work, instead of working the "
      + "gaps out from get_calendar_timeline. Declined, canceled and free events take no time. "
      + "An all-day event takes none either and is listed in all_day_events: it can mean a day "
      + "off. Returns {from, to, timezone, working_hours, minimum_minutes, eventkit_cache, "
      + "days: [{date, weekday, free: [{start_time, end_time, minutes}], free_minutes, "
      + "all_day_events: [{title}]}]}. Treat time eventkit_cache does not cover as unknown.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "from": .object([
          "type": .string("string"),
          "description": .string("First day, YYYY-MM-DD, today or later. Defaults to today."),
        ]),
        "to": .object([
          "type": .string("string"),
          "description": .string(
            "Last day, YYYY-MM-DD, inclusive. Defaults to six days after from; at most \(maxFreeTimeDays) days in all."
          ),
        ]),
        "minimum_minutes": .object([
          "type": .string("integer"),
          "description": .string("Leave out openings shorter than this, 1–1440. Defaults to 30."),
        ]),
        "working_hours_start": .object([
          "type": .string("string"),
          "description": .string(
            "Look from this time instead of the user's working hours, HH:MM (24-hour)."),
        ]),
        "working_hours_end": .object([
          "type": .string("string"),
          "description": .string(
            "Look until this time instead of the user's working hours, HH:MM (24-hour)."),
        ]),
      ]),
    ]),
    annotations: .init(
      readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false))
}
