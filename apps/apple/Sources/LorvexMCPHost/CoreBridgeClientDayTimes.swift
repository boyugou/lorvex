import Foundation
import LorvexCore
import LorvexDomain
import MCP

extension CoreBridgeClient {
  func proposeDayTimes(date: String, options: DayTimesOptions) async throws -> Value {
    Self.dayTimesProposalValue(from: try await service.proposeDayTimes(date: date, options: options))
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

  /// The `task_windows` entries (`{task_id, start_time, end_time}`, one of the times at least) of a
  /// suggestion.
  static func taskWindows(from value: Value?) throws -> [LorvexTask.ID: Range<Int>] {
    guard let value, value != .null else { return [:] }
    let expected = "an object {task_id, start_time, end_time}"
    guard let entries = value.arrayValue else {
      throw ValidationError.invalidFormat(
        field: "task_windows", expected: "an array, each entry \(expected)",
        actual: StrictArgumentArray.describe(value))
    }
    var windows: [LorvexTask.ID: Range<Int>] = [:]
    for (index, entry) in entries.enumerated() {
      let field = "task_windows[\(index)]"
      guard let object = entry.objectValue else {
        throw ValidationError.invalidFormat(
          field: field, expected: expected, actual: StrictArgumentArray.describe(entry))
      }
      let id = try StrictScalarArguments.string(object["task_id"], field: "\(field).task_id", default: "")
      let start = try StrictScalarArguments.optionalString(object["start_time"], field: "\(field).start_time")
      let end = try StrictScalarArguments.optionalString(object["end_time"], field: "\(field).end_time")
      guard !id.isEmpty, windows[id] == nil else {
        throw ValidationError.invalidFormat(
          field: "\(field).task_id", expected: "a task named once", actual: id.isEmpty ? "none" : id)
      }
      guard start != nil || end != nil else {
        throw ValidationError.invalidFormat(field: field, expected: "start_time, end_time or both", actual: "neither")
      }
      windows[id] = try clockRange(
        start: start ?? "00:00", end: end ?? "24:00", startField: "\(field).start_time",
        endField: "\(field).end_time")
    }
    return windows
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
