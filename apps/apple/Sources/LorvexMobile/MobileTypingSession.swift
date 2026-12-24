/// A focused field owns its keystrokes. SwiftUI can deliver a binding value
/// from several keystrokes ago. Apply each change adopted by the draft once,
/// even if its words happen to match an earlier local edit.
struct MobileTypingSession {
  private var displayedRevision = 0

  mutating func takes(revision: Int, focused: Bool) -> Bool {
    guard revision >= displayedRevision else { return false }
    if focused && revision == displayedRevision { return false }
    displayedRevision = revision
    return true
  }
}
