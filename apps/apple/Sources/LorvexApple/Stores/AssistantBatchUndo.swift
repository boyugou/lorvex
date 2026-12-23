import LorvexCore

/// What the rows of a batch say about undoing it: where each recorded change stands now, and what
/// the last "Undo All" met.
struct AssistantBatchUndo {
  typealias Outcome = AppStore.AssistantUndoOutcome

  /// Nil until the store was read once.
  private(set) var states: [String: AssistantEdit.State]?
  private var outcomes: [String: Outcome] = [:]

  /// Takes in where the changes stand. What "Undo All" said of one that stands elsewhere since, as
  /// after an undo of its own or a later edit, holds no more.
  mutating func read(_ now: [String: AssistantEdit.State]) {
    outcomes = outcomes.filter { now[$0.key] == states?[$0.key] }
    states = now
  }

  mutating func finished(_ outcomes: [String: Outcome], leaving states: [String: AssistantEdit.State]) {
    self.outcomes = outcomes
    self.states = states
  }

  func undoableCount(of ids: [String]) -> Int {
    guard let states else { return ids.count }
    return ids.count { states[$0] == .undoable }
  }

  /// Nil for a change whose row says nothing: nobody tried to undo it, or it can be undone again.
  func outcome(of id: String) -> Outcome? {
    switch states?[id] {
    case .undone: Outcome(restored: true)
    case .partlyUndone: Outcome(restored: true, kept: true)
    case .undoable, .kept, nil: outcomes[id]
    }
  }
}
