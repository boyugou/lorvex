import LorvexCore
import SwiftUI

/// One open task previewed under its list in the Lists catalog: its row's
/// circle, which completes it, its title on one line, and under it the work day
/// and the deadline when present. Clicking the title opens the task; the
/// pointer draws a faint fill.
struct ListCatalogPreviewTaskRow: View {
  let task: LorvexTask
  let open: () -> Void
  var complete: () -> Void = {}

  @State private var isHovering = false
  @Environment(\.lorvexProductTimeZone) private var productTimeZone

  private static let circleWidth: CGFloat = 16
  static let titleInset: CGFloat = circleWidth + LorvexDesign.Spacing.s

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
      Button(action: complete) {
        LorvexTaskStatusCircle(task: task)
          .font(LorvexDesign.Typography.primaryText)
          .frame(width: Self.circleWidth)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .help(TaskDisplayText.completionToggle(isDone: false))
      .accessibilityLabel(TaskDisplayText.completionToggle(isDone: false))
      .accessibilityValue(Text(verbatim: task.title))
      Button(action: open) {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          Text(task.title)
            .font(LorvexDesign.Typography.primaryText)
            .foregroundStyle(.primary)
            .lineLimit(1)
          LorvexTaskFactsLine(facts)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("list.preview.\(task.id)")
    }
    .padding(.vertical, LorvexDesign.Spacing.xs)
    .padding(.horizontal, LorvexDesign.Spacing.s)
    .background {
      RoundedRectangle(cornerRadius: LorvexDesign.Radius.s, style: .continuous)
        .fill(LorvexDesign.Palette.hoverFill.opacity(isHovering ? 1 : 0))
    }
    .onHover { isHovering = $0 }
    // The fill reaches past the text; the negative padding keeps the circle
    // aligned with the list name above.
    .padding(.horizontal, -LorvexDesign.Spacing.s)
  }

  /// The work day and the deadline, measured from the preview clock when a
  /// capture pins it.
  private var facts: [LorvexTaskFact] {
    let now = LorvexPreviewClock.now(in: .current)
    return LorvexTaskFact.row(
      task, plan: LorvexTaskRowPlan(task, now: now, timeZone: productTimeZone), words: TaskDisplayText.facts,
      now: now, timeZone: productTimeZone)
  }
}
