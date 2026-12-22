import MCP

/// The day-planning tools: the day's briefing and its times. Which tasks a day
/// holds is set through the task tools (`planned_date`, deferral), not here.
enum DayPlanningToolDefinitions {
  static let all: [ToolDefinition] = [
    .write(84, DayPlanningToolCatalog.setDailyBriefingTool) {
      try await $0.setDailyBriefingResult(arguments: $1)
    },
    .read(85, DayPlanningToolCatalog.proposeDailyScheduleTool) {
      try await $0.proposeDailyScheduleResult(arguments: $1)
    },
    .write(86, DayPlanningToolCatalog.saveDailyScheduleTool) {
      try await $0.saveDailyScheduleResult(arguments: $1)
    },
    .read(87, DayPlanningToolCatalog.getDailyScheduleTool) {
      try await $0.getDailyScheduleResult(arguments: $1)
    },
    .read(125, DayPlanningToolCatalog.getFreeTimeTool) {
      try await $0.getFreeTimeResult(arguments: $1)
    },
    .write(122, DayPlanningToolCatalog.proposeTaskTool) {
      try await $0.proposeTaskResult(arguments: $1)
    },
    .write(123, DayPlanningToolCatalog.withdrawProposalTool) {
      try await $0.withdrawProposalResult(arguments: $1)
    },
    .write(124, DayPlanningToolCatalog.deadlineTool) {
      try await $0.deadlineProposalResult(arguments: $1)
    },
  ]
}
