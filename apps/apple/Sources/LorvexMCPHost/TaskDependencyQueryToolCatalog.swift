import MCP

// MARK: - Dependency Graph + Upcoming Task Query Tool Definitions

extension TaskToolCatalog {
  static let dependencyGraphTool = Tool(
    name: "get_dependency_graph",
    title: "Get Dependency Graph",
    description:
      "Return the task dependency graph showing blocking relationships. By default only includes active tasks (open/someday). Use task_id to center on a specific task's neighbourhood, list_id to keep the links that touch a list (a task from another list appears when it is linked to one in this list). Returns nodes, edges ({from, to}: the task from waits for the task to, which must be finished first), roots (no deps), blocked (unmet deps), and leaf_blockers (block others but are not themselves blocked — actionable first).",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "task_id": .object([
          "type": .string("string"),
          "description": .string("Center the graph on this task ID"),
        ]),
        "list_id": .object([
          "type": .string("string"),
          "description": .string("Scope nodes to this list"),
        ]),
        "include_inactive": .object([
          "type": .string("boolean"),
          "description": .string("Include completed/cancelled tasks. Default false."),
        ]),
      ]),
    ]),
    annotations: .init(readOnlyHint: true, openWorldHint: false)
  )

  static let upcomingTasksTool = Tool(
    name: "get_upcoming_tasks",
    title: "Get Upcoming Tasks",
    description:
      "Return the unfinished tasks whose day falls in the N days after today (tomorrow through today+N). A task's day is its planned_date when it has one, else its due_date, so a task whose due_date has passed is here once it is planned for a later day. Tasks on today or earlier are not here: they are today's list (get_overview with shape=full). Returns {from, to, days_requested, tasks, by_date} with the paging fields: from and to are the first and last day of the window, tasks is the page in day order (same row shape as list_tasks), and by_date maps each day to the ids of its tasks in that order. Use when the user asks about their week, when checking for deadline clusters, or during weekly review to identify upcoming load. Default task rows are compact; use shape=full, fields, or include to request heavier detail.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "days": .object([
          "type": .string("integer"),
          "description": .string("Number of days ahead to look, capped at 3650. Default 7."),
        ]),
        "limit": .object([
          "type": .string("integer"),
          "description": .string("Maximum tasks to return, capped at 500. Defaults to 100."),
        ]),
        "offset": .object([
          "type": .string("integer"),
          "description": .string("Zero-based pagination offset. Defaults to 0."),
        ]),
        "shape": .object([
          "type": .string("string"),
          "enum": .array([.string("compact"), .string("full")]),
          "description": .string(
            "Task row shape. compact is the default and omits null/empty heavy fields; full preserves the complete task row."
          ),
        ]),
        "include_nulls": .object([
          "type": .string("boolean"),
          "description": .string(
            "Include explicit null values in task rows. Defaults to false for compact and true for full."),
        ]),
        "fields": .object([
          "type": .string("array"),
          "items": .object([
            "type": .string("string"),
            "enum": .array(TaskValueOptions.fieldNames.map(Value.string)),
          ]),
          "description": .string(
            "Exact task fields to return. id is always included. Overrides the compact/full field set."),
        ]),
        "include": .object([
          "type": .string("array"),
          "items": .object([
            "type": .string("string"),
            "enum": .array(TaskValueOptions.includeValues.map(Value.string)),
          ]),
          "description": .string(
            "Additional field groups or field names to include with compact rows: notes, ai_notes, scheduling, lifecycle, tags, dependencies, checklist, reminders, recurrence, defer, lateness."
          ),
        ]),
      ]),
    ]),
    annotations: .init(readOnlyHint: true, openWorldHint: false)
  )

  static let dueTaskRemindersTool = Tool(
    name: "get_due_task_reminders",
    title: "Get Due Task Reminders",
    description:
      "Return task reminders that are currently due (reminder_at <= now). Only includes reminders for open or in-progress tasks that have not been dismissed or cancelled, and skips reminders the app has already marked delivered. Returns {reminders} plus the shared pagination envelope; page with limit/offset following next_offset while truncated is true.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "as_of": .object([
          "type": .string("string"),
          "description": .string(
            "ISO 8601 timestamp cutoff. Defaults to now if omitted."),
        ]),
        "limit": .object([
          "type": .string("integer"),
          "description": .string("Maximum reminders to return, capped at 500. Default 50."),
        ]),
        "offset": .object([
          "type": .string("integer"),
          "description": .string("Zero-based pagination offset. Defaults to 0."),
        ]),
      ]),
    ]),
    annotations: .init(readOnlyHint: true, openWorldHint: false)
  )

  static let upcomingTaskRemindersTool = Tool(
    name: "get_upcoming_task_reminders",
    title: "Get Upcoming Task Reminders",
    description:
      "Return task reminders due within the next N hours (default 24h, max 168h). Only includes reminders for open or in-progress tasks that have not been dismissed or cancelled, and skips reminders the app has already marked delivered. Returns {reminders} plus the shared pagination envelope; page with limit/offset following next_offset while truncated is true.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "hours": .object([
          "type": .string("integer"),
          "description": .string("Hours ahead to look. Default 24, max 168."),
        ]),
        "limit": .object([
          "type": .string("integer"),
          "description": .string("Maximum reminders to return, capped at 500. Default 50."),
        ]),
        "offset": .object([
          "type": .string("integer"),
          "description": .string("Zero-based pagination offset. Defaults to 0."),
        ]),
      ]),
    ]),
    annotations: .init(readOnlyHint: true, openWorldHint: false)
  )
}
