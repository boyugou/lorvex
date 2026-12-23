import Foundation
import LorvexCore
import LorvexDomain
import MCP

extension CoreBridgeClient {
  func proposeDayTimes(
    date: String,
    workingHoursStart: String?,
    workingHoursEnd: String?,
    includeCalendarEvents: Bool?,
    keepFree: [Range<Int>]
  ) async throws -> Value {
    Self.dayTimesProposalValue(
      from: try await service.proposeDayTimes(
        date: date, workingHoursStart: workingHoursStart, workingHoursEnd: workingHoursEnd,
        includeCalendarEvents: includeCalendarEvents, keepFree: keepFree))
  }

  /// The `keep_free` entries (`{start_time, end_time}`) of a suggestion.
  static func keepFree(from value: Value?) throws -> [Range<Int>] {
    guard let value, value != .null else { return [] }
    guard let entries = value.arrayValue else {
      throw ValidationError.invalidFormat(
        field: "keep_free", expected: "an array of {start_time, end_time}",
        actual: StrictArgumentArray.describe(value))
    }
    return try entries.enumerated().map { index, entry in
      try timeRange(of: entry, field: "keep_free[\(index)]", expected: "an object {start_time, end_time}")
    }
  }

  /// The `start_time` and `end_time` of one entry of an array argument.
  private static func timeRange(of entry: Value, field: String, expected: String) throws -> Range<Int> {
    guard let object = entry.objectValue else {
      throw ValidationError.invalidFormat(
        field: field, expected: expected, actual: StrictArgumentArray.describe(entry))
    }
    return try clockRange(
      start: try StrictScalarArguments.string(
        object["start_time"], field: "\(field).start_time", default: ""),
      end: try StrictScalarArguments.string(object["end_time"], field: "\(field).end_time", default: ""),
      startField: "\(field).start_time", endField: "\(field).end_time")
  }

  /// `{date, timed_tasks}`: every task timed on `date`, in start order, in the
  /// compact task shape.
  func loadDayTimes(date: String) async throws -> Value {
    let tasks = try await service.loadTimedTasks(from: date, through: date)
    return .object([
      "date": .string(date),
      "timed_tasks": Self.taskValues(from: tasks, options: .compact),
    ])
  }

  /// Save `date`'s times from the raw `times` entries (`{task_id, start_time,
  /// end_time}`) and return `{date, timed_tasks, cleared_tasks}` as full task
  /// objects. Every entry is validated before anything is written.
  func saveDayTimes(date: String, times entries: [Value]) async throws -> Value {
    let times: [LorvexTaskTime] = try entries.enumerated().map { index, entry in
      let time = try Self.timeRange(
        of: entry, field: "times[\(index)]", expected: "an object {task_id, start_time, end_time}")
      let taskID = try StrictScalarArguments.string(
        entry.objectValue?["task_id"], field: "times[\(index)].task_id", default: "")
      guard !taskID.isEmpty else {
        throw ValidationError.invalidFormat(
          field: "times[\(index)].task_id", expected: "a task id", actual: "nothing")
      }
      return LorvexTaskTime(taskID: taskID, time: time)
    }
    let receipt = try await mcpMutations.saveDayTimesForMcp(date: date, times: times)
    return .object([
      "date": .string(receipt.date),
      "timed_tasks": Self.writtenTaskValues(receipt.timedTasks),
      "cleared_tasks": Self.writtenTaskValues(receipt.clearedTasks),
    ])
  }
}
