import LorvexCore
import SwiftUI

/// VoiceOver phrasing for GFM task-list rows, supplied by the caller so this
/// catalog-less rendering module stays localized by whichever surface hosts it.
/// Each format takes a single `%@` — the task item's source text.
public struct MarkdownTaskItemAccessibilityLabels: Sendable, Equatable {
  public let completedFormat: String
  public let todoFormat: String

  public init(completedFormat: String = "Completed: %@", todoFormat: String = "To do: %@") {
    self.completedFormat = completedFormat
    self.todoFormat = todoFormat
  }
}

/// Renders a markdown string as native SwiftUI, the single rendered-markdown
/// surface across the Lorvex Apple app.
///
/// Block kinds (see ``MarkdownNote/Block``) render as: headings, paragraphs with
/// inline emphasis/bold/inline-code/links/strikethrough, bulleted and numbered
/// lists, GFM task lists (checkbox rows), fenced code blocks, block quotes, GFM
/// tables, and thematic-break dividers.
///
/// Parsing the source into a ``MarkdownNote`` is the expensive step. Callers that
/// re-render on every keystroke (an editor preview) should parse once into their
/// own `@State` and pass the parsed note via ``init(note:)`` so the
/// swift-markdown AST is not rebuilt per render. The `String` initializers parse
/// eagerly and suit one-shot rendering of stable content. A parent that redraws
/// for other reasons, such as a detail view beside an editor, draws stable source
/// through ``MarkdownSourceView``, which parses it only when it changes.
public struct MarkdownNoteView: View {
  let note: MarkdownNote
  let taskItemAccessibility: MarkdownTaskItemAccessibilityLabels

  /// Render an already-parsed note. Use this from re-rendering surfaces to keep
  /// the swift-markdown parse off the render path.
  public init(
    note: MarkdownNote,
    taskItemAccessibility: MarkdownTaskItemAccessibilityLabels = .init()
  ) {
    self.note = note
    self.taskItemAccessibility = taskItemAccessibility
  }

  public init(
    _ source: String,
    taskItemAccessibility: MarkdownTaskItemAccessibilityLabels = .init()
  ) {
    self.init(note: MarkdownNote(source), taskItemAccessibility: taskItemAccessibility)
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      ForEach(Array(note.renderedBlocks.enumerated()), id: \.offset) { _, block in
        blockView(block)
      }
    }
    .textSelection(.enabled)
  }

  @ViewBuilder
  private func blockView(_ block: MarkdownNote.RenderedBlock) -> some View {
    switch block {
    case let .heading(level, text):
      Text(userContent: text)
        .font(headingFont(level: level))
    case let .paragraph(text):
      #if os(iOS)
        ReadingParagraph(text: text)
      #else
        Text(userContent: text)
          .fixedSize(horizontal: false, vertical: true)
      #endif
    case let .unorderedList(items):
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.sm) {
        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
          HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
            Image(systemName: "circle.fill")
              .font(.caption2)
              .minimumScaleFactor(0.8)
              .foregroundStyle(.secondary)
            Text(item)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
    case let .orderedList(start, items):
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.sm) {
        ForEach(Array(items.enumerated()), id: \.offset) { offset, item in
          HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
            Text("\(start + offset).")
              .font(.caption.monospacedDigit())
              .foregroundStyle(.secondary)
              .frame(minWidth: 18, alignment: .trailing)
            Text(item)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
    case let .taskList(items):
      taskListView(items)
    case let .table(headers, rows):
      tableView(headers: headers, rows: rows)
    case let .code(language, text):
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.sm) {
        if let language, !language.isEmpty {
          Text(language.uppercased())
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
        }
        Text(userContent: text)
          .font(.system(.body, design: .monospaced))
          .padding(LorvexDesign.Spacing.s)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
      }
    case let .quote(text):
      Text(userContent: text)
        .padding(.leading, LorvexDesign.Spacing.s)
        .overlay(alignment: .leading) {
          Rectangle()
            .fill(.tertiary)
            .frame(width: 3)
        }
        .foregroundStyle(.secondary)
    case .divider:
      Divider()
    }
  }

}

#if os(iOS)
  /// On iOS 26.5, even unlimited, vertically fixed text can lose its last
  /// word at accessibility sizes. Reading the line layout keeps measurement
  /// and drawing on the same wrapping path. If the result is still clipped,
  /// allow one correction per width, type size and paragraph.
  private struct ReadingParagraph: View {
    let text: AttributedString
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var minimumLines = 1

    var body: some View {
      Text(userContent: text)
        .lineLimit(minimumLines...)
        .fixedSize(horizontal: false, vertical: true)
        .onPreferenceChange(Text.LayoutKey.self) { [binding = $minimumLines] entries in
          guard binding.wrappedValue == 1, let layout = entries.first?.layout, layout.isTruncated else { return }
          binding.wrappedValue = layout.count + 1
        }
        .onChange(of: text) { minimumLines = 1 }
        .onChange(of: typeSize) { minimumLines = 1 }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) {
          $0.size.width
        } action: { _, _ in
          minimumLines = 1
        }
    }
  }
#endif
