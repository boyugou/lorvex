import LorvexCore
import LorvexDomain
import MCP

extension ToolRegistry {
  func batchDeferTasksResult(arguments: [String: Value]) async throws -> CallTool.Result {
    let moves = try Self.deferralMoves(arguments)
    let taskIDs = moves.flatMap(\.taskIDs)
    guard !taskIDs.isEmpty else {
      return Self.errorResult(
        code: "validation", message: "At least one task id is required.",
        toolName: "batch_defer_tasks")
    }
    guard taskIDs.count <= MCPBatchLimits.maxItems else {
      return Self.errorResult(
        code: "validation",
        message:
          "batch_defer_tasks accepts at most \(MCPBatchLimits.maxItems) tasks per call; split larger sets across calls.",
        toolName: "batch_defer_tasks")
    }
    for move in moves {
      if let rejection = try await deferDayRejection(move.untilDate, toolName: "batch_defer_tasks") {
        return rejection
      }
    }

    let value = try await coreBridge.batchDeferTasks(
      try moves.map {
        TaskDeferralMove(ids: $0.taskIDs, until: try CoreBridgeClient.requireDate($0.untilDate, field: "until_date"))
      },
      reason: try StrictScalarArguments.optionalString(arguments["reason"], field: "reason"),
      structuredReason: try StrictScalarArguments.optionalString(
        arguments["structured_reason"], field: "structured_reason")
    )

    return CallTool.Result(
      content: [
        .text(
          text: "Deferred \(value.objectValue?["count"]?.intValue ?? 0) task(s).",
          annotations: nil, _meta: nil)
      ],
      structuredContent: Optional.some(SecurityFencing.fenceValue(value)),
      isError: false
    )
  }

  /// The moves a call asks for: `task_ids` with `until_date`, or `moves` for more than one day.
  private static func deferralMoves(
    _ arguments: [String: Value]
  ) throws -> [(untilDate: String, taskIDs: [String])] {
    guard let moves = arguments["moves"], !moves.isNull else {
      return [(try untilDate(arguments, field: "until_date"), try batchTaskIDStrings(arguments))]
    }
    guard arguments["task_ids"]?.isNull != false, arguments["until_date"]?.isNull != false else {
      throw ValidationError.invalidFormat(
        field: "moves", expected: "moves alone, or task_ids with until_date", actual: "both")
    }
    guard let rows = moves.arrayValue else {
      throw ValidationError.invalidFormat(
        field: "moves", expected: "an array of {until_date, task_ids}",
        actual: StrictArgumentArray.describe(moves))
    }
    let parsed = try rows.enumerated().map { index, row in
      guard let fields = row.objectValue else {
        throw ValidationError.invalidFormat(
          field: "moves[\(index)]", expected: "{until_date, task_ids}",
          actual: StrictArgumentArray.describe(row))
      }
      return (
        untilDate: try untilDate(fields, field: "moves[\(index)].until_date"),
        taskIDs: try StrictArgumentArray.requiredStrings(
          fields["task_ids"], field: "moves[\(index)].task_ids")
      )
    }
    try StrictArgumentArray.requireUnique(parsed.flatMap(\.taskIDs), field: "moves.task_ids")
    return parsed
  }

  private static func untilDate(_ fields: [String: Value], field: String) throws -> String {
    guard let date = fields["until_date"]?.stringValue, !date.isEmpty else {
      throw ValidationError.invalidFormat(
        field: field, expected: "a YYYY-MM-DD date",
        actual: StrictArgumentArray.describe(fields["until_date"] ?? .null))
    }
    return date
  }
}
