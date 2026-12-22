import MCP

extension TaskChecklistToolCatalog {
  static let addItemTool = Tool(
    name: "add_task_checklist_item",
    title: "Add Task Checklist Item",
    description:
      "Append checklist steps to a task: text for one, or texts for several in order, all saved or none. Use when breaking down a task into sub-steps during planning or when the user provides a list of actions to take. Items are ordered by position (append-only; use reorder_task_checklist_items to rearrange). Returns the full updated task.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
        "task_id": .object(["type": .string("string")]),
        "text": .object(["type": .string("string"), "description": .string("One step.")]),
        "texts": .object([
          "type": .string("array"),
          "items": .object(["type": .string("string")]),
          "description": .string("Several steps in order, instead of text."),
        ]),
      ]),
      "required": .array([.string("task_id")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )

  static let toggleItemTool = Tool(
    name: "toggle_task_checklist_item",
    title: "Toggle Task Checklist Item",
    description:
      "Mark a checklist item as completed (true) or incomplete (false). Requires the item's own id (from the checklist_items array in get_task). Returns the full updated task.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        IdempotencyKeySchema.propertyName: IdempotencyKeySchema.property,
        "item_id": .object(["type": .string("string")]),
        "completed": .object(["type": .string("boolean")]),
      ]),
      "required": .array([.string("item_id"), .string("completed")]),
    ]),
    annotations: .init(
      readOnlyHint: false,
      destructiveHint: false,
      idempotentHint: false,
      openWorldHint: false
    )
  )
}
