import Foundation

/// One deterministic task-intake nudge surfaced after a task is captured
/// (e.g. via `batch_create_tasks` with `include_advice`). Mirrors the core
/// `TaskCreateAdvice` output: a stable `code` (`missing_estimate`,
/// `missing_planned_date`), a `severity`, and a human-readable `message`.
public struct TaskIntakeAdviceItem: Sendable, Equatable {
  public let code: String
  public let severity: String
  public let message: String

  public init(code: String, severity: String, message: String) {
    self.code = code
    self.severity = severity
    self.message = message
  }
}
