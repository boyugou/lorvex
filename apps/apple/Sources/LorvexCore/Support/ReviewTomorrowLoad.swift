import Foundation
import Observation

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

/// Holds the picker open until its write commits. The action can continue
/// refreshing other views after the picker has closed. A committed submission
/// stays saving, so the closing picker keeps its spinner and disabled controls
/// while it slides away instead of offering the move again.
@MainActor @Observable
public final class ReviewTomorrowSubmission {
  public typealias Move =
    @MainActor (_ selection: [ReviewTaskSummary], _ committed: @MainActor () -> Void) async -> Void

  public private(set) var isSaving = false
  public private(set) var needsRetry = false

  public init() {}

  @discardableResult
  public func submit(
    _ selection: [ReviewTaskSummary],
    move: @escaping Move,
    dismiss: @escaping @MainActor () -> Void
  ) -> Task<Void, Never>? {
    guard !isSaving, !selection.isEmpty else { return nil }
    isSaving = true
    needsRetry = false
    return Task {
      var committed = false
      await move(selection) {
        committed = true
        dismiss()
      }
      needsRetry = !committed
      if !committed { isSaving = false }
    }
  }
}

extension ReviewTaskSummary {
  /// A newer deadline matters to this choice only when moving would miss it.
  func acceptsDeadline(_ current: String?, movingTo day: String) -> Bool {
    guard let current, current < day else { return true }
    return current == dueDate
  }
}

extension ReviewTaskChange {
  public static func unmovedNotice(for selection: [ReviewTaskSummary], changes: [ReviewTaskChange]) -> String? {
    let moved = Set(changes.map(\.id))
    let skipped = selection.filter { !moved.contains($0.id) }.map(\.title)
    return unmovedNotice(titles: skipped)
  }

  public static func unmovedNotice(titles skipped: [String]) -> String? {
    guard !skipped.isEmpty else { return nil }
    let titles = skipped.formatted(.list(type: .and))
    return String(
      localized: "review.plan.not_moved", defaultValue: "Not moved: \(titles)",
      table: "Localizable", bundle: CoreL10n.bundle)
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
    let load = LorvexWeekLoad.build(
      days: [input], todayKey: agenda.key,
      workStart: window.lowerBound, workEnd: window.upperBound
    ).days[0]
    meetingMinutes = load.meetingMinutes
    existingMinutes = load.taskMinutes
    let estimates = selected.compactMap(\.estimatedMinutes)
    selectedMinutes = estimates.reduce(0, +)
    unknownCount =
      selected.count - estimates.count
      + agenda.tasks.filter {
        $0.delegation?.state != .assistant && $0.estimatedMinutes == nil && $0.time(on: agenda.key) == nil
      }.count
  }
}
