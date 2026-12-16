import Foundation

/// Why a result appears when its title does not show the match:
/// the text around the first search term that nothing visible on the row
/// explains, taken from the field that holds it.
///
/// Platform-neutral so the macOS row, the command palette, and the iOS row
/// draw the same explanation. The excerpt is one line: whitespace runs and
/// line breaks in the source collapse to single spaces. A source of 64
/// characters or fewer is quoted whole; a longer one is cut to a window around
/// the match, on a word boundary where the text has words, with an ellipsis
/// marking each cut end.
public struct LorvexTaskSearchMatch: Equatable, Sendable {
  /// The field the excerpt comes from, including the person on an event.
  public enum Field: Equatable, Sendable {
    case notes
    case tags
    case assistantContext
    case person
  }

  public let field: Field
  /// The text before the match; begins with an ellipsis when the excerpt
  /// starts inside the source text.
  public let before: String
  /// The matched text in its original spelling, including letters that expand when folded.
  public let matched: String
  /// The text after the match; ends with an ellipsis when the excerpt stops
  /// inside the source text.
  public let after: String

  /// Keep the original tag for deduplication even when only a window of it fits.
  fileprivate let sourceTag: String?

  /// Task VoiceOver labels already include every tag, including the hidden ones.
  public var additionalTaskDetail: String? { field == .tags ? nil : text }

  /// The excerpt as plain text.
  public var text: String { before + matched + after }

  /// The excerpt with the matched term in bold, ready for `Text`.
  public var attributedExcerpt: AttributedString {
    AttributedString(before) + attributedTermAndSuffix
  }

  var attributedTermAndSuffix: AttributedString {
    var term = AttributedString(matched)
    term.inlinePresentationIntent = .stronglyEmphasized
    return term + AttributedString(after)
  }

  /// The longest source quoted whole.
  static let wholeTextLimit = 64
  /// Characters kept before the match when the source is longer than the limit.
  static let leadingContext = 18
  /// Characters kept after the match when the source is longer than the limit.
  static let trailingContext = 44

  /// The excerpt of `source` around the first occurrence of `term`, or `nil`
  /// when `source` does not contain the term. The assistant context is
  /// rendered as markdown wherever it is shown, so its excerpt quotes it
  /// without the markdown marks (``LorvexMarkdownMarks``); the other fields
  /// are shown as written and quoted as written.
  static func excerpt(of term: String, in source: String, field: Field) -> LorvexTaskSearchMatch? {
    guard source.containsSearchTerm(term) else { return nil }
    let quoted = field == .assistantContext ? readable(source, holding: term) : source
    let text = quoted.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    guard let range = text.localizedStandardRange(of: term) ?? text.rangeOfFoldedSearchTerm(term) else {
      return LorvexTaskSearchMatch(
        field: field, before: "", matched: "",
        after: window(of: text, from: text.startIndex, to: text.startIndex).after,
        sourceTag: field == .tags ? source : nil)
    }
    let (before, after) = window(of: text, from: range.lowerBound, to: range.upperBound)
    return LorvexTaskSearchMatch(
      field: field, before: before, matched: String(text[range]), after: after,
      sourceTag: field == .tags ? source : nil)
  }

  /// `markdown` without its marks, or `markdown` itself when removing them
  /// would remove the term too (the term sat in a link address).
  private static func readable(_ markdown: String, holding term: String) -> String {
    let plain = LorvexMarkdownMarks.removed(from: markdown)
    return plain.containsSearchTerm(term) ? plain : markdown
  }

  /// The text kept before `lower` and after `upper`, each snapped to a word
  /// boundary when it cuts the source and marked with an ellipsis.
  private static func window(
    of text: String, from lower: String.Index, to upper: String.Index
  ) -> (before: String, after: String) {
    if text.count <= wholeTextLimit { return (String(text[..<lower]), String(text[upper...])) }
    var start = text.index(lower, offsetBy: -leadingContext, limitedBy: text.startIndex) ?? text.startIndex
    if start > text.startIndex, text[text.index(before: start)] != " ",
      let space = text[start..<lower].firstIndex(of: " ")
    {
      start = text.index(after: space)
    }
    let leadingCut = start > text.startIndex

    var end = text.index(upper, offsetBy: trailingContext, limitedBy: text.endIndex) ?? text.endIndex
    let trailingCut = end < text.endIndex
    if trailingCut, let space = text[upper..<end].lastIndex(of: " "), space > upper {
      end = space
    }
    let before = (leadingCut ? "…" : "") + String(text[start..<lower])
    let after = String(text[upper..<end]) + (trailingCut ? "…" : "")
    return (before, after)
  }
}

extension LorvexTask {
  /// Optional metadata drops from the trailing edge. Prefer a term that would
  /// still need an explanation in a wide row. If only an optional tag explains
  /// the match, promote it instead of assuming the metadata will fit.
  public func rowSearchMatch(for query: String, tagLimit: Int) -> LorvexTaskSearchMatch? {
    guard !query.isEmpty else { return nil }
    return searchMatch(for: query, tagCount: tagLimit, promoteTag: true)
  }

  /// The promoted tag already has its own line. Keep the same sibling labels
  /// and the allocation-free prefix on the normal scrolling path.
  public func metadataTags(limit: Int, excluding match: LorvexTaskSearchMatch?) -> ArraySlice<String> {
    let labels = tags.prefix(max(0, limit))
    guard let tag = match?.sourceTag, let index = labels.firstIndex(of: tag) else { return labels }
    var remaining = labels
    remaining.remove(at: index)
    return remaining
  }

  /// The excerpt that explains why `query` finds this task, or `nil` when the
  /// title already shows every term, a tag the row shows explains the rest, or
  /// no field holds a term the title lacks.
  ///
  /// The first query term the title lacks decides the excerpt. A tag among
  /// the first `visibleTagCount` is on the row already, so a term it holds
  /// needs no excerpt and the next such term is considered. Otherwise the term
  /// is looked up in the notes, then in the hidden tags, then in the assistant
  /// context, and the first field holding it supplies the text. Term matching
  /// is ``String/containsSearchTerm(_:)``, the comparison task search uses.
  public func searchMatch(for query: String, visibleTagCount: Int = 0) -> LorvexTaskSearchMatch? {
    searchMatch(for: query, tagCount: visibleTagCount, promoteTag: false)
  }

  private func searchMatch(for query: String, tagCount: Int, promoteTag: Bool) -> LorvexTaskSearchMatch? {
    let metadata = tags.prefix(max(tagCount, 0))
    let hiddenTags = tags.dropFirst(metadata.count)
    var fallback: (term: String, tag: String)?
    for word in query.split(whereSeparator: \.isWhitespace) {
      let term = String(word)
      if title.containsSearchTerm(term) { continue }
      if let tag = metadata.first(where: { $0.containsSearchTerm(term) }) {
        if promoteTag && fallback == nil { fallback = (term, tag) }
        continue
      }
      if let match = LorvexTaskSearchMatch.excerpt(of: term, in: notes, field: .notes) { return match }
      for tag in hiddenTags {
        if let match = LorvexTaskSearchMatch.excerpt(of: term, in: tag, field: .tags) { return match }
      }
      if let aiNotes,
        let match = LorvexTaskSearchMatch.excerpt(of: term, in: aiNotes, field: .assistantContext)
      {
        return match
      }
    }
    guard let fallback else { return nil }
    return LorvexTaskSearchMatch.excerpt(of: fallback.term, in: fallback.tag, field: .tags)
  }
}
