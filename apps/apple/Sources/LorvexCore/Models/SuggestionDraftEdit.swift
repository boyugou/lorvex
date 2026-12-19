import Foundation

/// Held only for the life of the review sheet. A new version gets its own
/// decision ID, even when its contents happen to match the old one.
public struct SuggestionDraftEdit: Equatable, Sendable {
  public let version: String
  public let original: TaskProposal
  public var value: TaskProposal

  public init(version: String, original: TaskProposal, value: TaskProposal) {
    self.version = version
    self.original = original
    self.value = value
  }

  public var changed: Bool { value != original }

  /// Compare with the version on screen. Changes the update already
  /// incorporates need no decision and must not prompt on close.
  public func recovery(for card: TaskSuggestion) -> Self? {
    guard changed, version != card.id, let update = card.proposal else { return nil }
    let merged = applyingChanges(to: update)
    guard merged != update else { return nil }
    return Self(version: card.id, original: update, value: merged)
  }

  /// Reapply just the person's changes, never the old assistant payload.
  /// The result must go back through the editor before it can be added.
  func applyingChanges(to update: TaskProposal) -> TaskProposal {
    let before = original.draft
    let mine = value.draft
    var result = update
    if mine.title != before.title { result.draft.title = mine.title }
    if mine.notes != before.notes { result.draft.notes = mine.notes }
    if mine.priority != before.priority { result.draft.priority = mine.priority }
    if mine.listID != before.listID { result.draft.listID = mine.listID }
    if mine.estimatedMinutes != before.estimatedMinutes { result.draft.estimatedMinutes = mine.estimatedMinutes }
    if mine.availableFrom != before.availableFrom { result.draft.availableFrom = mine.availableFrom }
    if mine.plannedDate != before.plannedDate { result.draft.plannedDate = mine.plannedDate }
    if mine.plannedTime != before.plannedTime { result.draft.plannedTime = mine.plannedTime }
    if result.draft.plannedDate == nil { result.draft.plannedTime = nil }
    if mine.recurrence != before.recurrence { result.draft.recurrence = mine.recurrence }
    if mine.dueDate != before.dueDate {
      // The editor only lets people change a one-off deadline. Never
      // attach a new repeat to an independently chosen first day.
      result.draft.dueDate = mine.dueDate
      result.draft.recurrence = mine.recurrence
    }
    // These controls only support removals. Preserve newly proposed
    // items and never resurrect a step or reminder the update removed.
    if mine.tags != before.tags, update.draft.tags != nil {
      result.draft.tags = Self.removingDeleted(
        from: update.draft.tags ?? [], old: before.tags ?? [], kept: mine.tags ?? [])
    }
    if mine.dependsOn != before.dependsOn, update.draft.dependsOn != nil {
      result.draft.dependsOn = Self.removingDeleted(
        from: update.draft.dependsOn ?? [], old: before.dependsOn ?? [], kept: mine.dependsOn ?? [])
    }
    result.checklist = Self.removingDeleted(from: update.checklist, old: original.checklist, kept: value.checklist)
    // Replacing an instant removes the old one and contributes a personal
    // time. Keep independent additions by the assistant. If both chose the
    // same time, the updated card already contains the edit.
    result.reminders = Self.removingDeleted(from: update.reminders, old: original.reminders, kept: value.reminders)
    var known = Set(original.reminders + result.reminders)
    for time in value.reminders where known.insert(time).inserted {
      result.reminders.append(time)
    }
    return result
  }

  private static func removingDeleted<T: Hashable>(from latest: [T], old: [T], kept: [T]) -> [T] {
    guard old != kept else { return latest }
    var remaining = old.reduce(into: [T: Int]()) { $0[$1, default: 0] += 1 }
    for item in kept { remaining[item, default: 0] -= 1 }
    return latest.filter { item in
      guard remaining[item, default: 0] > 0 else { return true }
      remaining[item, default: 0] -= 1
      return false
    }
  }
}

/// Reminders are absolute instants. A change to a task's planned time
/// alone never moves them. Check again when a time passes during review.
public struct SuggestionReminderReview: Equatable, Sendable {
  public enum Problem: Sendable {
    case expired, duplicate, limit

    public var message: String {
      switch self {
      case .expired:
        String(
          localized: "suggestion.reminder.expired", defaultValue: "Choose a future time or remove this reminder.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .duplicate:
        String(
          localized: "suggestion.reminder.duplicate", defaultValue: "Another reminder is set for this time.",
          table: "Localizable", bundle: CoreL10n.bundle)
      case .limit:
        String(
          localized: "suggestion.reminder.limit", defaultValue: "Keep up to 50 reminders.",
          table: "Localizable", bundle: CoreL10n.bundle)
      }
    }
  }

  public private(set) var problems: [Int: Problem] = [:]
  public private(set) var nextExpiry: Date?

  /// Sleep only until the next reminder, with no repeating timer.
  @MainActor public static func observe(_ times: [Date], update: (Date) -> Void) async {
    guard !times.isEmpty else { return }
    while !Task.isCancelled {
      let now = Date()
      update(now)
      guard let next = Self(times, now: now).nextExpiry else { return }
      do { try await Task.sleep(for: .seconds(next.timeIntervalSince(now))) } catch { return }
    }
  }

  public init(_ times: [Date], now: Date) {
    var seen = Set<Date>()
    for (index, time) in times.enumerated() {
      if index >= 50 {
        problems[index] = .limit
      } else if time <= now {
        problems[index] = .expired
      } else if !seen.insert(time).inserted {
        problems[index] = .duplicate
      } else {
        nextExpiry = min(nextExpiry ?? time, time)
      }
    }
  }
}
