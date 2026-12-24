import Foundation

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
    // Leave the next line's number or opening words out of a clipped passage.
    let limit = text.index(start, offsetBy: maxCharacters, limitedBy: wanted) ?? wanted
    var end = limit
    if rest < limit, limit < text.endIndex, let half = text.index(rest, offsetBy: context / 2, limitedBy: limit),
      let newline = text[half..<limit].lastIndex(where: \.isNewline)
    {
      end = newline
    }
    return (start > text.startIndex ? "…" : "") + text[start..<end] + (end < text.endIndex ? "…" : "")
  }

  /// A local change in an already bounded excerpt. Leave a wholesale rewrite in
  /// ordinary type. Compare characters so emoji and combining marks stay intact.
  static func change(in text: String, comparedWith other: String) -> Range<String.Index>? {
    let prefix = zip(text, other).prefix(while: { $0 == $1 }).count
    let remaining = text.dropFirst(prefix)
    let suffix = zip(remaining.reversed(), other.dropFirst(prefix).reversed()).prefix(while: { $0 == $1 }).count
    let middle = remaining.dropLast(suffix)
    guard let first = middle.firstIndex(where: { !$0.isWhitespace }),
      let last = middle.lastIndex(where: { !$0.isWhitespace })
    else { return nil }

    // Show “mornings” and “evenings”, not just “morn” and “even”.
    var change = first..<text.index(after: last)
    let whole = text.startIndex..<text.endIndex
    text.enumerateSubstrings(in: whole, options: [.byWords, .substringNotRequired]) { _, word, _, stop in
      if word.lowerBound >= change.upperBound { stop = true }
      if word.overlaps(change) {
        change = min(word.lowerBound, change.lowerBound)..<max(word.upperBound, change.upperBound)
      }
    }
    return change == whole ? nil : change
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
