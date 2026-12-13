import Foundation
import Observation

/// List queues can be a schedule or a backlog. Keep the choice local to the
/// list and device, without updating tasks or changing any shared list data.
@MainActor @Observable
public final class TaskListOrdering {
  public enum Order: String, Sendable {
    case date = "list_schedule"
    case priority = "priority_due"
  }

  private static let key = "tasks.priorityFirstListIDs"
  private let defaults: UserDefaults
  private var priorityFirst: Set<LorvexList.ID>

  public init(defaults: UserDefaults) {
    self.defaults = defaults
    priorityFirst = Set(defaults.stringArray(forKey: Self.key) ?? [])
  }

  public subscript(listID: LorvexList.ID?) -> Order {
    get {
      guard let listID else { return .priority }
      return priorityFirst.contains(listID) ? .priority : .date
    }
    set {
      guard let listID, newValue != self[listID] else { return }
      if newValue == .priority {
        priorityFirst.insert(listID)
      } else {
        priorityFirst.remove(listID)
      }
      defaults.set(priorityFirst.sorted(), forKey: Self.key)
    }
  }
}
