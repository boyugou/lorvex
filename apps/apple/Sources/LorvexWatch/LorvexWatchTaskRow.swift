import LorvexCore
import SwiftUI

/// One of Today's tasks on the wrist: the circle that completes it, its title,
/// and one line about it (``LorvexWatchTaskLine``). Tapping the title opens the
/// task's actions.
struct LorvexWatchTaskRow: View {
  let task: LorvexTask
  let line: LorvexWatchTaskLine?
  let canComplete: Bool
  let complete: () async -> Bool
  let openActions: () -> Void
  @LorvexDifferentiateWithoutColor private var differentiateWithoutColor

  var body: some View {
    let handoff = ScheduleHandoff(task: task, label: LorvexWatchCalmCopy.delegation)
    HStack(spacing: LorvexDesign.Spacing.s) {
      if handoff?.marker != .withAssistant {
        LorvexWatchCompleteButton(
          title: task.title,
          style: .circle(
            tint: task.priority.priorityTint,
            glyph: task.priority.circleGlyph(differentiating: differentiateWithoutColor)),
          isEnabled: canComplete, complete: complete)
      }
      Button(action: openActions) {
        HStack(spacing: LorvexDesign.Spacing.s) {
          if let handoff, handoff.marker == .withAssistant {
            handoff.symbol.font(.title3).frame(width: 28)
          }
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
            Text(userContent: task.title)
              .font(LorvexDesign.Typography.primaryText)
              .lineLimit(2)
            if let handoff {
              if handoff.marker == .withAssistant {
                Text(handoff.text)
                  .font(LorvexDesign.Typography.tertiaryText)
                  .foregroundStyle(handoff.marker.tint)
              } else {
                handoff.caption
                  .fixedSize(horizontal: false, vertical: true)
              }
            }
            if let line {
              Text(line.text)
                .font(LorvexDesign.Typography.tertiaryText)
                .foregroundStyle(line.tone.color)
                .monospacedDigit()
                .lineLimit(1)
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityHint(LorvexWatchCalmCopy.actionsHint)
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("watch.task.\(task.id)")
  }
}
