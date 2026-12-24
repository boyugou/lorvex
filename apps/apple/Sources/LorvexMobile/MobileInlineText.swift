/// Words changed in place on a page that shows them, with no sheet around
/// them and no Save button: what is typed, and what the task holds.
///
/// The task can change underneath, by the assistant or on another device.
/// Words being typed win; a field nobody has touched follows the task.
struct MobileInlineText: Equatable {
  private(set) var stored: String
  var text: String
  /// Only an accepted change from outside may replace a focused editor's
  /// buffer. A local undo can make that change equal to an earlier draft.
  private(set) var externalRevision = 0
  /// Words handed over to be saved, so leaving the field and then the page
  /// saves them once.
  private var saving: String?

  init(_ stored: String) {
    self.stored = stored
    text = stored
  }

  /// Blank space at either end is no edit.
  var hasEdit: Bool { Self.trimmed(text) != Self.trimmed(stored) }

  mutating func follow(_ newValue: String) {
    let isEdited = hasEdit
    stored = newValue
    saving = nil
    if !isEdited && text != newValue {
      text = newValue
      externalRevision += 1
    }
  }

  /// The words to save when the person leaves the field, or nil when there is
  /// nothing to save. A field that cannot be empty returns to its old words.
  /// Until the task holds them the edit stands, so a failed save keeps the
  /// words on screen, and leaving the field again tries once more.
  mutating func finish(allowsEmpty: Bool) -> String? {
    guard hasEdit, allowsEmpty || !Self.trimmed(text).isEmpty else {
      text = stored
      return nil
    }
    return pause(allowsEmpty: allowsEmpty)
  }

  /// The words to save while the person may go on writing. The text stays as it is, also when it
  /// is one the field cannot keep.
  mutating func pause(allowsEmpty: Bool) -> String? {
    guard hasEdit, allowsEmpty || !Self.trimmed(text).isEmpty, saving != text else { return nil }
    saving = text
    return text
  }

  mutating func saveFailed() { saving = nil }

  /// A one-paragraph field after the text changed from `old` to `new`:
  /// a typed Return ends the editing and leaves the words alone, and the line
  /// breaks of a paste become spaces.
  ///
  /// iOS 18 types the Return into the text, sometimes in one change with the
  /// letters before it or with the word it corrects, so a single line break at
  /// the end is a Return as well.
  static func paragraph(from old: String, to new: String) -> (text: String, returned: Bool) {
    guard new.contains(where: \.isNewline) else { return (new, false) }
    if new.count == old.count + 1, new.filter({ !$0.isNewline }) == old { return (old, true) }
    let joined = new.split(whereSeparator: \.isNewline).joined(separator: " ")
    let endsInReturn = new.last?.isNewline == true && !new.dropLast().contains(where: \.isNewline)
    return (joined, endsInReturn)
  }

  private static func trimmed(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
