import MCP

enum BatchTaskToolCatalog {
  static let batchCreateTool =
    Tool(
      name: "batch_create_tasks",
      title: "Batch Create Tasks",
      description:
        "Create multiple Lorvex tasks in one call for brain dumps, imports, and related task batches. Each task accepts create_task's fields, including raw_input (the user's verbatim capture text), original_id (id-preserving re-create), status, historical created_at/completed_at, an ordered checklist, reminders, and recurrence. Validates and creates each row independently: a bad row is reported and the rest still land. Returns {results, count, skipped} where results is the new tasks without their empty fields, each with create_task's similar_tasks when there are any, count is their number, and skipped is per-item failures as [{id, reason}]. planned_for, for later planned dates, is defer_task's moved_to for each day.",
      inputSchema: .object([
        "type": .string("object"),
        "properties": .object([
          "tasks": .object([
            "type": .string("array"),
            "maxItems": .int(MCPBatchLimits.maxItems),
            "items": .object([
              "type": .string("object"),
              "properties": .object([
                "title": .object(["type": .string("string")]),
                "notes": .object(["type": .string("string")]),
                "raw_input": .object([
                  "type": .string("string"),
                  "description": .string(
                    "The user's verbatim original capture text, preserved alongside the AI-parsed fields (backs transparent reasoning). Optional."
                  ),
                ]),
                "priority": .object([
                  "type": .string("integer"),
                  "enum": .array([.int(1), .int(2), .int(3)]),
                  "description": .string("Priority: 1 (highest), 2, or 3."),
                ]),
                "estimated_minutes": .object([
                  "type": .string("integer"),
                  "description": .string("Optional estimate in minutes, 1–1440 (0 is rejected)."),
                ]),
                "due_date": .object([
                  "type": .string("string"),
                  "description": .string(
                    "Optional YYYY-MM-DD external deadline. Independent of planned_date."),
                ]),
                "planned_date": .object([
                  "type": .string("string"),
                  "description": .string(
                    "Optional YYYY-MM-DD planned work date. Independent of due_date."),
                ]),
                "planned_start_time": .object([
                  "type": .string("string"),
                  "description": .string(
                    "Optional HH:MM (24-hour) start of the task's time on its planned_date. Pass with planned_end_time; needs planned_date."
                  ),
                ]),
                "planned_end_time": .object([
                  "type": .string("string"),
                  "description": .string(
                    "Optional HH:MM (24-hour) end of the task's time, after the start; 24:00 is the midnight that ends the day. Pass with planned_start_time."
                  ),
                ]),
                "available_from": .object([
                  "type": .string("string"),
                  "description": .string(
                    "Optional YYYY-MM-DD not-before date. Hidden from day surfaces until then, unless started or overdue. Rolls forward with recurrence (each occurrence keeps the same day-offset from its occurrence date; a date after that is a one-time postponement and is not carried). Not defer_task — this does not move the planned day or count as a deferral."
                  ),
                ]),
                "list_id": .object(["type": .string("string")]),
                "tags": .object([
                  "type": .string("array"),
                  "items": .object(["type": .string("string")]),
                  "description": .string("Initial task tags."),
                ]),
                "depends_on": .object([
                  "type": .string("array"),
                  "items": .object(["type": .string("string")]),
                ]),
                "checklist": .object([
                  "type": .string("array"),
                  "items": .object(["type": .string("string")]),
                  "description": .string(
                    "Optional ordered initial checklist item texts, each appended as a checklist step in array order through the same validated path add_task_checklist_item uses. Capped at 200 items; each item must be non-empty and at most 1000 characters."
                  ),
                ]),
                "reminders": TaskMutationToolCatalog.newTaskReminders,
                "recurrence": RecurrenceRuleSchema.taskRuleProperty(
                  description:
                    "How the task repeats, the same rule set_task_recurrence takes. The series starts on due_date, or without one on planned_date or today."
                ),
                "original_id": .object([
                  "type": .string("string"),
                  "description": .string(
                    "Restore this task at a caller-supplied id (id-preserving re-create) instead of minting a new one. Omit for an ordinary new task."
                  ),
                ]),
                "status": .object([
                  "type": .string("string"),
                  "enum": .array([
                    .string("open"), .string("in_progress"), .string("someday"),
                    .string("completed"), .string("cancelled"),
                  ]),
                  "description": .string(
                    "Initial status. Defaults to open."),
                ]),
                "created_at": .object([
                  "type": .string("string"),
                  "description": .string(
                    "Historical creation timestamp (ISO-8601) to preserve on re-create."),
                ]),
                "completed_at": .object([
                  "type": .string("string"),
                  "description": .string(
                    "Historical completion timestamp (ISO-8601) to preserve when re-creating a completed task. Needs status completed."
                  ),
                ]),
              ]),
              "required": .array([.string("title")]),
            ]),
          ]),
          "include_advice": .object([
            "type": .string("boolean"),
            "description": .string("Include bounded deterministic intake advice per task"),
          ]),
          IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
        ]),
        "required": .array([.string("tasks")]),
      ]),
      annotations: .init(
        readOnlyHint: false,
        destructiveHint: false,
        idempotentHint: false,
        openWorldHint: false
      )
    )

  static let batchUpdateTool =
    Tool(
      name: "batch_update_tasks",
      title: "Batch Update Tasks",
      description:
        "Patch multiple tasks in one bounded call. Each update entry specifies task id and only the fields to change; omitted fields are left unchanged. Supports title, notes, list_id, priority, due_date, planned_date, planned_start_time/planned_end_time, available_from, tags, depends_on, and estimated_minutes per task. due_date (external deadline), planned_date (intended work day), and available_from (hide-until / not-before) are independent. Give each row its own list_id to sort tasks into different lists. For one shared destination use batch_move_tasks; to change status use complete/cancel/reopen/defer or start/pause (the in_progress marker), or their batch variants. Returns {results, count, skipped} where results is the patched tasks without their empty fields, count is their number, and skipped lists id-only rows. planned_for, for later planned dates, is defer_task's moved_to for each day. An invalid update rolls back the batch.",
      inputSchema: .object([
        "type": .string("object"),
        "properties": .object([
          "updates": .object([
            "type": .string("array"),
            "maxItems": .int(MCPBatchLimits.maxItems),
            "items": .object([
              "type": .string("object"),
              "properties": .object([
                "id": .object(["type": .string("string")]),
                "list_id": .object([
                  "type": .string("string"),
                  "description": .string(
                    "Destination list ID for this task. Omit to keep its list; use inbox to return it to the Inbox."),
                ]),
                "title": .object(["type": .string("string")]),
                "notes": .object(["type": .string("string")]),
                "priority": .object([
                  "type": .string("integer"),
                  "enum": .array([.int(1), .int(2), .int(3)]),
                  "description": .string("Priority: 1 (highest), 2, or 3."),
                ]),
                "estimated_minutes": .object([
                  "type": .string("integer"),
                  "description": .string("Estimate in minutes, 1–1440, or null to clear (0 is rejected)."),
                ]),
                "due_date": .object([
                  "type": .string("string"),
                  "description": .string(
                    "YYYY-MM-DD external deadline. Independent of planned_date."),
                ]),
                "planned_date": .object([
                  "type": .string("string"),
                  "description": .string(
                    "YYYY-MM-DD planned work date, or null to clear. Independent of due_date. A new planned_date without a time clears the task's time."
                  ),
                ]),
                "planned_start_time": .object([
                  "type": .string("string"),
                  "description": .string(
                    "HH:MM (24-hour) start of the task's time on its planned day, or null to clear the time. Pass with planned_end_time. Needs a planned_date, set in the same update or already stored."
                  ),
                ]),
                "planned_end_time": .object([
                  "type": .string("string"),
                  "description": .string(
                    "HH:MM (24-hour) end of the task's time, after the start (24:00 is the midnight that ends the day), or null together with planned_start_time to clear the time."
                  ),
                ]),
                "available_from": .object([
                  "type": .string("string"),
                  "description": .string(
                    "YYYY-MM-DD not-before date, or null to clear. Hidden from day surfaces until then, unless started or overdue. Rolls forward with recurrence (each occurrence keeps the same day-offset from its occurrence date; a date after that is a one-time postponement and is not carried). Not defer_task — this does not move the planned day or count as a deferral."
                  ),
                ]),
                "tags": .object([
                  "type": .string("array"),
                  "items": .object(["type": .string("string")]),
                  "description": .string("Replace the task tag set."),
                ]),
                "depends_on": .object([
                  "type": .string("array"),
                  "items": .object(["type": .string("string")]),
                ]),
              ]),
              "required": .array([.string("id")]),
            ]),
          ]),
          IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
        ]),
        "required": .array([.string("updates")]),
      ]),
      annotations: .init(
        readOnlyHint: false,
        destructiveHint: false,
        idempotentHint: false,
        openWorldHint: false
      )
    )
}
