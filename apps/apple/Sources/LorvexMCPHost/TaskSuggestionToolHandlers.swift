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
    let replacing = try StrictScalarArguments.optionalString(arguments["replaces_token"], field: "replaces_token")
    if arguments["replaces_token"] != nil && (replacing?.isEmpty ?? true) {
      return Self.errorResult(code: "validation", message: "Expected a replacement receipt.", toolName: "propose_task")
    }
    let token = try await coreBridge.mcpMutations.proposeTaskForMcp(
      draft: draft, checklist: spec.checklistTexts, reminders: reminders ?? [], reason: reason, reference: reference,
      replacing: replacing)
    guard let token else {
      return successResult(text: "Skipped. Do not retry.", value: .object(["offered": .bool(false)]))
    }
    return successResult(
      text: "Suggested on this Mac. No task created. Keep revision_token private.",
      value: .object(["offered": .bool(true), "revision_token": .string(token)]))
  }

  func deadlineProposalResult(arguments: [String: Value]) async throws -> CallTool.Result {
    let replaces = try StrictScalarArguments.optionalString(arguments["replaces_token"], field: "replaces_token")
    guard arguments.keys.allSatisfy({ DayPlanningToolCatalog.deadlineProperties[$0] != nil }),
      arguments["replaces_token"] == nil || replaces?.isEmpty == false,
      let taskID = try StrictScalarArguments.optionalString(arguments["task_id"], field: "task_id"),
      let before = try StrictScalarArguments.optionalString(arguments["expected_due_date"], field: "expected_due_date"),
      let after = try StrictScalarArguments.optionalString(arguments["due_date"], field: "due_date"),
      let reason = try StrictScalarArguments.optionalString(arguments["reason"], field: "reason"),
      let reference = try StrictScalarArguments.optionalString(arguments["reference"], field: "reference")
    else {
      return Self.errorResult(
        code: "validation", message: "Supply task_id, expected_due_date, due_date, reason and reference.",
        toolName: "propose_task_deadline")
    }
    let token = try await coreBridge.mcpMutations.proposeDeadlineForMcp(
      taskID: taskID, expected: before == "none" ? nil : before, proposed: after == "none" ? nil : after,
      reason: reason, reference: reference, replacing: replaces)
    guard let token else {
      return successResult(text: "Skipped. Do not retry.", value: .object(["offered": .bool(false)]))
    }
    return successResult(
      text: "Suggested on this Mac. No task changed. Keep revision_token private.",
      value: .object(["offered": .bool(true), "revision_token": .string(token)]))
  }

  func withdrawProposalResult(arguments: [String: Value]) async throws -> CallTool.Result {
    guard arguments.keys.allSatisfy({ DayPlanningToolCatalog.withdrawalProperties[$0] != nil }),
      let reference = try StrictScalarArguments.optionalString(arguments["reference"], field: "reference"),
      let token = try StrictScalarArguments.optionalString(arguments["revision_token"], field: "revision_token"),
      !token.isEmpty
    else {
      return Self.errorResult(
        code: "validation", message: "Supply only reference, revision_token and optionally idempotency_key.",
        toolName: "withdraw_task_proposal")
    }
    let withdrawn = try await coreBridge.mcpMutations.withdrawTaskProposalForMcp(reference: reference, token: token)
    return successResult(
      text: withdrawn ? "Suggestion withdrawn. No task changed." : "Skipped. Do not retry.",
      value: .object(["withdrawn": .bool(withdrawn)]))
  }
}
