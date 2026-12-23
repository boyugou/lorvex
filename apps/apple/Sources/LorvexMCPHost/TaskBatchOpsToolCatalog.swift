import MCP

/// Batch lifecycle + body/reminder mutation tools.
/// See `TaskBatchListMutationToolCatalog.swift` for deferral and move-one schemas.
enum TaskBatchOpsToolCatalog {
  private static let taskIDsProperty: Value = .object([
    "type": .string("array"),
    "description": .string("Non-empty list of task ids to act on."),
    "items": .object(["type": .string("string")]),
    "minItems": .int(1),
  ])

  static let batchCompleteTool = Tool(
    name: "batch_complete_tasks",
    title: "Batch Complete Tasks",
    description:
      "Mark multiple tasks as completed in one call. Use instead of calling complete_task in a loop. Each recurring task also spawns its next occurrence, as complete_task does. Skips unknown ids, tasks that are already completed or cancelled (reopen a cancelled task first), and a recurring task whose next occurrence was already finished on another device; the rest of the batch still completes. Returns {results, count, skipped} where results is the completed tasks without their empty fields and skipped is [{id, reason}].",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "task_ids": taskIDsProperty,
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("task_ids")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )

  static let batchReopenTool = Tool(
    name: "batch_reopen_tasks",
    title: "Batch Reopen Tasks",
    description:
      "Reopen multiple completed, cancelled, or someday tasks at once; an in-progress task is un-started, and open tasks are skipped. A completed task keeps its planned_date, planned time, and defer_count; a cancelled task starts fresh, with its planned_date, planned time, last_deferred_at, and defer_count cleared. For completed recurring tasks, cancels any auto-spawned successors; a recurring task whose next occurrence was already finished or changed is skipped, and the rest of the batch still reopens. Returns {results, count, skipped} where results is the reopened tasks without their empty fields and skipped is [{id, reason}].",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "task_ids": taskIDsProperty,
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("task_ids")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )

  static let batchCancelTool = Tool(
    name: "batch_cancel_tasks",
    title: "Batch Cancel Tasks",
    description:
      "Soft-delete multiple tasks at once (status=cancelled). Skips unknown ids, tasks that are already completed or cancelled, and a recurring task whose next occurrence was already finished on another device. A recurring task is cancelled for this occurrence and its next one is created, so the series continues, unless cancel_series=true. Cancelling also removes each task's dependency links in both directions; reopen_task does not restore them. Returns {results, count, skipped} where results is the cancelled tasks without their empty fields and skipped is [{id, reason}].",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "task_ids": taskIDsProperty,
        "cancel_series": .object([
          "type": .string("boolean"),
          "description": .string(
            "When true, a recurring task is cancelled with its recurrence cleared and no next occurrence is created. Defaults to false: the series continues."
          ),
        ]),
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("task_ids")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: true,
      idempotentHint: false,
      openWorldHint: false
    )
  )

  static let batchMoveTool = Tool(
    name: "batch_move_tasks",
    title: "Batch Move Tasks",
    description:
      "Move multiple tasks to a target list in one call. Use instead of calling move_task_to_list in a loop for reorganization or triage. Returns {results, count, list_id, skipped} where results is the moved tasks without their empty fields and skipped is [{id, reason}].",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "task_ids": taskIDsProperty,
        "list_id": .object([
          "type": .string("string"),
          "description": .string("Destination list id."),
        ]),
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("task_ids"), .string("list_id")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )

  static let appendBodyTool = Tool(
    name: "append_to_task_body",
    title: "Append To Task Body",
    description:
      "Append plain text to a task's body/notes without replacing existing content. Added after a blank-line separator. The body is plain text that the app shows exactly as written, so write sentences rather than Markdown syntax. Use for observations, context, or quick notes without overwriting existing body content. Prefer set_task_ai_notes for assistant-maintained context that should be visually distinct; that block is rendered as Markdown. Returns the full updated task object.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
        "task_id": .object([
          "type": .string("string"),
          "description": .string("Task id."),
        ]),
        "text": .object([
          "type": .string("string"),
          "description": .string("Plain text to append."),
        ]),
      ]),
      "required": .array([.string("task_id"), .string("text")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )

  static let setRemindersTool = Tool(
    name: "set_task_reminders",
    title: "Set Task Reminders",
    description:
      "Replace all pending reminders for a task in one call (atomic: removes existing reminders, adds the new set). Pass an empty array to clear all reminders. Each entry is a time in the forms add_task_reminder accepts: the date and time on the user's clock, YYYY-MM-DDTHH:MM, or an RFC 3339 timestamp with Z or an offset. Use instead of calling add_task_reminder + remove_task_reminder when setting multiple reminders at once. Returns the full updated task.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
        "task_id": .object([
          "type": .string("string"),
          "description": .string("Task id."),
        ]),
        "reminders": .object([
          "type": .string("array"),
          "description": .string(
            "One time per reminder: local date and time, YYYY-MM-DDTHH:MM (2026-05-23T10:00), or an RFC 3339 timestamp with Z or an offset."
          ),
          "items": .object(["type": .string("string")]),
        ]),
      ]),
      "required": .array([.string("task_id"), .string("reminders")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: true,
      openWorldHint: false
    )
  )
}
