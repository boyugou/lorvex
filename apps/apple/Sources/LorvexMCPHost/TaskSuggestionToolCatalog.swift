import MCP

extension DayPlanningToolCatalog {
  static let proposeTaskTool = Tool(
    name: "propose_task",
    title: "Suggest a Task",
    description:
      "For an authorized proactive review, suggest a high-confidence follow-up for the user to consider today. "
      + "Check existing tasks first. This only offers a card in Today on this Mac. "
      + "Only the user can accept it. No task or reminder is created. "
      + "At most three offers per day. If offered is false, stop. Never retry with a different key or create a task instead. "
      + "For an explicit instruction to create a task use create_task.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
        "title": .object([
          "type": .string("string"),
          "description": .string("A concrete action, up to 100 characters. Plain title only."),
        ]),
        "reason": .object([
          "type": .string("string"),
          "description": .string("Why today? Paraphrase the cue in up to 160 characters. Omit quotations, links and private details."),
        ]),
        "reference": .object([
          "type": .string("string"),
          "description": .string("Stable opaque key for this follow-up across runs, up to 128 characters. No personal data."),
        ]),
      ]),
      "required": .array([.string("title"), .string("reason"), .string("reference")]),
    ]),
    annotations: .init(readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false)
  )
}
