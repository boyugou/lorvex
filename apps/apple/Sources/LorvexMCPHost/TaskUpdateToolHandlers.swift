import Foundation
import MCP

extension ToolRegistry {
  func updateTaskResult(arguments: [String: Value]) async throws -> CallTool.Result {
    let id: String
    switch requiredTrimmedString("id", from: arguments, message: "A task id is required.", toolName: "update_task") {
    case .value(let value): id = value
    case .error(let result): return result
    }
    // An update that names no field changes nothing, so it is refused rather
    // than reported as an update and logged as one.
    if arguments.keys.allSatisfy({ $0 == "id" || $0 == "idempotency_key" }) {
      return Self.errorResult(
        code: "validation", message: "At least one field to update is required.",
        toolName: "update_task")
    }
    // `title` is optional: an absent key keeps the task's current title (the
    // bridge falls back to the loaded task), while an explicitly supplied but
    // empty/whitespace title is a validation error rather than a silent wipe.
    let title: String?
    if arguments.keys.contains("title") {
      let trimmed = arguments["title"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
      guard let trimmed, !trimmed.isEmpty else {
        return Self.errorResult(
          code: "validation",
          message: "A non-empty title is required.",
          toolName: "update_task"
        )
      }
      title = trimmed
    } else {
      title = nil
    }
    let priority: Int?
    do {
      priority = try Self.requiredPriorityNumber(from: arguments["priority"])
    } catch {
      return Self.errorResult(
        code: Self.errorCode(for: error),
        message: Self.errorMessage(for: error),
        toolName: "update_task"
      )
    }
    let tags: [String]?
    let dependsOn: [String]?
    do {
      // As for the other fields, null clears: an empty list, not "unchanged".
      tags =
        arguments["tags"]?.isNull == true
        ? [] : try StrictArgumentArray.optionalStrings(arguments["tags"], field: "tags")
      dependsOn =
        arguments["depends_on"]?.isNull == true
        ? [] : try StrictArgumentArray.optionalStrings(arguments["depends_on"], field: "depends_on")
    } catch {
      return Self.errorResult(
        code: Self.errorCode(for: error),
        message: Self.errorMessage(for: error),
        toolName: "update_task"
      )
    }

    let value: Value
    do {
      value = try await updateTaskPayload(
        id: id,
        title: title,
        priority: priority,
        tags: tags,
        dependsOn: dependsOn,
        arguments: arguments
      )
    } catch let error as TaskMutationToolStoreError {
      return notFoundResult(error, toolName: "update_task")
    }
    let returnedTitle = value.objectValue?["title"]?.stringValue ?? title ?? id
    return successResult(text: "Updated task: \(returnedTitle)", value: value)
  }
}
