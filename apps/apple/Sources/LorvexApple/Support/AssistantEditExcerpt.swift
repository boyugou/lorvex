/// The part of a long text that differs between the versions of an edit, with a little of what is
/// around it. A person sees what changed instead of looking for it, and notes of fifty thousand
/// characters are never laid out whole.
enum AssistantEditExcerpt {
  /// Texts that all have at most this many bytes show whole.
  static let wholeBytes = 600
  /// How many characters around the difference show, and how many in all.
  static let context = 60
  static let maxCharacters = 1_500

  /// The excerpt of `text`, one of the `versions`. Those of all versions start at the same place.
  static func excerpt(_ text: String, among versions: [String]) -> String {
    let all = (versions + [text]).map { Array($0.utf8) }
    let shortest = all.map(\.count).min() ?? 0
    guard let bytes = all.last, all.contains(where: { $0.count > wholeBytes }) else { return text }

    var same = 0
    while same < shortest, all.allSatisfy({ $0[same] == bytes[same] }) { same += 1 }
    var sameAtEnd = 0
    while sameAtEnd < shortest - same,
      all.allSatisfy({ $0[$0.count - 1 - sameAtEnd] == bytes[bytes.count - 1 - sameAtEnd] })
    { sameAtEnd += 1 }

    let difference = text.utf8.index(text.startIndex, offsetBy: same)
    let rest = text.utf8.index(text.startIndex, offsetBy: bytes.count - sameAtEnd)
    let start = start(before: difference, in: text)
    let wanted = text.index(rest, offsetBy: context, limitedBy: text.endIndex) ?? text.endIndex
    let end = text.index(start, offsetBy: maxCharacters, limitedBy: wanted) ?? wanted
    return (start > text.startIndex ? "…" : "") + text[start..<end] + (end < text.endIndex ? "…" : "")
  }

  /// Where to start reading: at a line or a word when one begins early enough to leave some context.
  private static func start(before difference: String.Index, in text: String) -> String.Index {
    guard let start = text.index(difference, offsetBy: -context, limitedBy: text.startIndex),
      start > text.startIndex, let half = text.index(start, offsetBy: context / 2, limitedBy: difference)
    else { return text.startIndex }
    let early = text[start..<half]
    guard let gap = early.lastIndex(of: "\n") ?? early.firstIndex(of: " ") else { return start }
    return text.index(after: gap)
  }
}
