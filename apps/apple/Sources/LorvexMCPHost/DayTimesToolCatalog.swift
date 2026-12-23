import MCP

extension DayPlanningToolCatalog {
  static let proposeDailyScheduleTool = Tool(
    name: "propose_daily_schedule",
    title: "Propose Daily Schedule",
    description:
      "Suggest times for a day's tasks without saving anything. Today uses the Today list; another day "
      + "uses the open tasks planned for it or, with no planned date, due on it, so move work to a day "
      + "before asking for its suggestion. A started task is only on Today. For a later day, carried_over "
      + "{count, tasks: the first 10} is the unfinished work of the days before, none of it placed. It "
      + "will be on that day's list too unless it is finished or moved first, so leave room or say so. "
      + "Each personal task, started ones first and then by priority and due date, takes the earliest "
      + "free working time that holds it around calendar events, with a ten-minute break after it when "
      + "it fits. A task that waits on others of the day comes after them. Give a task its part of the day "
      + "in task_windows, such as before a meeting it prepares or after 15:00. A task without an "
      + "estimate takes 30 minutes. Today starts at the current time: a task whose time is under way "
      + "keeps it unless task_windows puts it elsewhere, one whose time passed unfinished is placed again, and what no longer fits is in "
      + "unscheduled. Work the assistant holds keeps its exact saved slot and is left out when it has "
      + "none. Include these slots when saving the whole day: saving clears the time of every unfinished "
      + "task it does not list. Returns {date, working_hours: {start, end}, eventkit_cache, "
      + "available_minutes, longest_free_minutes, placements: [{task, start_time, end_time}], events: [{start_time, end_time, "
      + "title, event_id, source}], unscheduled}. An event's title is null when the calendar setting "
      + "shares only busy time. available_minutes is the working time the events and keep_free leave, from "
      + "now on for today: compare it with the day's estimates to judge whether the day is realistic. "
      + "longest_free_minutes is its longest stretch: a task that needs more is unscheduled, and the user "
      + "has to split it. An event's times are cut to the working hours. "
      + "Most people never time their day. Offer times when the user asks for a timetable, then call "
      + "save_daily_schedule with the ones they accept and the assistant's slots."
      + CalendarEventRowCopy.cache,
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "date": .object([
          "type": .string("string"),
          "description": .string("Today or a future YYYY-MM-DD date in the workspace's time zone. Defaults to today."),
        ]),
        "working_hours_start": .object([
          "type": .string("string"),
          "description": .string(
            "Start of the working window for this suggestion, HH:MM (24-hour). Defaults to the user's working hours (the stored working_hours, or 08:00 when unset)."
          ),
        ]),
        "working_hours_end": .object([
          "type": .string("string"),
          "description": .string(
            "End of the working window for this suggestion, HH:MM (24-hour). Defaults to the user's working hours (the stored working_hours, or 23:00 when unset)."
          ),
        ]),
        "include_calendar_events": .object([
          "type": .string("boolean"),
          "description": .string(
            "Defaults to true: plan around the day's calendar events. False plans as if the calendar were empty."
          ),
        ]),
        "keep_free": .object([
          "type": .string("array"),
          "maxItems": .int(MCPBatchLimits.maxItems),
          "description": .string(
            "Times that take no task and are not on the calendar, such as lunch or the school run. The routines memory often names them."
          ),
          "items": .object([
            "type": .string("object"),
            "properties": .object([
              "start_time": .object([
                "type": .string("string"), "description": .string("HH:MM (24-hour)."),
              ]),
              "end_time": .object([
                "type": .string("string"), "description": .string("HH:MM, after start_time."),
              ]),
            ]),
            "required": .array([.string("start_time"), .string("end_time")]),
          ]),
        ]),
        "task_windows": .object([
          "type": .string("array"),
          "maxItems": .int(MCPBatchLimits.maxItems),
          "description": .string(
            "The part of the day a task belongs in, one entry per task. Give start_time, end_time or both. A task with an end_time chooses its time first. One that has no room there is in unscheduled."
          ),
          "items": .object([
            "type": .string("object"),
            "properties": .object([
              "task_id": .object(["type": .string("string")]),
              "start_time": .object([
                "type": .string("string"), "description": .string("Not before, HH:MM (24-hour)."),
              ]),
              "end_time": .object([
                "type": .string("string"), "description": .string("Done by, HH:MM."),
              ]),
            ]),
            "required": .array([.string("task_id")]),
          ]),
        ]),
      ]),
    ]),
    annotations: .init(
      readOnlyHint: true,
      destructiveHint: false,
      idempotentHint: true,
      openWorldHint: false
    )
  )

  static let saveDailyScheduleTool = Tool(
    name: "save_daily_schedule",
    title: "Save Daily Schedule",
    description:
      "Save the times of a day's unfinished tasks, replacing the day's times. Each listed task "
      + "is planned for the date (planned_date) and takes its time; every other unfinished task "
      + "timed on that date loses its time and stays on the day. Finished tasks keep their times "
      + "as the day's record. An empty times array clears the day's times. Returns {date, "
      + "timed_tasks, cleared_tasks}: every task timed on the date in start order, and the tasks "
      + "the save took a time from, without their empty fields.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
        "date": .object([
          "type": .string("string"),
          "description": .string("Today or a future YYYY-MM-DD date in the workspace's time zone."),
        ]),
        "times": .object([
          "type": .string("array"),
          "maxItems": .int(MCPBatchLimits.maxItems),
          "description": .string(
            "The day's timed tasks. Each task is open or started and appears once."),
          "items": .object([
            "type": .string("object"),
            "properties": .object([
              "task_id": .object([
                "type": .string("string"),
                "description": .string("The task that takes this time."),
              ]),
              "start_time": .object([
                "type": .string("string"),
                "description": .string("Start, HH:MM (24-hour)."),
              ]),
              "end_time": .object([
                "type": .string("string"),
                "description": .string(
                  "End, HH:MM (24-hour), after the start; 24:00 is the midnight that ends the day."
                ),
              ]),
            ]),
            "required": .array([.string("task_id"), .string("start_time"), .string("end_time")]),
          ]),
        ]),
      ]),
      "required": .array([.string("date"), .string("times")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: true,
      openWorldHint: false
    )
  )

  static let getDailyScheduleTool = Tool(
    name: "get_daily_schedule",
    title: "Get Daily Schedule",
    description:
      "Read the times on a date (defaults to today): {date, timed_tasks}, every task timed on "
      + "that day in start order, finished ones included. An empty timed_tasks means the day has "
      + "no times. Check this before proposing times so you do not overwrite times the user set.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "date": .object([
          "type": .string("string"),
          "description": .string("YYYY-MM-DD date to read. Defaults to today."),
        ])
      ]),
    ]),
    annotations: .init(
      readOnlyHint: true,
      destructiveHint: false,
      idempotentHint: true,
      openWorldHint: false
    )
  )
}
