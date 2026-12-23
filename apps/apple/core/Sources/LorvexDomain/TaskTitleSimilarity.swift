/// Whether two task titles say nearly the same thing, so that a task written
/// down twice in different words can be pointed out: "Renew passport" beside
/// "passport renewal???".
///
/// This compares words, not meaning. It leans towards silence: a title that
/// shares only some words with another ("Call Sam", "Call Dana") is a
/// different task.
public enum TaskTitleSimilarity {
  /// The words of `title` in comparison form.
  public static func words(_ title: String) -> [String] { SearchFold.tokens(title) }

  /// Whether every word of the shorter title has its own counterpart in the
  /// longer one, which has at most two words more. A title of one word matches
  /// only another title of one word.
  public static func matches(_ lhs: [String], _ rhs: [String]) -> Bool {
    let (short, long) = lhs.count <= rhs.count ? (lhs, rhs) : (rhs, lhs)
    guard !short.isEmpty, long.count - short.count <= (short.count == 1 ? 0 : 2) else { return false }
    var left = long
    for word in short {
      guard
        let index = left.firstIndex(of: word) ?? left.firstIndex(where: { sameStem(word, $0) })
      else { return false }
      left.remove(at: index)
    }
    return true
  }

  /// Whether one word is the other with an ending of up to three letters
  /// ("renew", "renewal"). Short words and words with digits have to be equal.
  private static func sameStem(_ lhs: String, _ rhs: String) -> Bool {
    let (short, long) = lhs.count <= rhs.count ? (lhs, rhs) : (rhs, lhs)
    return short.count >= 4 && long.count - short.count <= 3 && long.hasPrefix(short)
      && !long.contains(where: \.isNumber)
  }
}

/// An unfinished task whose title says nearly the same as a new task's.
public struct SimilarTask: Sendable, Equatable {
  public let id: String
  public let title: String
  public let status: String
  public let listID: String

  public init(id: String, title: String, status: String, listID: String) {
    self.id = id
    self.title = title
    self.status = status
    self.listID = listID
  }
}
