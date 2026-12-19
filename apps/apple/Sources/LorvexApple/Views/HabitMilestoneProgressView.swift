import LorvexCore
import SwiftUI

/// On the board, the next milestone is a short reading next to the streak.
/// The inspector adds the full bar from zero toward the next milestone.
struct HabitMilestoneProgressView: View {
  enum Style { case compact, detail }

  let milestone: HabitMilestoneInfo
  /// The habit's cadence wire string, used to label a streak reading in its own
  /// unit (days / weeks / months). Ignored for the `count` metric.
  let frequencyType: String
  let tint: Color
  var style: Style = .compact

  var body: some View {
    switch style {
    case .compact: compact
    case .detail: detail
    }
  }

  private var valueLabel: String {
    HabitDisplayText.milestoneValueLabel(
      metric: milestone.metric, value: milestone.value, frequencyType: frequencyType)
  }

  /// The rung the habit is climbing toward, named like a reading ("14-day
  /// streak").
  private var nextRungLabel: String {
    HabitDisplayText.milestoneValueLabel(
      metric: milestone.metric, value: milestone.nextMilestone, frequencyType: frequencyType)
  }

  private var accessibilityText: String {
    String(
      format: String(
        localized: "habits.milestone.progress_a11y",
        defaultValue: "%1$@, next milestone: %2$@",
        table: "Localizable",
        bundle: LorvexL10n.bundle),
      valueLabel, nextRungLabel)
  }

  private var compact: some View {
    Text(
      HabitDisplayText.milestoneNextLabel(
        metric: milestone.metric, next: milestone.nextMilestone, frequencyType: frequencyType)
    )
    .font(LorvexDesign.Typography.tertiaryText.monospacedDigit())
    .foregroundStyle(.secondary)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityText)
    .accessibilityIdentifier("habit.milestone.progress")
  }

  private var detail: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      HStack(spacing: LorvexDesign.Spacing.xs) {
        Image(systemName: "flag.checkered")
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(tint)
        Text(
          String(
            localized: "habits.milestone.next_label", defaultValue: "Next milestone",
            table: "Localizable",
            bundle: LorvexL10n.bundle)
        )
        .font(LorvexDesign.Typography.tertiaryText.weight(.medium))
        .foregroundStyle(.primary)
        Spacer(minLength: LorvexDesign.Spacing.s)
        Text(nextRungLabel)
          .font(LorvexDesign.Typography.tertiaryText.monospacedDigit())
          .foregroundStyle(.secondary)
      }
      LorvexProgressBar(value: milestone.fractionOfNext, tint: tint, height: 6)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityText)
    .accessibilityIdentifier("habit.milestone.progress")
  }
}
