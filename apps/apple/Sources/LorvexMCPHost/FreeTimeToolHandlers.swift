import Foundation
import LorvexCore
import LorvexDomain
import MCP

extension ToolRegistry {
  func getFreeTimeResult(arguments: [String: Value]) async throws -> CallTool.Result {
    let minimum =
      try StrictScalarArguments.optionalInt(arguments["minimum_minutes"], field: "minimum_minutes") ?? 30
    guard (1...1440).contains(minimum) else {
      throw ValidationError.outOfRange(
        field: "minimum_minutes", min: 1, max: 1440, actual: Int64(minimum))
    }
    let value = try await coreBridge.freeTime(
      from: try await logicalDay(arguments["from"], field: "from"),
      to: try StrictScalarArguments.optionalString(arguments["to"], field: "to"),
      minimumMinutes: minimum,
      workingHoursStart: try StrictScalarArguments.optionalString(
        arguments["working_hours_start"], field: "working_hours_start"),
      workingHoursEnd: try StrictScalarArguments.optionalString(
        arguments["working_hours_end"], field: "working_hours_end"))
    let days = value.objectValue?["days"]?.arrayValue ?? []
    let open = days.count { $0.objectValue?["free"]?.arrayValue?.isEmpty == false }
    return fencedReadResult(
      text: "\(open) of \(days.count) day(s) have an opening of at least \(minimum) minutes."
        + Self.eventKitCacheCaveat(value),
      value: value)
  }
}

extension CoreBridgeClient {
  func freeTime(
    from: String, to: String?, minimumMinutes: Int, workingHoursStart: String?, workingHoursEnd: String?
  ) async throws -> Value {
    let report = try await service.loadFreeTime(
      from: from, through: to, minimumMinutes: minimumMinutes,
      workingHoursStart: workingHoursStart, workingHoursEnd: workingHoursEnd)
    return .object([
      "from": .string(report.days.first?.date ?? from),
      "to": .string(report.days.last?.date ?? from),
      "timezone": .string(report.timezone),
      "working_hours": Self.clockRangeValue(report.workingHours),
      "minimum_minutes": .int(minimumMinutes),
      "eventkit_cache": Self.eventKitCacheValue(report.eventKitCache),
      "days": .array(report.days.map(Self.freeDayValue(from:))),
    ])
  }

  private static func freeDayValue(from day: FreeTimeReport.Day) -> Value {
    .object([
      "date": .string(day.date),
      "weekday": weekday(of: day.date).map(Value.string) ?? .null,
      "free": .array(
        day.free.map { opening in
          .object([
            "start_time": .string(TimeOfDay.rangeBoundString(opening.lowerBound)),
            "end_time": .string(TimeOfDay.rangeBoundString(opening.upperBound)),
            "minutes": .int(opening.count),
          ])
        }),
      "free_minutes": .int(day.free.reduce(0) { $0 + $1.count }),
      "all_day_events": .array(day.allDayEvents.map { .object(["title": .string($0)]) }),
    ])
  }

  private static func clockRangeValue(_ range: Range<Int>) -> Value {
    .object([
      "start": .string(TimeOfDay.rangeBoundString(range.lowerBound)),
      "end": .string(TimeOfDay.rangeBoundString(range.upperBound)),
    ])
  }

  private static func weekday(of day: String) -> String? {
    guard let date = LorvexDateFormatters.ymdUTC.date(from: day) else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    return names[calendar.component(.weekday, from: date) - 1]
  }
}
