import LorvexCore
import SwiftUI

/// The habit inspector's Progress panel: the current and best streaks, the
/// check-ins logged in all, and the share of the last 30 days done, as two
/// rows of two readings, with the next milestone beneath. A reading's name
/// wraps onto a second line rather than truncate in a narrow inspector or a
/// long language, and the two values of a row keep one baseline either way.
///
/// Streaks read in the habit's own unit (days, weeks, or months). The current
/// streak's flame takes the habit's color while the streak runs. The readings
/// come from the habit's stats, which the catalog loads for its cards, so the
/// panel fills before the inspector's own detail arrives; a habit without
/// stats yet shows dashes.
struct HabitProgressPanel: View {
  let habit: LorvexHabit
  let stats: HabitStats?

  private var identity: Color { LorvexHabitPalette.baseColor(for: habit) }

  var body: some View {
    InspectorPanel(accessibilityIdentifier: "habit.detail.progress.panel") {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
        Label(
          String(
            localized: "habit_detail.progress.title", defaultValue: "Progress", table: "Localizable",
            bundle: LorvexL10n.bundle),
          systemImage: "chart.line.uptrend.xyaxis"
        )
        .labelStyle(.inspectorPanelTitle)
        .font(LorvexDesign.Typography.primaryEmphasis)
        .accessibilityAddTraits(.isHeader)

        Grid(alignment: .leading, horizontalSpacing: LorvexDesign.Spacing.m, verticalSpacing: LorvexDesign.Spacing.m) {
          GridRow(alignment: .lastTextBaseline) {
            reading(
              title: String(
                localized: "habit_detail.stat.current", defaultValue: "Current streak", table: "Localizable",
                bundle: LorvexL10n.bundle),
              systemImage: "flame.fill",
              iconTint: (stats?.currentStreak ?? 0) > 0 ? AnyShapeStyle(identity) : AnyShapeStyle(.tertiary),
              value: stats.map { lorvexHabitStreakLabel($0.currentStreak, frequencyType: habit.frequencyType) })
            reading(
              title: String(
                localized: "habit_detail.stat.best", defaultValue: "Best streak", table: "Localizable",
                bundle: LorvexL10n.bundle),
              systemImage: "trophy.fill",
              iconTint: AnyShapeStyle(.tertiary),
              value: stats.map { lorvexHabitStreakLabel($0.bestStreak, frequencyType: habit.frequencyType) })
          }
          GridRow(alignment: .lastTextBaseline) {
            reading(
              title: String(
                localized: "habit_detail.stat.total", defaultValue: "Check-ins", table: "Localizable",
                bundle: LorvexL10n.bundle),
              systemImage: "checkmark.seal.fill",
              iconTint: AnyShapeStyle(.tertiary),
              value: stats.map { $0.totalCompletions.formatted() })
            reading(
              title: String(
                localized: "habit_detail.stat.rate", defaultValue: "Last 30 days", table: "Localizable",
                bundle: LorvexL10n.bundle),
              systemImage: "chart.bar.fill",
              iconTint: AnyShapeStyle(.tertiary),
              value: stats?.rateText, units: stats?.rateUnits)
          }
        }

        if let milestone = habit.milestone {
          Divider()
          HabitMilestoneProgressView(
            milestone: milestone, frequencyType: habit.frequencyType, tint: identity, style: .detail)
        }
      }
    }
  }

  /// One reading: an icon and its name in small secondary text (up to two
  /// lines), over its value in large figures; a dash until the stats load.
  private func reading(
    title: String, systemImage: String, iconTint: AnyShapeStyle, value: String?, units: String? = nil
  ) -> some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
      Label {
        Text(title)
          .foregroundStyle(.secondary)
      } icon: {
        Image(systemName: systemImage)
          .foregroundStyle(iconTint)
      }
      .labelStyle(.inspectorReading)
      .font(LorvexDesign.Typography.tertiaryText)
      .lineLimit(2)
      .fixedSize(horizontal: false, vertical: true)
      let number = Text(value ?? "—")
        .font(LorvexDesign.Typography.sectionHeader.monospacedDigit())
        .foregroundStyle(value == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
        .contentTransition(.numericText())
        .lineLimit(1)
        .minimumScaleFactor(0.8)
      if let units {
        let count = Text(verbatim: units)
          .font(LorvexDesign.Typography.tertiaryText.monospacedDigit())
          .foregroundStyle(.secondary)
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.xs) {
            number.fixedSize()
            count.fixedSize()
          }
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
            number
            count
          }
        }
      } else {
        number
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(title)
    .accessibilityValue([value, units].compactMap { $0 }.joined(separator: ", "))
  }
}
