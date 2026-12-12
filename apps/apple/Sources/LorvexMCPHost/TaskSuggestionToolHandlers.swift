import LorvexCore
import MCP

extension ToolRegistry {
  func proposeTaskResult(arguments: [String: Value]) async throws -> CallTool.Result {
    guard let title = try StrictScalarArguments.optionalString(arguments["title"], field: "title"),
      let reason = try StrictScalarArguments.optionalString(arguments["reason"], field: "reason"),
      let reference = try StrictScalarArguments.optionalString(arguments["reference"], field: "reference")
    else {
      return Self.errorResult(
        code: "validation", message: "title, reason and reference are required.", toolName: "propose_task")
    }
    guard arguments.keys.allSatisfy({ DayPlanningToolCatalog.proposalProperties[$0] != nil }) else {
      return Self.errorResult(code: "validation", message: "Unsupported proposal field.", toolName: "propose_task")
    }
    let spec = try coreBridge.taskRecordSpec(arguments: arguments, title: title, reference: reference)
    var draft = TaskCreateDraft(
      title: title, notes: spec.notes, listID: spec.listID, priority: spec.priority,
      estimatedMinutes: spec.estimatedMinutes, dueDate: spec.dueDate, plannedDate: spec.plannedDate,
      plannedTime: spec.plannedTime, availableFrom: spec.availableFrom,
      tags: spec.tags, dependsOn: spec.dependsOn)
    if let value = arguments["recurrence"] {
      do {
        guard let object = value.objectValue,
          let keys = RecurrenceRuleSchema.taskRuleProperty.objectValue?["properties"]?.objectValue,
          object.keys.allSatisfy({ keys[$0] != nil }),
          let rule = try TaskRecurrenceRule.bridgeRule(
            from: recurrenceRulePayload(from: object), requiringKnownFields: true)
        else {
          return Self.errorResult(code: "validation", message: "Invalid recurrence.", toolName: "propose_task")
        }
        draft.recurrence = rule
      } catch let error as RecurrenceRuleWireError {
        return Self.errorResult(code: "validation", message: error.message, toolName: "propose_task")
      }
    }
    let reminders = try StrictArgumentArray.optionalStrings(arguments["reminders"], field: "reminders")
    let offered = try await coreBridge.mcpMutations.proposeTaskForMcp(
      draft: draft, checklist: spec.checklistTexts, reminders: reminders ?? [], reason: reason, reference: reference)
    return successResult(
      text: offered ? "Suggested on this Mac. No task created." : "Skipped. Do not retry.",
      value: .object(["offered": .bool(offered)]))
  }
}
