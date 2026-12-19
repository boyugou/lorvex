import MCP

extension DayPlanningToolCatalog {
  static let proposalProperties: [String: Value] = {
    let fields: Set<String> = [
      "title", "notes", "list_id", "priority", "estimated_minutes", "due_date", "planned_date",
      "planned_start_time", "planned_end_time", "available_from", "tags", "depends_on", "checklist",
      IdempotencyKeySchema.propertyName,
    ]
    let create = TaskMutationToolCatalog.createTaskTool.inputSchema.objectValue?["properties"]?.objectValue
    var properties = (create ?? [:]).filter { fields.contains($0.key) }
    properties["recurrence"] = RecurrenceRuleSchema.taskRuleProperty
    properties["reminders"] = .object([
      "type": .string("array"), "items": .object(["type": .string("string")]),
      "description": .string(
        "Future local YYYY-MM-DDTHH:MM times or RFC 3339 instants. Only when explicitly supported by the cue."),
    ])
    properties["reason"] = .object([
      "type": .string("string"),
      "description": .string(
        "Why this is worth doing. Paraphrase the cue in up to 160 characters. No quotations, links or private details."),
    ])
    properties["reference"] = .object([
      "type": .string("string"),
      "description": .string(
        "Stable opaque key for this follow-up across runs, up to 128 characters. No personal data."),
    ])
    properties["replaces_token"] = .object([
      "type": .string("string"),
      "description": .string(
        "For a changed commitment only, supply the latest private revision_token with the same reference and a complete replacement. Omitted fields clear. Never use the card ID."
      ),
    ])
    return properties
  }()

  static let withdrawalProperties: [String: Value] = [
    "reference": .object(["type": .string("string"), "description": .string("The original opaque proposal reference.")]
    ),
    "revision_token": .object([
      "type": .string("string"), "description": .string("Private receipt from the latest successful propose_task."),
    ]),
    IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
  ]

  static let deadlineProperties: [String: Value] = {
    var fields = proposalProperties.filter {
      ["reason", "reference", "replaces_token", IdempotencyKeySchema.propertyName].contains($0.key)
    }
    fields["task_id"] = .object(["type": "string", "description": "Exact existing task ID from get_task."])
    fields["expected_due_date"] = .object(["type": "string", "description": "Current YYYY-MM-DD or none if undated."])
    fields["due_date"] = .object(["type": "string", "description": "New YYYY-MM-DD or none to remove the deadline."])
    return fields
  }()

  static let deadlineTool = Tool(
    name: "propose_task_deadline",
    title: "Suggest a Deadline Change",
    description: "For an inferred change to a known active, nonrecurring task, check get_task first. "
      + "Offer just the changed deadline for review on Mac. Leave the plan and reminders alone. "
      + "Give evidence in reason. Keep revision_token private. Use the latest receipt to revise the same "
      + "suggestion or withdraw_task_proposal to retire it. If skipped, stop. Never substitute a write or another task.",
    inputSchema: .object([
      "type": "object", "properties": .object(deadlineProperties),
      "required": .array(["task_id", "expected_due_date", "due_date", "reference", "reason"]),
    ]),
    annotations: .init(readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false)
  )

  static let withdrawProposalTool = Tool(
    name: "withdraw_task_proposal",
    title: "Withdraw a Task Suggestion",
    description: "Retire your pending suggestion when the commitment disappears or is already handled. "
      + "Never changes a saved task. A false result is final. Do not try another reference.",
    inputSchema: .object([
      "type": .string("object"), "properties": .object(withdrawalProperties),
      "required": .array([.string("reference"), .string("revision_token")]),
    ]),
    annotations: .init(readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false)
  )

  static let proposeTaskTool = Tool(
    name: "propose_task",
    title: "Suggest a Task",
    description:
      "For authorized proactive review, offer a high-confidence commitment the user owns. Check existing tasks first. "
      + "Use a short action title (100 characters max). Leave dates absent unless known. Group related steps in checklist. "
      + "For a series, give the first actual occurrence as due_date or planned_date, e.g. Wednesday with {freq:WEEKLY,byday:[WE]}. "
      + "Only the user can accept on this Mac. No task or reminder exists until then. If offered is false, stop. "
      + "Keep the latest revision_token private for replacement or withdrawal. "
      + "Never retry with a different key or substitute create_task. For an explicit capture request use create_task.",
    inputSchema: .object([
      "type": .string("object"), "properties": .object(proposalProperties),
      "required": .array([.string("title"), .string("reason"), .string("reference")]),
    ]),
    annotations: .init(readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false)
  )
}
