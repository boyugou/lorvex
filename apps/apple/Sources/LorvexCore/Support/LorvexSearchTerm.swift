import Foundation
import LorvexDomain

extension String {
  /// Whether `term` occurs in this text the way Lorvex search compares text on
  /// every surface that filters already-loaded values (palette, pickers,
  /// Siri entity queries, list/habit/memory search).
  ///
  /// A term matches when `localizedStandardContains` finds it (the user's
  /// language decides case, accent, and width handling) or when its folded
  /// form (``SearchFold/fold(_:)``) occurs in the folded text. The second rule
  /// covers what the system comparison leaves apart: "lodz" in "Łódź", "di
  /// cho" in "Đi chợ", "isik" in "Işık", "orsted" in "Ørsted", "اسماء" in
  /// "أسماء", and a query typed in full-width letters ("ｔｏｄａｙ") against
  /// plain text. An empty term matches nothing.
  public func containsSearchTerm(_ term: String) -> Bool {
    guard !term.isEmpty else { return false }
    if localizedStandardContains(term) { return true }
    let needle = SearchFold.fold(term)
    return !needle.isEmpty && SearchFold.fold(self).contains(needle)
  }

  /// Highlight the first hit of each word in a visible title or description.
  /// Preserve the original spelling and treat user input as literal text.
  public func highlightingSearchTerms(_ query: String) -> AttributedString {
    var text = AttributedString(self)
    for term in Set(query.split(whereSeparator: \.isWhitespace).map(String.init)) {
      guard let match = localizedStandardRange(of: term) ?? rangeOfFoldedSearchTerm(term),
        let range = Range<AttributedString.Index>(match, in: text)
      else { continue }
      text[range].inlinePresentationIntent = .stronglyEmphasized
    }
    return text
  }

  /// Maps a match in the folded spelling back to complete characters in the original.
  /// For example, a match can start at the second "s" of a folded "ß".
  func rangeOfFoldedSearchTerm(_ term: String) -> Range<String.Index>? {
    let needle = SearchFold.fold(term)
    guard !needle.isEmpty else { return nil }
    let folded = SearchFold.fold(self)
    guard let match = folded.range(of: needle) else { return nil }

    // Compare decomposed lengths so recomposition (including Hangul) does not
    // move the offsets between the whole-string fold and the individual letters.
    let start = folded[..<match.lowerBound].decomposedStringWithCanonicalMapping.unicodeScalars.count
    let end = start + folded[match].decomposedStringWithCanonicalMapping.unicodeScalars.count
    var consumed = 0
    var cursor = startIndex
    // Skip whole stretches before the excerpt. Folding every individual character
    // on the way to a late match is expensive for long non-Latin entries.
    while let next = index(cursor, offsetBy: 128, limitedBy: endIndex) {
      let chunk = SearchFold.fold(String(self[cursor..<next]))
      let boundary = consumed + chunk.decomposedStringWithCanonicalMapping.unicodeScalars.count
      guard boundary <= start else { break }
      cursor = next
      consumed = boundary
    }
    var lower: String.Index?
    for i in self[cursor...].indices {
      let letter = self[i]
      consumed +=
        letter.isASCII
        ? 1
        : SearchFold.fold(String(letter)).decomposedStringWithCanonicalMapping.unicodeScalars.count
      if lower == nil, consumed > start { lower = i }
      if let lower, consumed >= end { return lower..<index(after: i) }
    }
    return nil
  }
}
