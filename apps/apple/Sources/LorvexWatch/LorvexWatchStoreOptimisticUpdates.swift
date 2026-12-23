import Foundation
import LorvexCore
import LorvexWidgetKitSupport

extension LorvexWatchStore {
  /// Applies a task-list mutation locally so the watch UI responds without
  /// waiting for the phone-pushed snapshot. Called only after the command is
  /// durably journaled on the watch. A later phone rejection is surfaced and
  /// retained in the delivery section until the user dismisses it.
  /// `countsToday` is false for an action taken on an earlier day than the one
  /// on screen: a task completed before midnight is not one done today.
  func applyOptimisticUpdate(for mutation: LorvexWatchMutation, countsToday: Bool = true) {
    switch mutation {
    case .completeTask(let id):
      if countsToday, tasks.contains(where: { $0.id == id }) { completedTodayCount += 1 }
      tasks.removeAll { $0.id == id }
    case .cancelTask(let id):
      tasks.removeAll { $0.id == id }
    case .deferTaskToTomorrow(let id, let plannedDate):
      guard let logicalDay, plannedDate > logicalDay else { return }
      tasks.removeAll { $0.id == id }
    case .startTask(let id):
      setStatus(.inProgress, ofTask: id)
    case .pauseTask(let id):
      setStatus(.open, ofTask: id)
    case .completeHabit(let id, let day):
      guard day == logicalDay, let index = habits.firstIndex(where: { $0.id == id }),
        !habits[index].isDoneToday
      else { break }
      let current = habits[index]
      // A check-in lifts a skip, so the updated summary carries none.
      habits[index] = WidgetSnapshot.HabitSummary(
        id: current.id, name: current.name, icon: current.icon,
        completedToday: current.completedToday + 1, target: current.target, color: current.color)
    case .captureTask:
      break
    }
  }

  /// Re-applies actions over a replica produced before the phone processed them.
  /// An ACK can travel ahead of the replica, so confirmed commands also bridge
  /// the gap while the watch can identify which operations the replica contains.
  ///
  /// A replica's terminal sequence belongs to one installation and workspace.
  /// Anything at or below it already has an outcome on the phone. Old replicas
  /// without sequence bounds use the watch's receipt time for habit check-ins.
  func reapplyPendingCommands(over snapshot: WidgetSnapshot) {
    let pending = deliveryStatus.pendingCommands
    let commands =
      snapshot.watchTerminalSequences == nil
      ? pending : deliveryStatus.appliedCommands + pending
    for command in commands {
      if let workspace = command.workspaceInstanceID,
        workspace != snapshot.workspaceInstanceID.lowercased()
      {
        continue
      }
      if let sequences = snapshot.watchTerminalSequences, let installation = command.sourceInstallID {
        guard command.sequence > (sequences[installation] ?? 0) else { continue }
      } else if case .completeHabit = command.mutation {
        guard let replicaReceivedAt, command.createdAt > replicaReceivedAt else { continue }
      }
      applyOptimisticUpdate(
        for: command.mutation,
        countsToday: snapshotDayInterval.map { command.createdAt >= $0.start } ?? true)
    }
  }

  /// Sets a task's started state and keeps Today's rule that started tasks
  /// come first, each group in its current order. The phone's next snapshot
  /// settles the exact place within the group.
  private func setStatus(_ status: LorvexTask.Status, ofTask id: LorvexTask.ID) {
    guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
    tasks[index].status = status
    tasks = tasks.filter { $0.status == .inProgress } + tasks.filter { $0.status != .inProgress }
  }
}
