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
      result.draft.tags = Self.removingDeleted(from: update.draft.tags ?? [], old: before.tags ?? [], kept: mine.tags ?? [])
    }
    if mine.dependsOn != before.dependsOn, update.draft.dependsOn != nil {
      result.draft.dependsOn = Self.removingDeleted(
        from: update.draft.dependsOn ?? [], old: before.dependsOn ?? [], kept: mine.dependsOn ?? [])
    }
    result.checklist = Self.removingDeleted(from: update.checklist, old: original.checklist, kept: value.checklist)
    result.reminders = Self.removingDeleted(from: update.reminders, old: original.reminders, kept: value.reminders)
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
