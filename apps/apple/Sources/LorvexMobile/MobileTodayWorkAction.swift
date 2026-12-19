import LorvexCore
import SwiftUI

/// Appears below the one task the person can work on now. Each control has
/// its own list row so tapping Start never also activates the task's link.
struct MobileTodayWorkAction: View {
  let store: MobileStore
  let item: LorvexCalmToday.Item
  let cue: TodayWorkCue
  let showsCountdown: Bool
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      if cue.action == .resume, !item.task.checklistItems.isEmpty {
        TodayChecklistStep(
          task: item.task, checklist: MobileTaskPropertyCopy.checklist,
          undo: MobileUndoCopy.undo, change: store.changeTodayStep
        )
        .id(item.id)
        .disabled(store.taskIsMutating(item.id))
      }
      if showsCountdown, let next = cue.upcoming {
        let duration = LorvexDurationFormat.hoursAndMinutes(next.minutesAway)
        Text(
          String(
            localized: "today.work.before_event", defaultValue: "\(duration) until \(next.title)",
            table: "Localizable", bundle: MobileL10n.bundle)
        )
        .accessibilityIdentifier("today.work.upcoming")
      }
      Button {
        Task { await store.openTodayWork(cue) }
      } label: {
        Label(title, systemImage: cue.action.systemImage)
      }
      .buttonStyle(LorvexWorkButtonStyle())
      .accessibilityValue(Text(userContent: item.task.title))
      .accessibilityIdentifier("today.work.action.\(item.id)")
      .disabled(store.taskIsMutating(item.id))
    }
    .font(LorvexDesign.Typography.secondaryText)
    .padding(.leading, typeSize.isAccessibilitySize ? 0 : titleInset)
    #if os(iOS)
      .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    #endif
  }

  @ScaledMetric(relativeTo: .title3) private var circleWidth: CGFloat = MobileTaskCircleFrame.baseSide
  private var titleInset: CGFloat { MobileTaskCircleFrame.columnWidth(circleWidth) + LorvexDesign.Spacing.m }

  private var title: String {
    if cue.action == .reviewReply {
      MobileTodayCalmCopy.openDetails
    } else if cue.action == .start {
      String(localized: "action.start", defaultValue: "Start", table: "Localizable", bundle: MobileL10n.bundle)
    } else {
      String(
        localized: "today.work.continue", defaultValue: "Continue", table: "Localizable", bundle: MobileL10n.bundle)
    }
  }
}
