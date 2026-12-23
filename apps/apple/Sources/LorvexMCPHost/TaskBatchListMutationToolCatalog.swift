import MCP

extension TaskMutationToolCatalog {
  static let batchDeferTasksTool = Tool(
    name: "batch_defer_tasks",
    title: "Batch Defer Tasks",
    description:
      "Move several tasks to a later day: each leaves today's list and is back on that day. Give task_ids and until_date for one day, or moves for several. Sets planned_date, pauses a started task and adds one to defer_count. due_date stays, so a task past its deadline still reads as late. To hide a task until a date without counting a deferral, set available_from instead. Returns {results, count, skipped: [{id, reason}], moved_to, defer_note}. moved_to has each day's date, weekday and all_day_events when there are any: one can mean a day off.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "task_ids": .object([
          "type": .string("array"),
          "items": .object(["type": .string("string")]),
        ]),
        "until_date": .object([
          "type": .string("string"),
          "description": .string("The day to move task_ids to, YYYY-MM-DD. It must be after today."),
        ]),
        "moves": .object([
          "type": .string("array"),
          "description": .string("Instead of task_ids and until_date: the tasks for each day."),
          "items": .object([
            "type": .string("object"),
            "properties": .object([
              "until_date": .object(["type": .string("string")]),
              "task_ids": .object([
                "type": .string("array"), "items": .object(["type": .string("string")]),
              ]),
            ]),
            "required": .array([.string("until_date"), .string("task_ids")]),
          ]),
        ]),
        "reason": .object([
          "type": .string("string"),
          "description": .string(
            "Optional free-text reason. Echoed back as defer_note and persisted onto each deferred task's changelog entry, surfaced read-only in each deferred task's get_task defer_history. It is not written to ai_notes; use set_task_ai_notes when the task's assistant context should change."
          ),
        ]),
        "structured_reason": .object([
          "type": .string("string"),
          "enum": .array([
            .string("not_today"), .string("blocked"), .string("low_energy"),
            .string("needs_breakdown"), .string("needs_info"),
          ]),
          "description": .string(
            "Why the tasks move, for spotting patterns, kept in each task's last_defer_reason. Leave it out when none of these is the reason, such as illness: a deferral without one clears it."
          ),
        ]),
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )

  static let moveTaskToListTool = Tool(
    name: "move_task_to_list",
    title: "Move Task To List",
    description:
      "Move one task to a different list. Use when organizing tasks after capture or when a task's scope changes. Returns the updated task with new list_id.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "id": .object([
          "type": .string("string"),
          "description": .string("Task id"),
        ]),
        "list_id": .object([
          "type": .string("string"),
          "description": .string("Target list id"),
        ]),
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("id"), .string("list_id")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )

  static let batchCancelTasksInListTool = Tool(
    name: "batch_cancel_tasks_in_list",
    title: "Batch Cancel Tasks In List",
    description:
      "Cancel all open, in-progress, and someday tasks in a list at once. Use when closing out a project, archiving a list, or clearing a backlog. Narrower than batch_cancel_tasks (by ID) — the list_id + statuses filter selects the candidates automatically. A recurring task is cancelled for this occurrence and its next one is created, so the series continues, unless cancel_series=true. Cancelling also removes each task's dependency links in both directions; reopen_task does not restore them. Defaults to cancelling open, in_progress, and someday tasks; pass statuses=[\"open\"] to target only not-yet-started tasks. Returns {results, count, list_id, skipped} where results is the cancelled tasks without their empty fields.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "list_id": .object([
          "type": .string("string"),
          "description": .string("List to cancel tasks in"),
        ]),
        "statuses": .object([
          "type": .string("array"),
          "items": .object([
            "type": .string("string"),
            "enum": .array([.string("open"), .string("in_progress"), .string("someday")]),
          ]),
          "description": .string(
            "Status filter. Defaults to [open, in_progress, someday]. Pass [open] to target only not-yet-started tasks."
          ),
        ]),
        "cancel_series": .object([
          "type": .string("boolean"),
          "description": .string(
            "When true, a recurring task is cancelled with its recurrence cleared and no next occurrence is created. Defaults to false: the series continues."
          ),
        ]),
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("list_id")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: true,
      idempotentHint: false,
      openWorldHint: false
    )
  )
}
