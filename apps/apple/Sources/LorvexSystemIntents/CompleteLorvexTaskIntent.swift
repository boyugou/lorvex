import AppIntents

struct CompleteLorvexTaskIntent: LorvexAuthenticatedIntent {
  static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
  static let title: LocalizedStringResource = LocalizedStringResource(
    "system.task.complete.title", defaultValue: "Complete Lorvex Task", table: "Localizable", bundle: SystemL10n.bundle)
  static let description = IntentDescription(
    LocalizedStringResource(
      "system.task.complete.description", defaultValue: "Complete a Lorvex task.", table: "Localizable",
      bundle: SystemL10n.bundle))

  @Parameter(
    title: LocalizedStringResource(
      "system.task.parameter.task", defaultValue: "Task", table: "Localizable", bundle: SystemL10n.bundle))
  var task: LorvexTaskEntity

  init() {
    task = LorvexTaskEntity(id: "", title: "", status: "")
  }

  init(taskID: String) {
    task = LorvexTaskEntity(id: taskID, title: taskID, status: "")
  }

  init(task: LorvexTaskEntity) {
    self.task = task
  }

  func perform() async throws -> some IntentResult & ProvidesDialog {
    let current = try await LorvexTaskIntentRunner.currentOccurrence(of: task.id, dueOnly: true)
    if let reply = LorvexTaskIntentRunner.finishedReply(for: current) {
      return .result(dialog: IntentDialog(reply))
    }
    let taskTitle = try await LorvexTaskIntentRunner.completeTask(id: current.id)
    return .result(
      dialog: IntentDialog(
        LocalizedStringResource(
          "system.task.complete.dialog", defaultValue: "Completed \(taskTitle).",
          table: "Localizable", bundle: SystemL10n.bundle)))
  }
}
