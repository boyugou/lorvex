import Foundation
import LorvexCore
import OSLog

private let dependencyEditLog = Logger(
  subsystem: "com.lorvex.app",
  category: "task-dependency")

extension AppStore {
  /// The task-detail draft's dependencies as an ordered, de-duplicated list of
  /// task IDs, projected over the same `taskDetailDependsOnText` the save path
  /// serializes. Reading parses the text; writing re-serializes it as a
  /// comma-separated string. Task IDs contain no comma / newline / tab, so the
  /// round-trip is lossless and both the dirty check
  /// (`parsedTaskDetailDependencies != task.dependsOn`) and the draft fingerprint
  /// (which hashes `taskDetailDependsOnText`) keep their existing semantics — the
  /// dependencies editor drives the identical save contract the raw text field
  /// did.
  var taskDetailDependencies: [LorvexTask.ID] {
    get { parsedTaskDetailDependencies }
    set { taskDetailDependsOnText = newValue.joined(separator: ", ") }
  }

  /// Candidate tasks for the dependency picker. An empty query lists actionable
  /// (open + in-progress) tasks; a non-empty query runs the core text search.
  /// `excludedIDs` (self, already-selected dependencies, and any cycle-creating
  /// task) are dropped from the results. A type-ahead read must never raise a
  /// blocking error banner, so a lookup failure degrades to an empty result and
  /// is logged rather than thrown.
  func dependencyCandidates(
    matching query: String,
    excluding excludedIDs: Set<LorvexTask.ID>
  ) async -> [LorvexTask] {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    do {
      let tasks: [LorvexTask]
      if trimmed.isEmpty {
        tasks = try await core.listTasks(
          status: LorvexTask.Status.actionableFilter,
          listID: nil, priority: nil, text: nil, limit: 50, offset: 0
        ).tasks
      } else {
        tasks = try await core.searchTasks(
          query: trimmed, status: "all", limit: 50, offset: 0
        ).tasks
      }
      return tasks.filter { !excludedIDs.contains($0.id) }
    } catch {
      dependencyEditLog.error(
        "dependencyCandidates lookup failed: \(error.localizedDescription, privacy: .private)"
      )
      return []
    }
  }

  /// Resolves dependency IDs to their tasks for title display, preferring the
  /// loaded task pools and falling back to a single-task core load for any ID not
  /// present there. An ID that resolves to nothing (a deleted or archived target
  /// the core no longer returns) is simply omitted, and the row for it renders as
  /// an "unavailable" placeholder that is still removable.
  func dependencyTasks(for ids: [LorvexTask.ID]) async -> [LorvexTask] {
    var resolved: [LorvexTask] = []
    for id in ids {
      if let task = taskForDetailDraft(id: id) {
        resolved.append(task)
      } else if let task = try? await core.loadTask(id: id) {
        resolved.append(task)
      }
    }
    return resolved
  }

  /// The ids of `tasks` that wait on an unfinished task
  /// (``LorvexTaskServicing/blockedTaskIDs(in:)``), or none when the read
  /// fails: the rows then go unmarked rather than the list failing over a
  /// mark.
  func blockedTaskIDs(in tasks: [LorvexTask]) async -> Set<LorvexTask.ID> {
    (try? await core.blockedTaskIDs(in: tasks)) ?? []
  }

  /// Records the title of the one task the draft waits on, reading it from
  /// the store when no loaded list holds it, so the Waits on row names it
  /// wherever the detail was opened from (``taskDetailWaitsOnTitle``). The
  /// task detail calls this whenever the draft's dependencies change and
  /// whenever the store re-reads task data, so a renamed task shows its new
  /// title. A draft that waits on several tasks or none records nothing.
  func refreshTaskDetailDependencyTitles() async {
    let ids = taskDetailDependencies
    guard ids.count == 1 else {
      taskDetailStorage.dependencyTitlesByID = [:]
      return
    }
    let title: String?
    if let loaded = taskForDetailDraft(id: ids[0]) {
      title = loaded.title
    } else {
      title = try? await core.loadTask(id: ids[0]).title
      // The draft may have changed while the read was in flight.
      guard taskDetailDependencies == ids else { return }
    }
    taskDetailStorage.dependencyTitlesByID = title.map { [ids[0]: $0] } ?? [:]
  }

  /// Re-reads whether the selected task is held up, with the core's own test
  /// (``LorvexTaskServicing/blockedTaskIDs(among:)``), and records the answer
  /// in ``heldUpTaskID``. Only an open task that waits on something is read;
  /// any other selection clears it. The task detail calls this whenever the
  /// selection, its dependencies, or the store's task data change
  /// (``taskDataGeneration``).
  func refreshSelectedTaskStartGate() async {
    guard let task = selectedTask, task.status == .open, !task.dependsOn.isEmpty else {
      heldUpTaskID = nil
      return
    }
    let isHeldUp = await blockedTaskIDs(in: [task]).contains(task.id)
    // The selection may have moved on while the read was in flight.
    guard selectedTaskID == task.id else { return }
    heldUpTaskID = isHeldUp ? task.id : nil
  }

  /// Whether `task` is open but cannot start, because a task it waits on is
  /// unfinished, as far as the store has read (``isBlocked(_:)``, the core's
  /// own test). Every Start control and the Start Task command offer Start
  /// only when this is false.
  func startIsHeldUp(for task: LorvexTask) -> Bool {
    task.status == .open && isBlocked(task)
  }

  /// The tasks `taskID`'s dependency picker leaves out because waiting on them
  /// would close a circle: `taskID` itself and every task that already waits
  /// on it (``LorvexTaskServicing/taskIDsWaiting(on:)``). A failed read leaves
  /// out only `taskID`; the core still refuses a circle when the change is
  /// saved.
  func dependencyCycleExclusions(for taskID: LorvexTask.ID) async -> Set<LorvexTask.ID> {
    ((try? await core.taskIDsWaiting(on: taskID)) ?? []).union([taskID])
  }
}
