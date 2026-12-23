import LorvexDomain
import LorvexStore

/// Task-intake advice generator.
///
/// Inspects a freshly-loaded enriched task row and emits lightweight nudges
/// (missing estimate, missing planned date) the assistant surfaces back to the
/// user. Tasks with a similar title are reported apart (``SimilarTasks``).
public enum TaskCreateAdvice {
  public static func buildTaskIntakeAdvice(task: JSONValue) -> [JSONValue] {
    guard case let .object(fields) = task else { return [] }
    let status: String
    if case let .string(s) = fields["status"] ?? .null { status = s } else { status = StatusName.open }

    var advice: [JSONValue] = []

    let estimateMinutes: Int64
    switch fields["estimated_minutes"] ?? .null {
    case .int(let v): estimateMinutes = v
    case .uint(let v) where v <= UInt64(Int64.max): estimateMinutes = Int64(v)
    default: estimateMinutes = 0
    }
    if status == StatusName.open && estimateMinutes <= 0 {
      advice.append(
        .object([
          "code": .string("missing_estimate"),
          "severity": .string("medium"),
          "message": .string(
            "Add an estimate if you have a confident rough time cost."),
        ]))
    }
    let plannedDateMissing: Bool
    if case .string = fields["planned_date"] ?? .null {
      plannedDateMissing = false
    } else {
      plannedDateMissing = true
    }
    if status == StatusName.open && plannedDateMissing {
      advice.append(
        .object([
          "code": .string("missing_planned_date"),
          "severity": .string("medium"),
          "message": .string(
            "Set a planned_date when you know which day you intend to work on this."),
        ]))
    }
    return advice
  }
}
