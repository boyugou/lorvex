import MCP

extension SystemContextToolCatalog {
  static let undoAIChangeTool = Tool(
    name: "undo_ai_change",
    title: "Undo AI Change",
    description:
      "Take back an update you made to a task, calendar event, list, habit or memory, or a "
      + "task's move to another list or deferral, using its undoable entry in get_ai_changelog. Each task of a batch has its own entry. Each field still holding the value you set goes "
      + "back to its earlier value. Later edits are left in place and listed under kept, and so is a "
      + "name another active habit or memory has by now. A "
      + "deferral can restore the prior plan, defer count and last defer details, resume work "
      + "it paused when the pause is verifiable, and restore unchanged reminders whose old and new times "
      + "are both in the future. Reminders are reported as reminders.<id>. The restore is "
      + "logged and synced. A task whose earlier list was deleted or archived stays in its list. An event's dates, times, all-day flag and timezone go back "
      + "together as schedule. An update of a whole repeating event that kept its first day and pattern can be undone; occurrences it reset stay reset. A habit's cadence and target count go back together as rhythm. The entry must be from an assistant and record a complete "
      + "before-and-after. Returns {entity_type, reverted, kept} and the item under task, event, list, habit or memory. An empty "
      + "reverted means the undo made no changes.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
        "changelog_id": .object([
          "type": .string("string"),
          "description": .string("The id of the change, from get_ai_changelog."),
        ]),
      ]),
      "required": .array([.string("changelog_id")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: true,
      openWorldHint: false
    )
  )
}
