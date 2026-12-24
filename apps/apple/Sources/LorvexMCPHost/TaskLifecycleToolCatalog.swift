import MCP

extension TaskMutationToolCatalog {
  static let completeTaskTool = Tool(
    name: "complete_task",
    title: "Complete Task",
    description:
      "Mark a task as completed. For recurring tasks, also spawns the next occurrence in the series. Returns the updated task.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "id": .object([
          "type": .string("string"),
          "description": .string("Task id"),
        ]),
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("id")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )

  static let cancelTaskTool = Tool(
    name: "cancel_task",
    title: "Cancel Task",
    description:
      "Soft-delete a task (status=cancelled). For recurring tasks, cancels this occurrence and spawns the next one — the series continues. It also removes the task's dependency links in both directions; reopen_task does not restore them. Prefer cancel_task over update_task for status transitions. Returns the updated task.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "id": .object([
          "type": .string("string"),
          "description": .string("Task id"),
        ]),
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("id")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: true,
      idempotentHint: false,
      openWorldHint: false
    )
  )

  static let reopenTaskTool = Tool(
    name: "reopen_task",
    title: "Reopen Task",
    description:
      "Reopen a completed, cancelled, or someday task (set back to open status). An open task is unchanged, and an in-progress task is un-started, as with pause_task. A completed task keeps its planned_date, planned time, and defer_count, so undoing a completion puts it back where it was; a cancelled or someday task starts fresh, with its planned_date, planned time, last_deferred_at, and defer_count cleared. For completed recurring tasks, also cancels the successor it spawned; the reopen is refused when that successor has since been finished or has later occurrences. Cancelled reminders stay cancelled. Returns the updated task.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "id": .object([
          "type": .string("string"),
          "description": .string("Task id"),
        ]),
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("id")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )

  static let startTaskTool = Tool(
    name: "start_task",
    title: "Start Task",
    description:
      "Mark a task as in progress when the user begins or resumes it. Today lists started tasks first, "
      + "whatever their dates, until they are paused (pause_task), deferred or finished. Only an open task "
      + "can be started: reopen a completed, cancelled or someday one first. A task waiting on unfinished "
      + "tasks is refused, and the answer names them. Starting a started task changes nothing. Reminders and "
      + "recurrence are unaffected. For how long a task has been in progress, read its last 'start' in "
      + "get_ai_changelog, which holds only what assistants did. Returns the updated task.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "id": .object([
          "type": .string("string"),
          "description": .string("Task id"),
        ]),
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("id")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )

  static let pauseTaskTool = Tool(
    name: "pause_task",
    title: "Pause Task",
    description:
      "Remove the in-progress marker (status in_progress → open), the un-start / mis-click recovery. It leaves no residue — planned_date and defer_count are preserved, so start then pause is a metadata no-op. Only an in-progress task can be paused; calling it on an already-open task is a no-op. Pausing does not cancel or defer the task; it stays actionable, and it stays on today's list only when its day (planned_date, else due_date) is today or earlier. To move a started task to a later day, call defer_task, which pauses it too. Returns the updated task.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "id": .object([
          "type": .string("string"),
          "description": .string("Task id"),
        ]),
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("id")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )

  static let deferTaskTool = Tool(
    name: "defer_task",
    title: "Defer Task",
    description:
      "Move a task to a later day: it leaves today's list and is back on until_date. Sets planned_date, "
      + "pauses a started task, clears the planned time, moves pending reminders by as many days and adds "
      + "one to defer_count. due_date stays, so a task past its deadline still reads as late. To hide a task "
      + "until a date without counting a deferral, set available_from instead. structured_reason is kept in "
      + "last_defer_reason. A free-text reason is kept in this defer's history (get_task's defer_history), "
      + "not in ai_notes. Returns the updated task with a defer_note echoing that reason and moved_to: the "
      + "day's date, weekday and all_day_events when there are any. One can mean a day off.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "id": .object([
          "type": .string("string"),
          "description": .string("Task id"),
        ]),
        "until_date": .object([
          "type": .string("string"),
          "description": .string("The day to move the task to, YYYY-MM-DD. It must be after today."),
        ]),
        "reason": .object([
          "type": .string("string"),
          "description": .string(
            "Optional free-text reason for this defer. Echoed back as defer_note and persisted onto this defer's changelog entry, surfaced read-only in get_task's defer_history. It is not written to ai_notes; use set_task_ai_notes when the task's assistant context should change."
          ),
        ]),
        "structured_reason": .object([
          "type": .string("string"),
          "enum": .array([
            .string("not_today"), .string("blocked"), .string("low_energy"),
            .string("needs_breakdown"), .string("needs_info"),
          ]),
          "description": .string(
            "Why the task moves, for spotting patterns. Leave it out when none of these is the reason, such as illness: a deferral without one clears last_defer_reason."
          ),
        ]),
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("id"), .string("until_date")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )

  static let setTaskSomedayTool = Tool(
    name: "set_task_someday",
    title: "Set Task Someday",
    description:
      "Park a task in the GTD Someday/Maybe bucket (status=someday). Use for low-priority backlog the user wants tracked but not actionable now; the assistant can resurface it when free time appears. The task keeps its list, due date, and other fields — status is orthogonal to list membership. Reopen it later with reopen_task. Returns the updated task.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "id": .object([
          "type": .string("string"),
          "description": .string("Task id"),
        ]),
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("id")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )

  static let permanentDeleteTaskTool = Tool(
    name: "permanent_delete_task",
    title: "Permanent Delete Task",
    description:
      "Hard-delete a task and all its child rows (reminders, checklist items, tags, dependencies) from the database, emitting a sync tombstone so the deletion propagates to other devices. It does not erase the task's existing activity-log entries; the deletion's own entry keeps the task's last state (up to 4,000 bytes) until audit retention prunes it. There is no undo: the user can only bring back a copy from an earlier daily backup, under Settings > Daily Backups > Recover Deleted Items in Lorvex. cancel_task keeps the record instead. Fails unless the task has already been archived with archive_task: this two-step guard ensures a single call can never destroy live data, so archive first, then permanent-delete. Use only when the task should never have existed. Returns {deleted, id, previous} where previous is the removed task object (null on a no-op).",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "id": .object([
          "type": .string("string"),
          "description": .string("Task id to permanently delete"),
        ]),
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("id")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: true,
      idempotentHint: true,
      openWorldHint: false
    )
  )

  static let archiveTaskTool = Tool(
    name: "archive_task",
    title: "Archive Task",
    description:
      "Move a task to the Trash (soft delete) by stamping archived_at. The task is hidden from active views but fully preserved and reversible — restore it with unarchive_task, or the person can, on every device, under Settings > Daily Backups > Recover Deleted Items. This is the first step of the two-step permanent-delete flow: permanent_delete_task only removes a task that has been archived first, so a single call can never destroy live data. To merely mark work abandoned while keeping it visible, prefer cancel_task. Returns the task with archived: true.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "id": .object([
          "type": .string("string"),
          "description": .string("Task id to move to the Trash"),
        ]),
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("id")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )

  static let unarchiveTaskTool = Tool(
    name: "unarchive_task",
    title: "Unarchive Task",
    description:
      "Restore a task from the Trash by clearing archived_at — the inverse of archive_task. The task reappears in active views with its prior content intact. Errors if the task is not currently archived. Returns the task with archived: false.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "id": .object([
          "type": .string("string"),
          "description": .string("Task id to restore from the Trash"),
        ]),
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("id")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )
}
