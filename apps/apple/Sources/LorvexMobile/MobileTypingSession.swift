/// Tells a change made elsewhere from an older draft, for a text view that has the keyboard.
///
/// Between two keystrokes SwiftUI can hand a text view the draft of a moment ago. Taking it would
/// lose what was typed since. A change by the assistant or by another device arrives the same way,
/// and leaving that out would write the old words over it with the next keystroke. The text view has
/// shown every older draft, and it has not shown a change made elsewhere.
struct MobileTypingSession {
  private var shown: Set<Int>

  init(showing text: String) { shown = [text.hashValue] }

  mutating func typed(_ text: String) { shown.insert(text.hashValue) }

  /// Whether the text view should show `text`, which its draft holds now. What it showed before is
  /// then no older draft of it any more.
  mutating func takes(_ text: String) -> Bool {
    guard !shown.contains(text.hashValue) else { return false }
    self = MobileTypingSession(showing: text)
    return true
  }
}
