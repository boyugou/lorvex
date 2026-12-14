import Foundation
import LorvexCore

extension AppStore {
  /// Snooze the selected task until `date` — a storage-frame day — by writing
  /// its `available_from`, which hides it from the day surfaces (Today,
  /// Upcoming, the open list) until that day arrives. Distinct from Defer, which
  /// pushes `planned_date`; snoozing leaves the planned day untouched. Pause started tasks before snoozing them.
  func snoozeSelectedTask(until date: Date) async {
    guard let id = selectedTask?.id else { return }
    await snoozeTask(id: id, until: date)
  }

  /// Snooze a specific task until `date` by writing `available_from` alone, so
  /// every other field keeps the value stored when the write lands, including
  /// one another process changed after the status check read the task. Used by
  /// the row context menu (`snoozeTask(id:until:)`) and the detail actions menu
  /// (via ``snoozeSelectedTask(until:)``). Only tasks eligible for Snooze are changed.
  func snoozeTask(id: LorvexTask.ID, until date: Date) async {
    await perform {
      let task = try await core.loadTask(id: id)
      guard task.status.canSnooze else { return }
      let updated = try await core.updateTask(TaskUpdateDraft(id: id, availableFrom: .set(date)))
      replaceTask(updated)
      var refreshed: TodaySnapshot?
      await reconcileAfterCommittedMutation(source: "macos.task.snooze.today.reconcile") {
        refreshed = try await core.loadToday()
      }
      feedbackProvider.playFeedback(.taskDeferred)
      // The task slides out of the day surfaces into the Scheduled lane, so
      // animate the today snapshot the same way a defer does.
      if let refreshed {
        lorvexAnimated(LorvexDesign.Motion.quick) { today = refreshed }
      }
      await afterSelectedTaskMutation()
      syncSelectedTaskDraft()
    }
  }
}
