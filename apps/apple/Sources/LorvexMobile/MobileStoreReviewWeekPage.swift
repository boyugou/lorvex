import LorvexCore
import SwiftUI

/// The iPhone week review: the shared calm week page in a readable column, or
/// a quiet note while the week has nothing to summarize. A day opens in the
/// Day scope through `openDay`; an overdue or pushed task pushes its detail
/// onto the Review stack. Under the week's sentence, a bar per day shows how
/// many tasks were finished; while the review is of the current week, the
/// page closes on the seven days ahead.
struct MobileStoreReviewWeekPage: View {
  @Bindable var store: MobileStore
  let openEvent: (CalendarTimelineEvent) -> Void
  let openDay: (String) -> Void
  @State private var weekAhead: [LorvexAgendaDay]?
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var choosingWeek = false
  @State private var shape: LorvexWeekShape?

  private typealias Copy = MobileReviewCalmCopy

  var body: some View {
    GeometryReader { geometry in
      ScrollView {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          periodNavigation
          if let review = store.snapshot.weeklyReview {
            LorvexWeekReviewPage(
              handoffLabel: MobileTaskDisplayText.delegation,
              dateLine: nil,
              review: review,
              days: store.weekReviewDigest,
              words: words(review),
              availableWidth: geometry.size.width,
              currentWeekEnding: store.weeklyReviewAnchor == nil ? store.logicalTodayString : nil,
              openDay: openDay,
              openTask: { id in store.openTaskRouteOnCurrentStack(id) },
              decide: { id in Task { await store.parkReviewTaskInSomeday(id) } },
              completedExpansion: .init(
                period: .week(endingOn: store.weeklyReviewAnchor ?? store.logicalTodayString),
                revision: store.taskWorkspaceRevision, core: store.core, onError: store.presentUserFacingError),
              followUp: .init(
                logicalToday: store.logicalTodayString,
                history: (store.core, store.taskWorkspaceRevision, store.presentUserFacingError),
                create: store.createPlannedTask),
              completion: .init(label: MobileTaskActionCopy.completionToggle(isDone: false)) { id in
                await store.completeTask(id)
              },
              weekAhead: store.weeklyReviewAnchor == nil
                ? weekAhead.map { days in
                  (days.map { $0.groupingDuplicates(store.calendarDuplicateGrouping) }, weekAheadWords)
                } : nil,
              openEvent: openEvent,
              shape: shape.flatMap { loaded in
                guard loaded.days.last?.key == (store.weeklyReviewAnchor ?? store.logicalTodayString) else {
                  return nil
                }
                return (loaded, shapeWords)
              })
          } else {
            MobileEmptyState(
              icon: "chart.line.uptrend.xyaxis",
              tint: LorvexDesign.Palette.Destination.review,
              title: String(
                localized: "review.empty.not_loaded", defaultValue: "No Review Loaded",
                table: "Localizable", bundle: MobileL10n.bundle),
              message: String(
                localized: "review.empty.not_loaded.message",
                defaultValue:
                  "Weekly patterns appear after Lorvex has enough recent task activity to summarize.",
                table: "Localizable", bundle: MobileL10n.bundle))
          }
        }
        .mobilePageMargins()
        .padding(.top, LorvexDesign.Spacing.s)
        .padding(.bottom, LorvexDesign.Spacing.xl)
        .frame(maxWidth: .infinity)
      }
      // The week lays out and limits both columns inside the scroll view.
      .contentMargins(.horizontal, 0, for: .scrollContent)
      .refreshable { await store.refresh() }
      .mobileReviewScrollAnchor()
      .accessibilityIdentifier("review.week")
    }
    .sheet(isPresented: $choosingWeek) {
      MobileReviewDatePicker(mode: .weekly, date: endingOn, today: store.logicalTodayString) { date in
        Task { await store.selectReviewWeek(endingOn: date) }
      }
    }
    .task(id: store.weekReviewReadKey) {
      if let loaded = await store.loadWeekShape(), !Task.isCancelled { shape = loaded }
      guard store.weeklyReviewAnchor == nil else { return }
      if let loaded = await store.loadWeekAheadAgenda(), !Task.isCancelled { weekAhead = loaded }
    }
  }

  private var endingOn: String { store.weeklyReviewAnchor ?? store.logicalTodayString }

  private var periodNavigation: some View {
    let current = store.weeklyReviewAnchor == nil
    let controls = MobilePeriodPager(
      today: store.calendarToday(in: .current), step: .week,
      identifier: "review", canGoBack: true, canGoForward: !current, isOnToday: current,
      previous: { Task { await store.stepReviewWeek(by: -1) } },
      goToToday: { Task { await store.selectReviewWeek(endingOn: store.logicalTodayString) } },
      next: { Task { await store.stepReviewWeek(by: 1) } }
    )
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    .fixedSize()
    // Keep both arrows stationary even when a range spans two years.
    return Group {
      if typeSize > .xLarge {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
          controls
          dateButton
        }
        .padding(.bottom, LorvexDesign.Spacing.s)
      } else {
        HStack(alignment: .top, spacing: LorvexDesign.Spacing.s) {
          dateButton
          controls
        }
      }
    }
    .disabled(store.isNavigatingReviewWeek)
    .frame(maxWidth: LorvexDesign.TextColumn.page, alignment: .leading)
  }

  private var dateButton: some View {
    Button {
      choosingWeek = true
    } label: {
      HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.xs) {
        Text(verbatim: Copy.weekHeading(endingOn: endingOn, today: store.logicalTodayString))
          .font(LorvexDesign.Typography.sectionHeader)
          .monospacedDigit()
          .fixedSize(horizontal: false, vertical: true)
        Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(.isHeader)
    .accessibilityIdentifier("review.week.date")
  }

  private var shapeWords: LorvexWeekShapeStrip.Words {
    LorvexWeekShapeStrip.Words(label: Copy.shapeLabel, dayCount: Copy.shapeDay)
  }

  private var weekAheadWords: LorvexReviewWeekAhead.Words {
    LorvexReviewWeekAhead.Words(
      label: Copy.weekAheadLabel, emptyLine: Copy.weekAheadEmpty, allDay: Copy.allDay,
      dayLabel: Copy.dayLabel, moreLine: Copy.moreCount, timeRange: MobileTodayCalmCopy.timeRange(start:end:))
  }

  private func words(_ review: WeeklyReviewSnapshot) -> LorvexWeekReviewPage.Words {
    let decision = LorvexWeekReviewSentence.decisionTask(review).map { task in
      LorvexWeekReviewPage.Decision(
        taskID: task.id, title: Copy.decisionTitle(task),
        message: task.reviewDeadline(relativeTo: store.logicalTodayString),
        actionTitle: Copy.decisionAction)
    }
    return LorvexWeekReviewPage.Words(
      sentence: Copy.weekSentence(LorvexWeekReviewSentence.parts(review)),
      movedLabel: Copy.movedLabel,
      daysLabel: Copy.daysLabel,
      pushedLabel: Copy.pushedLabel,
      overdueLabel: Copy.overdueLabel,
      dayLabel: Copy.dayLabel,
      pushedCount: Copy.pushedCount,
      moreLine: Copy.moreCount,
      somedayLine: Copy.someday(review.someday),
      decision: decision, feelingWord: Copy.feelWord, energyWord: Copy.energyWord)
  }
}
