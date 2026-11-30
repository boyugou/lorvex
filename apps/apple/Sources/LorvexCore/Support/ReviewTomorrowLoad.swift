/// Keeps the user's choices while the planner reloads its tasks. Moving beyond
/// a deadline requires choosing the row with that deadline visible.
public struct ReviewTomorrowSelection {
  private let day: String
  private var checked: [String: ReviewTaskSummary] = [:]

  public init(movingTo day: String, tasks: [ReviewTaskSummary], suggestedIDs: Set<String>? = nil) {
    self.day = day
    for task in tasks where suggestedIDs?.contains(task.id) != false {
      if task.dueDate.map({ $0 >= day }) ?? true { checked[task.id] = task }
    }
  }

  public subscript(task: ReviewTaskSummary) -> Bool {
    get {
      guard let choice = checked[task.id] else { return false }
      return choice.acceptsDeadline(task.dueDate, movingTo: day)
    }
    set { checked[task.id] = newValue ? task : nil }
  }
}

extension ReviewTaskSummary {
  /// A newer deadline matters to this choice only when moving would miss it.
  func acceptsDeadline(_ current: String?, movingTo day: String) -> Bool {
    guard let current, current < day else { return true }
    return current == dueDate
  }
}

/// The destination day with the chosen unfinished tasks added to its load.
public struct ReviewTomorrowLoad {
  public let meetingMinutes: Int
  public let existingMinutes: Int
  public let selectedMinutes: Int
  public let unknownCount: Int
  public var plannedMinutes: Int { meetingMinutes + existingMinutes + selectedMinutes }

  public init(agenda: LorvexAgendaDay, window: Range<Int>, selected: [ReviewTaskSummary]) {
    let input = LorvexWeekLoad.DayInput(key: agenda.key, events: agenda.events, tasks: agenda.tasks)
    let load = LorvexWeekLoad.build(days: [input], todayKey: agenda.key,
      workStart: window.lowerBound, workEnd: window.upperBound).days[0]
    meetingMinutes = load.meetingMinutes
    existingMinutes = load.taskMinutes
    let estimates = selected.compactMap(\.estimatedMinutes)
    selectedMinutes = estimates.reduce(0, +)
    unknownCount = selected.count - estimates.count + agenda.tasks.filter {
      $0.estimatedMinutes == nil && $0.time(on: agenda.key) == nil
    }.count
  }
}
