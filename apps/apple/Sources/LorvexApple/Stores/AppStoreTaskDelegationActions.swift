import Foundation
import LorvexCore

extension AppStore {
  func handOffReviewedTask(
    _ task: LorvexTask, request: String?, onCommitted: @MainActor () -> Void
  ) async -> Bool {
    guard
      let updated = await performCanonicalMutation({
        try await core.delegateReviewedTask(task, request: request)
      })
    else { return false }
    replaceTask(updated)
    onCommitted()
    await afterSelectedTaskMutation()
    return true
  }

  /// Preserve the task shown when the menu opened, even if selection changes.
  func performDelegationAction(_ action: LorvexTaskDelegationAction, reviewing task: LorvexTask) async {
    guard
      let updated = await performCanonicalMutation({
        try await core.performDelegationAction(action, reviewing: task)
      })
    else { return }
    replaceTask(updated)
    await afterSelectedTaskMutation()
  }
}
