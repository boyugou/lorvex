import Foundation
import LorvexCore
import MCP

extension ToolRegistry {
  func proposeDailyScheduleResult(arguments: [String: Value]) async throws -> CallTool.Result {
    let date = try await logicalDay(arguments["date"])
    let value = try await coreBridge.proposeDayTimes(
      date: date,
      options: DayTimesOptions(
        workingHoursStart: try StrictScalarArguments.optionalString(
          arguments["working_hours_start"], field: "working_hours_start"),
        workingHoursEnd: try StrictScalarArguments.optionalString(
          arguments["working_hours_end"], field: "working_hours_end"),
        includesCalendarEvents: try StrictScalarArguments.optionalBool(
          arguments["include_calendar_events"], field: "include_calendar_events") ?? true,
        keepFree: try CoreBridgeClient.keepFree(from: arguments["keep_free"]),
        taskWindows: try CoreBridgeClient.taskWindows(from: arguments["task_windows"])))
    let placed = value.objectValue?["placements"]?.arrayValue?.count ?? 0
    let unplaced = value.objectValue?["unscheduled"]?.arrayValue?.count ?? 0
    let text: String
    if placed == 0, unplaced == 0 {
      text = "No open tasks on \(date) to place; put tasks on that day first"
    } else if unplaced == 0 {
      text = "Suggested times for \(placed) task(s) on \(date)"
    } else {
      text = "Suggested times for \(placed) task(s) on \(date); \(unplaced) did not fit"
    }
    let carried = value.objectValue?["carried_over"]?.objectValue?["count"]?.intValue ?? 0
    let left =
      carried == 0
      ? ""
      : " \(carried) unfinished task(s) from earlier days are not in it (carried_over): they will be on "
        + "that day's list unless they are finished or moved first."
    return fencedReadResult(text: text + "." + left + Self.eventKitCacheCaveat(value), value: value)
  }
}
