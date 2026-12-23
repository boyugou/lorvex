import MCP

enum TaskRecurrenceToolCatalog {
  static let setRecurrenceTool = Tool(
    name: "set_task_recurrence",
    title: "Set Task Recurrence",
    description:
      "Make a task repeat. Examples: every weekday {freq:WEEKLY,byday:[MO,TU,WE,TH,FR]}, first Monday "
      + "of the month {freq:MONTHLY,byday:[MO],bysetpos:[1]}, the 1st and 15th "
      + "{freq:MONTHLY,bymonthday:[1,15]}, the last day of the month {freq:MONTHLY,bymonthday:[-1]}. "
      + "anchor \"schedule\" (the default) keeps to the calendar. anchor \"completion\" sets the next one "
      + "INTERVAL units after the task is completed (water the plant 3 days after the last time) and "
      + "takes no by* or wkst field. The series starts on the task's due_date, or without one on its "
      + "planned_date when that is today or later, otherwise today (a planned_date that has passed moves "
      + "to today with it); the start day becomes its due_date. Completing or cancelling an occurrence "
      + "creates the next, with planned_date and available_from as many days from it as before. One set "
      + "later than the occurrence's own date was a one-time postponement and is not carried. Returns "
      + "the updated task.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "task_id": .object(["type": .string("string")]),
        "recurrence": RecurrenceRuleSchema.taskRuleProperty,
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("task_id"), .string("recurrence")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: true,
      openWorldHint: false
    )
  )

  static let removeRecurrenceTool = Tool(
    name: "remove_task_recurrence",
    title: "Remove Task Recurrence",
    description:
      "Remove the recurrence rule and skip dates from a task. On a completed or cancelled occurrence this also cancels every later occurrence that is not completed. Refused when a later occurrence is already completed: call it on the series' latest occurrence instead. Returns the updated task.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "task_id": .object(["type": .string("string")]),
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
      ]),
      "required": .array([.string("task_id")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: true,
      idempotentHint: true,
      openWorldHint: false
    )
  )

  static let addExceptionTool = Tool(
    name: "add_task_recurrence_exception",
    title: "Add Task Recurrence Exception",
    description: "Add an exception (skip) date to a recurring task. Returns the updated task.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
        "task_id": .object(["type": .string("string")]),
        "occurrence_date": .object([
          "type": .string("string"),
          "description": .string("YYYY-MM-DD occurrence to skip."),
        ]),
      ]),
      "required": .array([.string("task_id"), .string("occurrence_date")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: true,
      openWorldHint: false
    )
  )

  static let removeExceptionTool = Tool(
    name: "remove_task_recurrence_exception",
    title: "Remove Task Recurrence Exception",
    description: "Remove a previously added skip date from a recurring task. Returns the updated task.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
        "task_id": .object(["type": .string("string")]),
        "occurrence_date": .object([
          "type": .string("string"),
          "description": .string("YYYY-MM-DD occurrence to restore."),
        ]),
      ]),
      "required": .array([.string("task_id"), .string("occurrence_date")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: true,
      openWorldHint: false
    )
  )
}
