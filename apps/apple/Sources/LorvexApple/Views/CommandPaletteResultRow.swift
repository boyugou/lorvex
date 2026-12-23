import LorvexCore
import SwiftUI

/// One row of the palette: what it opens, a quiet line that tells it from its
/// neighbors, and at the trailing edge the list a task is in or the shortcut
/// that does the same from anywhere.
struct CommandPaletteResultRow: View, Equatable {
  let result: CommandPaletteResult
  let query: String
  let isHighlighted: Bool
  let index: Int
  let model: CommandPaletteModel

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.isHighlighted == rhs.isHighlighted && lhs.index == rhs.index && lhs.query == rhs.query
      && lhs.result == rhs.result
  }

  var body: some View {
    Button {
      if isCreate { model.createTask() } else { model.run(result) }
    } label: {
      HStack(alignment: .paletteTitle, spacing: LorvexDesign.Spacing.s) {
        icon
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          title.alignmentGuide(.paletteTitle) {
            ($0.height - $0[.lastTextBaseline] + $0[.firstTextBaseline]) / 2
          }
          detail
        }
        Spacer(minLength: LorvexDesign.Spacing.s)
        trailing
        returnKey
      }
      .padding(.horizontal, LorvexDesign.Spacing.s)
      .padding(.vertical, LorvexDesign.Spacing.sm)
      .frame(width: CommandPaletteMetrics.rowWidth)
      .frame(maxWidth: .infinity, minHeight: CommandPaletteMetrics.rowMinHeight, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: LorvexDesign.Radius.s, style: .continuous)
          .fill(isHighlighted ? AnyShapeStyle(LorvexDesign.Palette.selectionFill) : AnyShapeStyle(.clear))
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .modifier(CreatesTaskFromKeyboard(isCreate: isCreate))
    .padding(.horizontal, LorvexDesign.Spacing.s)
    .onContinuousHover(coordinateSpace: .global) { phase in
      if case .active(let point) = phase { model.pointer(at: point, over: index) }
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel(spokenLabel)
    .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    .accessibilityIdentifier("commandPalette.result.\(result.id)")
  }

  // MARK: - Text

  private var isCreate: Bool {
    if case .createTask = result { return true }
    return false
  }

  private var title: some View {
    let isDone =
      if case .openTask(let task, _, _, _, _) = result { task.status.isResolved } else { false }
    return Text(userContent: titleText)
      .font(LorvexDesign.Typography.primaryText)
      .foregroundStyle(isDone ? .secondary : .primary)
      // A found title wraps, so the word that matched is not cut off. The row
      // that creates the task repeats the field, where the line is whole.
      .lineLimit(isCreate ? 1 : 2)
      .fixedSize(horizontal: false, vertical: true)
  }

  /// The words the query matched stand out in bold, except in the row that
  /// creates the task, which repeats the query whole.
  private var titleText: AttributedString {
    switch result {
    case .navigate(let selection): String(localized: selection.macOSLocalizedTitle).highlightingSearchTerms(query)
    case .createTask, .createOriginalTitle: AttributedString(result.localizedTitle)
    default: result.localizedTitle.highlightingSearchTerms(query)
    }
  }

  @ViewBuilder private var detail: some View {
    switch result {
    case .openTask(_, let facts, _, _, let excerpt):
      if let excerpt { LorvexSearchExcerptLine(match: excerpt) }
      if !facts.isEmpty { factsLine(facts) }
    case .openHabit(_, _, _, _, let cue):
      if let cue { quietLine(Text(userContent: cue.highlightingSearchTerms(query))) }
    case .openEvent(_, let subtitle):
      quietLine(Text(subtitle))
    case .createOriginalTitle(let line):
      quietLine(Text(userContent: LorvexCaptureParser.singleLine(line)))
    case .createTask(_, let preview):
      if !preview.words.isEmpty {
        QuickAddPreviewLine(preview: preview).padding(.vertical, LorvexDesign.Spacing.xxs)
      }
    case .navigate, .openList, .action:
      EmptyView()
    }
  }

  private func quietLine(_ text: Text) -> some View {
    text
      .font(LorvexDesign.Typography.tertiaryText)
      .foregroundStyle(LorvexDesign.Palette.taskMetadata)
      .lineLimit(1)
  }

  /// The facts wrap as whole units, as they do in every task row.
  private func factsLine(_ facts: [CommandPaletteTaskFact]) -> some View {
    LorvexFlowLayout(spacing: LorvexDesign.Spacing.m, lineSpacing: LorvexDesign.Spacing.xxs) {
      ForEach(facts, id: \.text) { fact in
        // A no-break space ties the symbol to its words.
        (fact.symbol.map { Text("\(Image(systemName: $0))\u{00A0}\(fact.text)") } ?? Text(verbatim: fact.text))
          .monospacedDigit()
          .foregroundStyle(fact.color)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .font(LorvexDesign.Typography.secondaryText)
  }

  // MARK: - Edges

  /// A task leads with the circle its row wears in every list, in its
  /// priority's color. A list wears its own icon and color, as in the sidebar,
  /// and a habit its own symbol and color, as on its card; every other row
  /// shows its symbol, tinted while highlighted.
  @ViewBuilder
  private var icon: some View {
    switch result {
    case .openTask(let task, _, _, _, _):
      LorvexTaskStatusCircle(task: task)
        .font(LorvexDesign.Typography.primaryText)
        .frame(width: CommandPaletteMetrics.iconWidth)
        .accessibilityHidden(true)
    case .openList(_, _, let listIcon, let colorHex):
      LorvexListIconView(
        icon: listIcon,
        tint: Color(lorvexHex: colorHex) ?? .accentColor,
        size: CommandPaletteMetrics.iconWidth,
        font: LorvexDesign.Typography.primaryText)
    case .openHabit(let habitID, _, let habitIcon, let colorHex, _):
      Image(systemName: LorvexSymbol.name(for: habitIcon, fallback: result.systemImage))
        .frame(width: CommandPaletteMetrics.iconWidth)
        .foregroundStyle(LorvexHabitPalette.baseColor(id: habitID, color: colorHex))
        .accessibilityHidden(true)
    default:
      Image(systemName: result.systemImage)
        .frame(width: CommandPaletteMetrics.iconWidth)
        .foregroundStyle(isHighlighted || isCreate ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        .accessibilityHidden(true)
    }
  }

  @ViewBuilder private var trailing: some View {
    if case .openTask(_, _, _, let list?, _) = result {
      AtMostWide(limit: 150) {
        HStack(spacing: LorvexDesign.Spacing.xs) {
          LorvexListIconView(
            icon: list.icon, tint: list.tint, size: 12, font: LorvexDesign.Typography.tertiaryText,
            fixedEmojiSize: 8.5)
          Text(userContent: list.name).lineLimit(1)
        }
      }
      .font(LorvexDesign.Typography.tertiaryText)
      .foregroundStyle(LorvexDesign.Palette.taskMetadata)
    } else if let shortcut {
      Text(verbatim: shortcut)
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }
  }

  /// The keys that do what the row does. The row that creates the task shows
  /// its own while another row is highlighted.
  private var shortcut: String? {
    switch result {
    case .navigate(let selection): selection.navigationShortcut.map { "⌘\($0.character)" }
    case .action(let command): command.keyboardShortcut.symbols
    case .createTask: isHighlighted ? nil : "⌘↩"
    default: nil
    }
  }

  /// Every row keeps room for the Return key, so nothing in it shifts when the
  /// highlight arrives.
  private var returnKey: some View {
    Image(systemName: "return")
      .font(LorvexDesign.Typography.secondaryText.weight(.medium))
      .foregroundStyle(.secondary)
      .opacity(isHighlighted ? 1 : 0)
      .accessibilityHidden(true)
  }

  private var spokenLabel: Text {
    var parts = [result.localizedTitle]
    switch result {
    case .openTask(let task, _, let subtitle, _, let excerpt):
      parts += [
        excerpt?.text, LorvexTaskDelegationMarker(task: task).map(TaskDisplayText.delegation), subtitle,
      ].compactMap { $0 }
    case .openHabit(_, _, _, _, let cue): parts += [cue].compactMap { $0 }
    case .openEvent(_, let subtitle): parts.append(subtitle)
    case .createTask(_, let preview): parts += preview.words.map(\.label)
    case .createOriginalTitle(let line): parts.append(LorvexCaptureParser.singleLine(line))
    case .navigate, .openList, .action: break
    }
    return Text(verbatim: parts.joined(separator: ", "))
  }
}

extension VerticalAlignment {
  private enum PaletteTitle: AlignmentID {
    static func defaultValue(in context: ViewDimensions) -> CGFloat { context[VerticalAlignment.center] }
  }

  /// The middle of the first line of a row's title, which the icon and the trailing details sit
  /// on however many quiet lines follow it, as in every task row.
  fileprivate static let paletteTitle = VerticalAlignment(PaletteTitle.self)
}

/// Its child at the width the child wants, up to `limit`. A frame with a maximum
/// width would claim the whole limit beside a flexible title.
private struct AtMostWide: Layout {
  let limit: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
    guard let child = subviews.first else { return .zero }
    let ideal = child.sizeThatFits(.unspecified)
    return ideal.width <= limit ? ideal : child.sizeThatFits(ProposedViewSize(width: limit, height: nil))
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
    subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
  }
}

/// ⌘Return creates the task from any row, through the row that names it.
private struct CreatesTaskFromKeyboard: ViewModifier {
  let isCreate: Bool

  func body(content: Content) -> some View {
    if isCreate { content.keyboardShortcut(.return, modifiers: .command) } else { content }
  }
}

extension CommandPaletteTaskFact {
  fileprivate var color: Color {
    switch tone {
    case .quiet: LorvexDesign.Palette.taskMetadata
    case .accent: LorvexDesign.Palette.textTint(LorvexDesign.Palette.accent)
    case .dueSoon: LorvexDesign.Palette.textTint(LorvexDesign.Palette.dueSoon)
    case .overdue: LorvexDesign.Palette.textTint(LorvexDesign.Palette.overdue)
    }
  }
}

extension KeyboardShortcut {
  /// The shortcut as a menu writes it: "⌥⌘N".
  var symbols: String {
    let keys: [(EventModifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
    return keys.filter { modifiers.contains($0.0) }.map(\.1).joined() + key.character.uppercased()
  }
}
