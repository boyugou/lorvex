import SwiftUI

/// The line under a search result's title that says why the result matched: a
/// glyph for the field the text comes from, then the excerpt with the matched
/// term in bold and the primary color.
///
/// Drawn in the quiet metadata face so it never competes with the title, on
/// one line (up to three at accessibility text sizes, where a single line
/// would show almost nothing). A host row that supplies its own VoiceOver
/// label adds ``LorvexTaskSearchMatch/additionalTaskDetail`` to it. Other
/// rows read the full context from this view.
public struct LorvexSearchExcerptLine: View {
  public let match: LorvexTaskSearchMatch
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  public init(match: LorvexTaskSearchMatch) {
    self.match = match
  }

  public var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.xs) {
      Image(systemName: match.field.symbolName)
        .imageScale(.small)
        .accessibilityHidden(true)
      if match.before.isEmpty || match.after.isEmpty || match.matched.isEmpty {
        Text(userContent: excerpt)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
          .truncationMode(match.after.isEmpty ? .head : .tail)
      } else if dynamicTypeSize.isAccessibilitySize {
        // Keep a single reading order at large sizes, without wrapping the
        // text on either side of the match into separate columns.
        VStack(alignment: .leading, spacing: 0) {
          Text(userContent: match.before).lineLimit(1).truncationMode(.head)
          Text(userContent: highlighted(match.attributedTermAndSuffix)).lineLimit(2)
        }
      } else {
        // Give the term first claim on the width. Only context can yield.
        HStack(spacing: 0) {
          Text(userContent: match.before).truncationMode(.head)
          Text(userContent: match.matched)
            .bold().foregroundStyle(Color.primary).layoutPriority(1)
          Text(userContent: match.after)
        }
        .lineLimit(1)
      }
    }
    .font(LorvexDesign.Typography.tertiaryText)
    .foregroundStyle(LorvexDesign.Palette.taskMetadata)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: match.text))
  }

  private var excerpt: AttributedString { highlighted(match.attributedExcerpt) }

  private func highlighted(_ text: AttributedString) -> AttributedString {
    var excerpt = text
    for run in excerpt.runs where run.inlinePresentationIntent == .stronglyEmphasized {
      excerpt[run.range].foregroundColor = .primary
    }
    return excerpt
  }
}

extension LorvexTaskSearchMatch.Field {
  /// The symbol the inspector uses for the same field, so the glyph names where
  /// the text lives.
  fileprivate var symbolName: String {
    switch self {
    case .notes: "note.text"
    case .tags: "tag"
    case .assistantContext: "sparkles"
    case .person: "person"
    }
  }
}
