import Foundation
import LorvexCore

/// The reviews' own reads: the habits as they stood on the reviewed day,
/// tomorrow's agenda for the review of today, and the week review's week
/// ahead and finished count per day.
extension MobileStore {
  /// What the day review page's own reads (``loadReviewHabits(date:)`` and
  /// ``loadTomorrowAgenda()``) follow; the page re-reads when it changes.
  var dayReviewReadKey: DayReviewReadKey {
    DayReviewReadKey(
      date: selectedReviewDate, evidence: dayReviewEvidence, taskRevision: taskWorkspaceRevision,
      inboundRevision: reviewReadRevision)
  }

  /// What the week review page's own reads (``loadWeekAheadAgenda()`` and
  /// ``loadWeekShape()``) follow; the page re-reads when it changes.
  var weekReviewReadKey: WeekReviewReadKey {
    WeekReviewReadKey(
      review: snapshot.weeklyReview, taskRevision: taskWorkspaceRevision,
      inboundRevision: reviewReadRevision)
  }

  /// The active habits that count in `date`'s review
  /// (``LorvexHabit/isReviewed(on:)``), with their completions that day, or
  /// nil when the read fails, so the page keeps what it shows.
  func loadReviewHabits(date: String) async -> [LorvexHabit]? {
    guard let snapshot = try? await core.loadHabits(date: date) else { return nil }
    return snapshot.habits.filter { !$0.archived }.reviewed(on: date)
  }

  /// The events that occupy the reviewed day, in agenda order. Use the same
  /// day boundary and duplicate preferences as Calendar, including for old entries.
  func loadReviewDayCalendar(date: String) async -> CalendarTimelinePresentation? {
    guard var timeline = try? await core.loadCalendarTimeline(from: date, to: date) else { return nil }
    timeline.events = timeline.eventsOccurring(on: date)
    return CalendarTimelinePresentation(timeline, grouping: calendarDuplicateGrouping)
  }

  /// Tomorrow's events and scheduled tasks, read for the day after the
  /// logical today; nil when a read fails. A tomorrow with nothing on it
  /// comes back as an empty day, which the page words as such.
  func loadTomorrowAgenda() async -> LorvexAgendaDay? {
    try? await LorvexAgendaDay.loadDay(after: logicalTodayString, from: core)
  }

  /// The seven days after today that have something on them, for the week
  /// review's look ahead; nil when the read fails.
  func loadWeekAheadAgenda() async -> [LorvexAgendaDay]? {
    try? await LorvexAgendaDay.loadWeek(after: logicalTodayString, from: core)
  }

  /// How many tasks were finished on each day of the week the review is
  /// viewing; nil when the read fails.
  func loadWeekShape() async -> LorvexWeekShape? {
    try? await LorvexWeekShape.load(
      endingOn: weeklyReviewAnchor ?? logicalTodayString, timeZone: logicalTimeZone, from: core)
  }
}
