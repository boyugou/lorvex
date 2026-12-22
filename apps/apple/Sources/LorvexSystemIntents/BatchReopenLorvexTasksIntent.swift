import AppIntents

struct BatchReopenLorvexTasksIntent: LorvexAuthenticatedIntent {
  static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
  static let title: LocalizedStringResource = LocalizedStringResource(
    "system.task.batch.reopen.title", defaultValue: "Batch Reopen Lorvex Tasks", table: "Localizable",
    bundle: SystemL10n.bundle)
  static let description = IntentDescription(
    LocalizedStringResource(
      "system.task.batch.reopen.description", defaultValue: "Reopen multiple Lorvex tasks by ID.", table: "Localizable",
      bundle: SystemL10n.bundle))

  @Parameter(
    title: LocalizedStringResource(
      "system.task.batch.parameter.tasks", defaultValue: "Tasks", table: "Localizable", bundle: SystemL10n.bundle),
    optionsProvider: LorvexFinishedTaskOptionsProvider())
  var tasks: [LorvexTaskEntity]

  init() {
    tasks = []
  }

  init(tasks: [LorvexTaskEntity]) {
    self.tasks = tasks
  }

  func perform() async throws -> some IntentResult & ProvidesDialog {
    let result = try await LorvexTaskIntentRunner.batchReopenTasks(taskIDs: tasks.map(\.id))
    return .result(
      dialog: IntentDialog(
        LocalizedStringResource(
          "system.task.batch.reopen.dialog",
          defaultValue:
            "Reopened \(result.changedIDs.count) tasks; skipped \(result.skipped.count) tasks.",
          table: "Localizable",
          bundle: SystemL10n.bundle)))
  }
}

/// The completed and cancelled tasks, which the task entity's own suggestions
/// leave out. The parameter keeps the task entity, so a shortcut can still pass
/// it the tasks another action found.
struct LorvexFinishedTaskOptionsProvider: DynamicOptionsProvider {
  func results() async throws -> [LorvexTaskEntity] {
    try await LorvexReopenableTaskEntityQuery().suggestedEntities().map {
      LorvexTaskEntity(id: $0.id, title: $0.title, status: $0.status)
    }
  }
}
