import AppIntents
import LorvexCore

extension LorvexTaskIntentRunner {
  /// ``LorvexSystemIntentRunner/currentOccurrence(of:dueOnly:core:)`` for an
  /// intent.
  public static func currentOccurrence(
    of id: LorvexTask.ID,
    dueOnly: Bool,
    core: any LorvexCoreServicing = LorvexCoreRuntimeFactory.makeForAppIntent()
  ) async throws -> LorvexTask {
    try await LorvexIntentFailure.rewording(core: core) {
      try await LorvexSystemIntentRunner.currentOccurrence(of: id, dueOnly: dueOnly, core: core)
    }
  }

  /// The ids of the occurrences a stored selection stands for now, in its order.
  static func currentOccurrenceIDs(
    of ids: [LorvexTask.ID],
    dueOnly: Bool,
    core: any LorvexCoreServicing
  ) async throws -> [LorvexTask.ID] {
    var current: [LorvexTask.ID] = []
    for id in ids {
      do {
        let task = try await LorvexSystemIntentRunner.currentOccurrence(
          of: id, dueOnly: dueOnly, core: core)
        // Two occurrences of one series stand for the same task now.
        if !current.contains(task.id) { current.append(task.id) }
      } catch LorvexCoreError.taskNotFound {
        // The batch reports a missing task among the skipped ones.
        current.append(id)
      }
    }
    return current
  }

  /// What an intent answers when the task it was given is finished and has no
  /// occurrence to move on to; `nil` for a task it can act on.
  static func finishedReply(for task: LorvexTask) -> LocalizedStringResource? {
    switch task.status {
    case .completed:
      LocalizedStringResource(
        "system.task.already_done.dialog", defaultValue: "“\(task.title)” is already done.",
        table: "Localizable", bundle: SystemL10n.bundle)
    case .cancelled:
      LocalizedStringResource(
        "system.task.already_canceled.dialog", defaultValue: "“\(task.title)” was cancelled.",
        table: "Localizable", bundle: SystemL10n.bundle)
    case .open, .inProgress, .someday: nil
    }
  }
}
