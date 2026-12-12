import Foundation
import LorvexDomain

/// A check-in is addressed by habit and product-calendar day. UTC is only
/// used to transport its civil date through calendar controls.
public struct HabitCheckInDay: Identifiable, Equatable, Sendable {
  public enum Change: Sendable { case add, remove, skip, unskip }

  public let habitID: LorvexHabit.ID
  public let id: String
  public let date: Date
  public let isToday: Bool
  public let count: Int
  public let target: Int
  public let skipped: Bool
  public let periodAlreadyMet: Bool

  public init?(habit: LorvexHabit, key: String, today: String, count: Int, skipped: Bool) {
    guard key <= today, let date = LorvexDateFormatters.utcMidnight(ofDayKey: key) else { return nil }
    self.habitID = habit.id
    self.id = key
    self.date = date
    self.isToday = key == today
    self.count = count
    self.target = max(1, habit.targetCount)
    self.skipped = count == 0 && skipped
    self.periodAlreadyMet = isToday && count == 0 && LorvexHabitCheckIn.action(for: habit, basis: .period) == .none
  }

  public var isMet: Bool { count >= target }
  public var canAdd: Bool { !isMet && !periodAlreadyMet }
  public var allowsSkip: Bool { count == 0 && !periodAlreadyMet }

  public func permits(_ change: Change) -> Bool {
    switch change {
    case .add: canAdd
    case .remove: count > 0
    case .skip: allowsSkip && !skipped
    case .unskip: skipped
    }
  }

  /// The returned catalog describes this day, even when editing the past.
  public func apply(_ change: Change, using core: any LorvexHabitServicing) async throws -> HabitCatalogSnapshot? {
    guard permits(change) else { return nil }
    switch change {
    case .add, .remove:
      return try await core.adjustHabitCompletion(id: habitID, date: id, delta: change == .add ? 1 : -1)
    case .skip: return try await core.skipHabit(id: habitID, date: id)
    case .unskip: return try await core.unskipHabit(id: habitID, date: id)
    }
  }
}
