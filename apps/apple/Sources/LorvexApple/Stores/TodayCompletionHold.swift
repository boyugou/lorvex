import LorvexCore

/// The tasks completed on Today whose rows stay where they stood, drawn done,
/// until they move to Done together.
///
/// While a hold lasts, Today's column is worked out from the day with each
/// held task put back as it was when it was completed
/// (``tasksAsCompleted(_:)``): the lead and the featured place, the facts
/// line, the overbooked notice, the schedule's order and what it folds away
/// are what they were at the click, and only the held rows change, to done
/// (``shown(_:)``). Every other change to the day shows at once; a change
/// made elsewhere to a held task, such as a reopen by an assistant or another
/// device, shows when the hold ends.
/// ``AppStore/releaseTodayCompletionHold(animated:)`` ends the hold, and the
/// column then takes up the day as it is, in one change.
struct TodayCompletionHold: Equatable {
  /// How long held rows stay after the latest completion: long enough to see
  /// the check and to reach the next row before the list moves.
  static let standardDuration: Duration = .milliseconds(1_500)

  struct Row: Equatable {
    /// The task as it was when it was completed, unfinished.
    let task: LorvexTask
    /// Whether the completion's write has yet to return. Until it has, the
    /// day still lists the task as open.
    var isWriting: Bool
  }

  /// The held rows by task id.
  private(set) var rows: [LorvexTask.ID: Row] = [:]
  /// The day's tasks in the order Today had them at the latest completion,
  /// held tasks included. A held task the day no longer lists is put back
  /// where this order places it.
  private(set) var order: [LorvexTask.ID] = []

  var isEmpty: Bool { rows.isEmpty }
  var ids: Set<LorvexTask.ID> { Set(rows.keys) }
  /// Whether a held row's write has yet to return.
  var isWriting: Bool { rows.values.contains(where: \.isWriting) }

  /// Holds `task`, as it is before its completion is written. `order` is the
  /// day's tasks in the order Today has them now.
  mutating func hold(_ task: LorvexTask, order: [LorvexTask.ID]) {
    rows[task.id] = Row(task: task, isWriting: true)
    self.order = order
  }

  /// Records that the writes of `ids` returned. A row whose write failed is
  /// no longer held, so it shows its task as the day lists it again.
  mutating func finishWriting(_ ids: [LorvexTask.ID], succeeded: Bool) {
    for id in ids where rows[id] != nil {
      if succeeded { rows[id]?.isWriting = false } else { rows[id] = nil }
    }
    if rows.isEmpty { order = [] }
  }

  /// Stops holding `ids`.
  mutating func release(_ ids: some Sequence<LorvexTask.ID>) {
    for id in ids { rows[id] = nil }
    if rows.isEmpty { order = [] }
  }

  /// `tasks`, the day's tasks as the day lists them now, with each held task
  /// as it was when it was completed: in its own place where the day still
  /// lists it, and otherwise right after the nearest task before it in
  /// ``order`` that is there, or first where there is none.
  func tasksAsCompleted(_ tasks: [LorvexTask]) -> [LorvexTask] {
    guard !rows.isEmpty else { return tasks }
    var result = tasks.map { rows[$0.id]?.task ?? $0 }
    var present = Set(result.map(\.id))
    for (index, id) in order.enumerated() where !present.contains(id) {
      guard let row = rows[id] else { continue }
      var position = 0
      for earlier in order[..<index].reversed() {
        if let shown = result.firstIndex(where: { $0.id == earlier }) {
          position = shown + 1
          break
        }
      }
      result.insert(row.task, at: position)
      present.insert(id)
    }
    return result
  }

  /// `task` as its row draws it: done while it is held.
  func shown(_ task: LorvexTask) -> LorvexTask {
    guard rows[task.id] != nil else { return task }
    var done = task
    done.status = .completed
    return done
  }

  /// `item` as its row draws it: done, and no longer running, while its task
  /// is held.
  func shown(_ item: LorvexCalmToday.Item) -> LorvexCalmToday.Item {
    guard rows[item.id] != nil else { return item }
    var done = item
    done.task = shown(item.task)
    done.isRunning = false
    return done
  }
}
