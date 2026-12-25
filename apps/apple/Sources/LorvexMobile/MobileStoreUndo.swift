import Foundation
import LorvexCore

/// A change just made that the Undo banner offers to take back: completing,
/// cancelling, filing tasks or editing their times. One change is on offer at a
/// time; a newer change replaces it.
struct MobileUndoOffer: Equatable, Identifiable {
  /// A fresh id per offer, so the banner restarts its timeout for a change that
  /// reads the same as the last.
  let id = UUID()
  let message: String
  let isSchedule: Bool
}

/// The words the Undo banner shows for each kind of change.
enum MobileUndoCopy {
  static var completed: String {
    String(
      localized: "undo.banner.completed", defaultValue: "Completed", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  static var cancelled: String {
    String(
      localized: "undo.banner.cancelled", defaultValue: "Cancelled", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  static var timesSaved: String {
    String(
      localized: "undo.banner.times_saved", defaultValue: "Times saved",
      table: "Localizable", bundle: MobileL10n.bundle)
  }

  static var timesCleared: String {
    String(
      localized: "undo.banner.times_cleared", defaultValue: "Times cleared",
      table: "Localizable", bundle: MobileL10n.bundle)
  }

  static var undo: String {
    String(
      localized: "undo.action", defaultValue: "Undo", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  /// "Moved 3 tasks to Reading.", pluralized through the catalog.
  static func moved(count: Int, listName: String) -> String {
    String(
      localized: "task.move.toast", defaultValue: "Moved \(count) tasks to \(listName).",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
}

extension MobileStore {
  /// Puts `message` on the Undo banner with `undo` as what its button runs,
  /// replacing any change already on offer.
  func offerUndo(_ message: String, isSchedule: Bool = false, undo: @escaping @MainActor () async -> Void) {
    undoOfferAction = undo
    lorvexAnimated(LorvexDesign.Motion.standard) {
      undoOffer = MobileUndoOffer(message: message, isSchedule: isSchedule)
    }
  }

  /// Offers to take back the completion or cancellation of `ids`. The core's
  /// reopen also cancels the next occurrence a repeating task's completion
  /// generated, so no duplicate is left behind, and `before`, the tasks as they
  /// stood, gives them back the reminders, plan, dependencies and status that
  /// finishing them took.
  func offerReopenUndo(ids: [LorvexTask.ID], before: [LorvexTask], message: String) {
    guard !ids.isEmpty else { return }
    offerUndo(message) { [weak self] in await self?.reopenTasksForUndo(ids, before: before) }
  }

  private func reopenTasksForUndo(_ ids: [LorvexTask.ID], before: [LorvexTask]) async {
    var restoreError: (any Error)?
    let didReopen = await mutateTaskReturningToday(affectedIDs: ids, changesSearch: true) {
      let reopened = try await core.batchReopenTasks(ids: ids).snapshot
      guard !before.isEmpty else { return reopened }
      // The reopen is stored, so a restore that fails is presented after the
      // reopened tasks are shown.
      do { try await core.restoreReopenedTasks(before) } catch { restoreError = error }
      return await todayAfterCommittedMutation(source: "ios.task.undo.reconcile")
    }
    guard didReopen else { return }
    feedbackProvider.playFeedback(.taskReopened)
    if let restoreError { await presentUserFacingError(restoreError) }
  }

  /// Offers to file the `movedCount` tasks just moved into `listID` back into
  /// the lists they came from (`back`, one step per list).
  func offerListMoveUndo(back: [TaskListMoveStep], movedCount: Int, toListID listID: LorvexList.ID) {
    let listName =
      lists?.lists.first { $0.id == listID }?.displayName ?? LorvexListNaming.localizedInboxName
    offerUndo(MobileUndoCopy.moved(count: movedCount, listName: listName)) { [weak self] in
      for step in back { await self?.fileTasks(step.ids, toListID: step.listID) }
    }
  }

  /// Runs the offered undo and takes the banner down. The offer clears first,
  /// so a second tap on the banner while the undo runs does nothing. A task
  /// write still running (another row completed a moment later) would make the
  /// undo's own write refuse to start, so the undo waits for it to end.
  func performUndoOffer() async {
    guard let action = undoOfferAction else { return }
    dismissUndoOffer()
    await waitUntilTaskMutationsSettle()
    await action()
  }

  /// Takes the banner down without undoing anything.
  func dismissUndoOffer() {
    undoOfferAction = nil
    guard undoOffer != nil else { return }
    lorvexAnimated(LorvexDesign.Motion.quick) { undoOffer = nil }
  }
}
