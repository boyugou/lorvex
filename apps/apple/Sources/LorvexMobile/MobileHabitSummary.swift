import LorvexCore
import SwiftUI

/// A habit's identity and standing, shared by the habit rows: its icon tile,
/// its name, a caption, and the milestone line when the habit has a reading
/// to show.
///
/// Daily habits lead with their cue. Longer plans show their standing
/// even after a skip, since earlier days still count toward the plan.
///
/// The name wraps freely at accessibility sizes. The caption and
/// milestone lines wrap rather than truncate, so at accessibility text sizes
/// the summary grows taller but never wider than the width its row offers —
/// the row's trailing completion ring always stays on screen.
struct MobileHabitSummary: View {
  let habit: LorvexHabit
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    HStack(spacing: LorvexDesign.Spacing.m) {
      if !typeSize.isAccessibilitySize {
        MobileIconTile(symbol: habit.tileSymbol, tint: habit.tileTint, size: 34)
      }
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
        Text(userContent: habit.name)
          .font(.body.weight(.medium))
          .foregroundStyle(
            habit.isSkipped ? AnyShapeStyle(LorvexDesign.Palette.taskMetadata) : AnyShapeStyle(.foreground)
          )
          .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
        if let caption = Self.caption(for: habit) {
          Text(caption)
            .font(.subheadline)
            .foregroundStyle(LorvexDesign.Palette.taskMetadata)
        }
        if let milestone = habit.milestone, habit.showsMilestoneStrip {
          MobileHabitMilestoneProgressView(
            milestone: milestone, frequencyType: habit.frequencyType, tint: habit.tileTint,
            accessibilityIDSuffix: habit.id)
        }
      }
    }
  }

  nonisolated static func caption(for habit: LorvexHabit) -> String? {
    var parts: [String] = []
    if habit.isSkipped { parts.append(MobileHabitSkipCopy.skippedToday) }
    if HabitPeriodProgress.period(for: habit) != .day {
      parts.append(MobileHabitCheckInCopy.periodValue(for: habit))
    } else if !habit.isSkipped && habit.targetCount > 1 {
      parts.append(habit.todayProgressText)
    }
    if let cue = habit.cue, !cue.isEmpty {
      // A day and a period already make a pair. Keep the cue intact
      // rather than stranding a second separator at the line break.
      if HabitPeriodProgress.period(for: habit) != .day, habit.isSkipped || habit.periodCheckIn == .uncomplete {
        return parts.joined(separator: " · ") + "\n" + cue
      }
      parts.append(cue)
    }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }
}
