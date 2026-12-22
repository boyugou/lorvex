import Foundation

/// Taking back a completion or a cancellation. Finishing a task cancels its
/// reminders, a cancellation also drops what it waits on and its plan, and a
/// reopen leaves all of that off: someone who reopens an old task starts fresh.
/// Undo is different, since the person never meant to finish the task, so a
/// surface that offers it reads the tasks first and hands them back here.
extension LorvexCoreServicing {
  /// The tasks `ids` as they stand before they are finished, for
  /// ``restoreReopenedTasks(_:now:)``. A task that cannot be read is left out,
  /// so its undo only reopens it.
  public func tasksBeforeFinishing(_ ids: [LorvexTask.ID]) async -> [LorvexTask] {
    var tasks: [LorvexTask] = []
    for id in ids {
      if let task = try? await loadTask(id: id), task.status.isActive { tasks.append(task) }
    }
    return tasks
  }

  /// Gives the just reopened `tasks` back what finishing them took: the planned
  /// day and time, the reminders still ahead of `now`, the tasks they wait on,
  /// and being started or parked in Someday. What the reopened task already has
  /// is left alone, and so is a task that is no longer open.
  ///
  /// Every task is tried. The first failure is thrown once all have been.
  public func restoreReopenedTasks(_ tasks: [LorvexTask], now: Date = Date()) async throws {
    var failure: (any Error)?
    for task in tasks {
      do { try await restoreReopenedTask(task, now: now) } catch { failure = failure ?? error }
    }
    if let failure { throw failure }
  }

  private func restoreReopenedTask(_ before: LorvexTask, now: Date) async throws {
    let reopened = try await loadTask(id: before.id)
    guard reopened.status == .open else { return }

    if let day = before.plannedDate, reopened.plannedDate == nil {
      _ = try await updateTask(
        TaskUpdateDraft(
          id: before.id, plannedDate: .set(day),
          plannedTime: before.plannedTime.map { .set($0) } ?? .unset))
    }
    let kept = Set(reopened.reminders.map(\.reminderAt))
    for reminder in before.reminders where !kept.contains(reminder.reminderAt) {
      guard let fires = TaskReminderDateTime.instant(from: reminder.reminderAt), fires > now else { continue }
      _ = try await addTaskReminder(taskID: before.id, reminderAt: reminder.reminderAt)
    }
    // A cancellation drops the dependencies, so the start goes before they come
    // back: an unfinished one refuses a start. A completion keeps them, and a
    // task that still waits on one then stays open, as the core requires.
    switch before.status {
    case .inProgress:
      if try await blockedTaskIDs(among: [before.id]).isEmpty { _ = try await startTask(id: before.id) }
    case .someday: _ = try await markTaskSomeday(id: before.id)
    default: break
    }
    // One prerequisite that can no longer be waited on, archived or cancelled
    // since, would refuse the whole set.
    var dependencies = reopened.dependsOn
    for id in before.dependsOn where !dependencies.contains(id) {
      if let task = try? await loadTask(id: id), task.archivedAt == nil, task.status != .cancelled {
        dependencies.append(id)
      }
    }
    if dependencies.count != reopened.dependsOn.count {
      _ = try await updateTask(TaskUpdateDraft(id: before.id, dependsOn: dependencies))
    }
  }
}
