import LorvexCore
import SwiftUI

/// Weekly and monthly history. The editable strip above already covers individual days.
struct MobileHabitRhythmPanel: View {
  let habit: LorvexHabit
  let stats: HabitStats
  let anchor: Date

  @Environment(\.dynamicTypeSize) private var typeSize
  @ScaledMetric(relativeTo: .caption) private var markSize: CGFloat = 29

  var body: some View {
    let cells = HabitRhythmStrip.cells(
      completions: Set(stats.recentCompletions), skips: Set(stats.recentSkips),
      habit: habit, today: anchor, timeZone: .gmt)
    let dates = HabitRhythmStrip.columns(habit: habit, today: anchor)
    let spoken = HabitRhythmStrip.periodLabels(habit: habit, today: anchor, timeZone: .gmt)
    let count = min(cells.count, dates.count, spoken.count)
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      Text(
        String(
          localized: "habits.detail.rhythm", defaultValue: "Rhythm", table: "Localizable", bundle: MobileL10n.bundle)
      )
      .font(LorvexDesign.Typography.primaryEmphasis)
      .accessibilityAddTraits(.isHeader)
      .accessibilityLabel(
        String(
          localized: "habits.detail.rhythm.a11y",
          defaultValue: "Rhythm strip: \(cells.filter(\.filled).count) of \(cells.count) periods completed",
          table: "Localizable", bundle: MobileL10n.bundle))
      if typeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
          ForEach(0..<count, id: \.self) { index in
            Text(reading(spoken[index], cells[index]))
              .fixedSize(horizontal: false, vertical: true)
              .accessibilityIdentifier("mobileHabits.period.\(index)")
          }
        }
      } else {
        HabitPeriodGrid {
          ForEach(0..<count, id: \.self) { index in
            let cell = cells[index]
            VStack(spacing: LorvexDesign.Spacing.xs) {
              Text(verbatim: dates[index].top)
                .font(LorvexDesign.Typography.tertiaryText)
                .foregroundStyle(.secondary)
              Text(verbatim: dates[index].bottom)
                .font(LorvexDesign.Typography.secondaryText.monospacedDigit().weight(.semibold))
              mark(cell)
            }
            .fixedSize()
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(reading(spoken[index], cell))
            .accessibilityIdentifier("mobileHabits.period.\(index)")
          }
        }
      }
    }
    .padding(LorvexDesign.Spacing.l)
    .background(
      LorvexDesign.Palette.card, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card, style: .continuous)
    )
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("mobileHabits.detail.rhythm")
  }

  private func mark(_ cell: HabitRhythmStrip.Cell) -> some View {
    let tile = RoundedRectangle(cornerRadius: LorvexDesign.Radius.s, style: .continuous)
    let tint = habit.tileTint
    return ZStack {
      if cell.filled {
        tile.fill(tint.opacity(0.18))
        Image(systemName: "checkmark")
          .font(LorvexDesign.Typography.secondaryText.bold())
      } else if cell.isPartial {
        tile.fill(tint.opacity(0.09))
        Text(verbatim: "\(cell.progress.completed.formatted())/\(cell.progress.required.formatted())")
          .font(LorvexDesign.Typography.tertiaryText.monospacedDigit().weight(.medium))
      } else {
        Circle().fill(.secondary).frame(width: 5, height: 5)
      }
      if cell.isCurrent {
        tile.strokeBorder(.secondary, lineWidth: 1)
      }
    }
    .frame(width: markSize, height: markSize)
    .lineLimit(1)
    .minimumScaleFactor(0.8)
  }

  private func reading(_ day: String, _ cell: HabitRhythmStrip.Cell) -> String {
    String(
      localized: "habit_detail.history.cell.count",
      defaultValue: "\(day) · \(cell.progress.completed) of \(cell.progress.required)",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
}

/// Use equal columns, folding into complete rows before a localized date has to truncate.
struct HabitPeriodGrid: Layout {
  static func columns(count: Int, cellWidth: CGFloat, available: CGFloat) -> Int {
    guard count > 0 else { return 1 }
    return (1...count).reversed().first {
      count.isMultiple(of: $0) && CGFloat($0) * cellWidth <= available
    } ?? 1
  }

  private func grid(_ subviews: Subviews, width: CGFloat?) -> (columns: Int, size: CGSize) {
    let cells = subviews.map { $0.sizeThatFits(.unspecified) }
    let cellWidth = (cells.map(\.width).max() ?? 0) + LorvexDesign.Spacing.xxs
    let height = cells.map(\.height).max() ?? 0
    let available = width.flatMap { $0.isFinite ? $0 : nil } ?? cellWidth * CGFloat(cells.count)
    let columns = Self.columns(count: cells.count, cellWidth: cellWidth, available: available)
    let rows = cells.count / columns
    let total = CGFloat(rows) * height + CGFloat(max(0, rows - 1)) * LorvexDesign.Spacing.m
    return (columns, CGSize(width: available, height: total))
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    grid(subviews, width: proposal.width).size
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard !subviews.isEmpty else { return }
    let columns = grid(subviews, width: bounds.width).columns
    let dx = bounds.width / CGFloat(columns)
    let dy = (bounds.height + LorvexDesign.Spacing.m) / CGFloat(subviews.count / columns)
    for (index, child) in subviews.enumerated() {
      let x = bounds.minX + (CGFloat(index % columns) + 0.5) * dx
      let y = bounds.minY + CGFloat(index / columns) * dy
      child.place(at: CGPoint(x: x, y: y), anchor: .top, proposal: .unspecified)
    }
  }
}
