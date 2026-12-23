import LorvexCore
import SwiftUI

/// The macOS week review: the shared calm week page in a readable column. A
/// day opens in the Day scope through `openDay`. Task details open over the
/// week, including in a separate Review window. The circle on an overdue or
/// pushed task completes it, and the decision can park a task in Someday.
/// Under the week's sentence, a bar per day shows how many tasks
/// were finished; while the review is of the current week, the page closes on
/// the seven days ahead.
struct WeeklyReviewPage: View {
  @Bindable var store: AppStore
  let openDay: (String) -> Void
  @Environment(\.openWindow) private var openWindow
  @Environment(\.undoManager) private var undoManager
  @State private var weekAhead: [LorvexAgendaDay]?
  @State private var inspectedTask: TaskEditorSheet.Selection?
  @State private var shape: LorvexWeekShape?

  private typealias Copy = ReviewCalmCopy

  var body: some View {
    GeometryReader { geometry in
      LorvexScrollView {
        Group {
          if let review = store.weeklyReview {
            LorvexWeekReviewPage(
              handoffLabel: TaskDisplayText.delegation,
              dateLine: review.journalRangeLabel(today: store.logicalTodayDateString),
              review: review,
              days: store.weekReviewDigest,
              words: Self.words(review, logicalToday: store.logicalTodayDateString),
              availableWidth: geometry.size.width,
              currentWeekEnding: store.isViewingCurrentWeek ? store.logicalTodayDateString : nil,
              openDay: openDay,
              openTask: { id in
                inspectedTask = .init(id: id, from: store, undoManager: undoManager)
              },
              decide: { id in Task { await store.parkReviewTaskInSomeday(id, undoManager: undoManager) } },
              completedExpansion: .init(
                period: .week(endingOn: store.weeklyReviewAnchor ?? store.logicalTodayDateString),
                revision: store.taskDataGeneration, core: store.core, onError: store.presentUserFacingError),
              followUp: .init(
                logicalToday: store.logicalTodayDateString,
                history: (store.core, store.taskDataGeneration, store.presentUserFacingError),
                create: store.createPlannedTask),
              completion: .init(label: TaskDisplayText.completionToggle(isDone: false)) { id in
                await store.completeTask(id: id, undoManager: undoManager)
              },
              weekAhead: visibleAgenda.map { ($0, Self.weekAheadWords) },
              eventPreview: eventPreview,
              shape: shape.flatMap { loaded in
                guard loaded.days.last?.key == (store.weeklyReviewAnchor ?? store.logicalTodayDateString) else {
                  return nil
                }
                return (loaded, Self.shapeWords)
              })
          } else {
            LorvexEmptyStatePanel(
              title: String(
                localized: "reviews.weekly.empty.title", defaultValue: "No review yet", table: "Localizable",
                bundle: LorvexL10n.bundle),
              message: String(
                localized: "reviews.weekly.empty.message",
                defaultValue: "The week appears here once Lorvex has task activity to summarize.", table: "Localizable",
                bundle: LorvexL10n.bundle),
              systemImage: "chart.bar.doc.horizontal",
              tint: .secondary,
              style: .inline)
          }
        }
        .padding(.leading, ReviewPageLayout.leading)
        .padding(.trailing, ReviewPageLayout.trailing)
        .padding(.vertical, LorvexDesign.Spacing.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .sheet(
      item: $inspectedTask,
      onDismiss: {
        Task { await store.reloadViewedWeekActivity() }
      }
    ) { item in TaskEditorSheet(selection: item) }
    .reviewPaper()
    .accessibilityIdentifier("reviews.weekly")
    .task(id: store.weekReviewReadKey) {
      if let loaded = await store.loadWeekShape(), !Task.isCancelled { shape = loaded }
    }
    .task(id: AgendaReadKey(week: store.weekReviewReadKey, calendar: store.calendarTimelineLoadToken)) {
      guard store.isViewingCurrentWeek else { return }
      if let loaded = await store.loadWeekAheadAgenda(), !Task.isCancelled { weekAhead = loaded }
    }
  }

  private var visibleAgenda: [LorvexAgendaDay]? {
    guard store.isViewingCurrentWeek else { return nil }
    return weekAhead?.map { $0.groupingDuplicates(store.calendarDuplicateGrouping) }
  }

  private func eventPreview(_ event: CalendarTimelineEvent, on day: String) -> AnyView {
    AnyView(
      ReviewCalendarEventPreview(event: event, resolveSource: store.calendarEventSource(for:)) { copy in
        store.showEventInCalendar(copy, onDayKey: day)
        openWindow(.main)
      })
  }

  private struct AgendaReadKey: Equatable {
    let week: WeekReviewReadKey
    let calendar: Int
  }

  static var shapeWords: LorvexWeekShapeStrip.Words {
    LorvexWeekShapeStrip.Words(label: Copy.shapeLabel, dayCount: Copy.shapeDay)
  }

  static var weekAheadWords: LorvexReviewWeekAhead.Words {
    LorvexReviewWeekAhead.Words(
      label: Copy.weekAheadLabel, emptyLine: Copy.weekAheadEmpty, allDay: TodayCalmCopy.allDay,
      dayLabel: Copy.dayLabel, moreLine: Copy.moreCount, timeRange: TodayCalmCopy.timeRange(start:end:))
  }

  static func words(_ review: WeeklyReviewSnapshot, logicalToday: String) -> LorvexWeekReviewPage.Words {
    let decision = LorvexWeekReviewSentence.decisionTask(review).map { task in
      LorvexWeekReviewPage.Decision(
        taskID: task.id, title: Copy.decisionTitle(task),
        message: task.reviewDeadline(relativeTo: logicalToday),
        actionTitle: Copy.decisionAction)
    }
    return LorvexWeekReviewPage.Words(
      sentence: Copy.weekSentence(LorvexWeekReviewSentence.parts(review)),
      movedLabel: Copy.movedLabel,
      daysLabel: Copy.daysLabel,
      pushedLabel: Copy.pushedLabel,
      overdueLabel: Copy.overdueLabel,
      dueLine: Copy.dueAgo,
      dayLabel: Copy.dayLabel,
      pushedCount: Copy.pushedCount,
      moreLine: Copy.moreCount,
      somedayLine: Copy.someday(review.someday),
      decision: decision, feelingWord: Copy.feelWord, energyWord: Copy.energyWord)
  }
}
