import LorvexCore

/// What Return does with a line typed in the command palette: open the best of
/// what the line finds, or write the line down as a task.
///
/// The palette's first row is the one Return runs, so this decides which rows
/// lead. Matches lead unless the line is clearly a new task. The first of these
/// that holds decides:
///
/// 1. Nothing was found, so the line is a new task.
/// 2. Something found has the whole line in its title or name, so the line is a
///    search, even when a word in it reads as a day or a repeat: "weekly
///    review" opens the task of that name.
/// 3. The line holds a detail capture reads out of it (a day, a time, a length,
///    a repeat, a list, a priority, a tag), so it is a new task.
/// 4. The line is a sentence, ``sentenceWords`` words or more, and no title or
///    name found has all of them, so it is a new task. A sentence like that
///    finds a task only because its words are spread over the notes.
/// 5. Anything else is a search.
///
/// New Task stays the last row of a search, and ⌘Return creates the task from
/// any row, so a line read the wrong way is one key from the other reading.
enum CommandPaletteIntent: Equatable {
  case open
  case create

  /// The number of words at which a line reads as a sentence. One or two words
  /// are a search even when only the notes hold them. A script written without
  /// spaces counts as one word, and finds only text that holds the whole line.
  static let sentenceWords = 3

  /// - Parameters:
  ///   - line: the typed line, trimmed.
  ///   - readsDetails: whether capture reads a detail out of the line.
  ///   - titles: the title or name of everything the line found, whichever of
  ///     its fields matched.
  init(line: String, readsDetails: Bool, found titles: [String]) {
    if titles.isEmpty {
      self = .create
    } else if titles.contains(where: { $0.containsSearchTerm(line) }) {
      self = .open
    } else if readsDetails {
      self = .create
    } else if line.split(whereSeparator: \.isWhitespace).count >= Self.sentenceWords,
      !titles.contains(where: { LorvexCatalogSearch.matches(line, fields: [$0]) })
    {
      self = .create
    } else {
      self = .open
    }
  }
}
