import Foundation
import SwiftUI

/// What a week's review sentence says, in order, before any wording. The macOS
/// and iPhone week reviews word the parts with their own copy tables.
public enum LorvexWeekReviewSentence {
  public enum Part: Equatable, Sendable {
    /// Nothing was finished, added, or left overdue.
    case quiet
    case finished(Int)
    case nothingFinished
    case added(Int)
    /// Open tasks now past their due date.
    case overdue(Int)
  }

  public static func parts(_ review: WeeklyReviewSnapshot) -> [Part] {
    if review.completedThisWeek == 0, review.createdThisWeek == 0, review.overdueOpen == 0 {
      return [.quiet]
    }
    var parts: [Part] = [review.completedThisWeek > 0 ? .finished(review.completedThisWeek) : .nothingFinished]
    if review.createdThisWeek > 0 { parts.append(.added(review.createdThisWeek)) }
    if review.overdueOpen > 0 { parts.append(.overdue(review.overdueOpen)) }
    return parts
  }

  /// The task a week review asks about: the one pushed off most often, once it
  /// has been pushed at least ``decisionThreshold`` times and is still open.
  public static func decisionTask(_ review: WeeklyReviewSnapshot) -> ReviewTaskSummary? {
    review.frequentlyDeferred
      .filter { $0.deferCount >= decisionThreshold && ($0.status == "open" || $0.status == "in_progress") }
      .max { $0.deferCount < $1.deferCount }
  }

  public static let decisionThreshold = 3

  /// The overdue tasks the page lists: all of them except the one the decision
  /// already asks about.
  public static func pastDue(_ review: WeeklyReviewSnapshot, decisionID: String?)
    -> [ReviewTaskSummary]
  {
    review.overdueTasks.filter { $0.id != decisionID }
  }

  /// The pushed tasks the page lists under "Kept getting pushed". Each task
  /// appears once on the page: the decision's task and the overdue ones are
  /// already shown above.
  public static func otherPushed(_ review: WeeklyReviewSnapshot, decisionID: String?)
    -> [ReviewTaskSummary]
  {
    let overdueIDs = Set(pastDue(review, decisionID: decisionID).map(\.id))
    return review.frequentlyDeferred.filter { $0.id != decisionID && !overdueIDs.contains($0.id) }
  }

  /// How long ago a due day was, in whole days counted from the day `now`
  /// falls on in `timeZone` ("yesterday", "3 days ago"). A named day comes
  /// from Foundation; a count of two or more days comes from LorvexCore's
  /// catalog, so Chinese writes it "3 天前" with the space every other count in
  /// the app carries. `nil` for a key that is not a `YYYY-MM-DD` day.
  public static func dueAgo(dayKey: String, now: Date, timeZone: TimeZone) -> String? {
    guard let due = LorvexDateFormatters.ymdUTC.date(from: dayKey) else { return nil }
    let days = PlannedDayBridge.dayOffset(from: now, toStorageDate: due, timeZone: timeZone)
    if days <= -2 {
      let count = -days
      return String(localized: "day_phrase.days_ago", defaultValue: "\(count) days ago", table: "Localizable", bundle: CoreL10n.bundle)
    }
    return LorvexDateFormatters.relativeDays(days)
  }
}

/// The weekly journal, task activity, and upcoming agenda shared by Mac and iPhone.
public struct LorvexWeekReviewPage: View {
  public struct Words {
    public var sentence: String
    public var movedLabel: String
    public var daysLabel: String
    public var pushedLabel: String
    /// The label over the overdue tasks.
    public var overdueLabel: String
    /// "Due 3 days ago" from a relative phrase such as "3 days ago".
    public var dueLine: (String) -> String
    /// "Mon, Sep 21" for a digest day key.
    public var dayLabel: (String) -> String
    /// "Pushed 4 times".
    public var pushedCount: (Int) -> String
    /// "2 more": the tasks of a capped list (finished, overdue) past the
    /// listed ones.
    public var moreLine: (Int) -> String
    /// "12 ideas wait in Someday."; `nil` when Someday is empty.
    public var somedayLine: String?
    public var decision: Decision?
    public var feelingWord: (Int) -> String
    public var energyWord: (Int) -> String

    public init(
      sentence: String, movedLabel: String, daysLabel: String, pushedLabel: String,
      overdueLabel: String, dueLine: @escaping (String) -> String,
      dayLabel: @escaping (String) -> String, pushedCount: @escaping (Int) -> String,
      moreLine: @escaping (Int) -> String, somedayLine: String?, decision: Decision?,
      feelingWord: ((Int) -> String)? = nil, energyWord: ((Int) -> String)? = nil
    ) {
      self.sentence = sentence
      self.movedLabel = movedLabel
      self.daysLabel = daysLabel
      self.pushedLabel = pushedLabel
      self.overdueLabel = overdueLabel
      self.dueLine = dueLine
      self.dayLabel = dayLabel
      self.pushedCount = pushedCount
      self.moreLine = moreLine
      self.somedayLine = somedayLine
      self.decision = decision
      self.feelingWord = feelingWord ?? WeekJournalCopy.mood
      self.energyWord = energyWord ?? WeekJournalCopy.energy
    }
  }

  public struct Decision {
    public var taskID: String
    public var title: String
    public var message: String?
    public var actionTitle: String

    public init(taskID: String, title: String, message: String?, actionTitle: String) {
      self.taskID = taskID
      self.title = title
      self.message = message
      self.actionTitle = actionTitle
    }
  }

  public var dateLine: String?
  public var review: WeeklyReviewSnapshot
  private let availableWidth: CGFloat
  public var days: [DailyReviewEntry]
  private let currentWeekEnding: String?
  public var words: Words
  public var openDay: (String) -> Void
  public var openTask: (String) -> Void
  public var decide: (String) -> Void
  /// When set, the overdue and pushed rows lead with a circle that completes
  /// the task.
  public var completion: LorvexReviewTaskList.Completion?
  /// The seven days after today and their words; nil hides the section, as
  /// for a past week.
  public var weekAhead: (days: [LorvexAgendaDay], words: LorvexReviewWeekAhead.Words)?
  private let openEvent: ((CalendarTimelineEvent) -> Void)?
  private let eventPreview: LorvexReviewWeekAhead.EventPreview?
  /// Counts load independently. The date buttons also work while waiting for
  /// the read and during weeks with no activity.
  public var shape: (shape: LorvexWeekShape, words: LorvexWeekShapeStrip.Words)?

  public struct FollowUp {
    let logicalToday: String
    let create: (TaskCreateDraft) async throws -> LorvexTask

    let history: (core: any LorvexReviewServicing, revision: UInt64, onError: @MainActor (Error) async -> Void)?

    public init(logicalToday: String,
      history: (core: any LorvexReviewServicing, revision: UInt64, onError: @MainActor (Error) async -> Void)? = nil,
      create: @escaping (TaskCreateDraft) async throws -> LorvexTask) {
      self.history = history
      self.logicalToday = logicalToday
      self.create = create
    }
  }

  private let completedExpansion: LorvexReviewMovedList.Expansion?
  private let followUp: FollowUp?
  @State private var scope = WeekJournalScope.all
  @State private var selectedBlocker: ReviewBlocker?
  @State private var receipts: [JournalFollowUpTask] = []
  @State private var historyResult: HistoryResult?
  @State private var reloadCount = 0

  private struct FollowUpRead: Equatable {
    let days: [String]
    let revision: UInt64?
    let reloadCount: Int
  }

  private enum HistoryResult: Equatable {
    case loaded(FollowUpRead)
    case failed(FollowUpRead)
  }

  private var followUpRead: FollowUpRead {
    FollowUpRead(days: days.filter { $0.blockers.trimmedNilIfEmpty != nil }.map(\.date),
      revision: followUp?.history?.revision, reloadCount: reloadCount)
  }
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.lorvexProductTimeZone) private var productTimeZone
  public init(
    dateLine: String?, review: WeeklyReviewSnapshot, days: [DailyReviewEntry], words: Words,
    availableWidth: CGFloat = 0, currentWeekEnding: String? = nil,
    openDay: @escaping (String) -> Void, openTask: @escaping (String) -> Void,
    decide: @escaping (String) -> Void,
    completedExpansion: LorvexReviewMovedList.Expansion? = nil,
    followUp: FollowUp? = nil,
    completion: LorvexReviewTaskList.Completion? = nil,
    weekAhead: (days: [LorvexAgendaDay], words: LorvexReviewWeekAhead.Words)? = nil,
    eventPreview: LorvexReviewWeekAhead.EventPreview? = nil,
    openEvent: ((CalendarTimelineEvent) -> Void)? = nil,
    shape: (shape: LorvexWeekShape, words: LorvexWeekShapeStrip.Words)? = nil
  ) {
    self.completedExpansion = completedExpansion
    self.followUp = followUp
    self.availableWidth = availableWidth
    self.dateLine = dateLine
    self.review = review
    self.days = days.filter(\.hasJournalContent)
    self.currentWeekEnding = currentWeekEnding
    self.words = words
    self.openDay = openDay
    self.openTask = openTask
    self.decide = decide
    self.completion = completion
    self.weekAhead = weekAhead
    self.openEvent = openEvent
    self.eventPreview = eventPreview
    self.shape = shape
  }

  public var body: some View {
    let week = review.navigationWeek(counts: shape?.shape)
    let hasJournalOrCompletions = week != nil || !days.isEmpty || !review.topCompleted.isEmpty
    let hasPlans = words.decision != nil || !pastDue.isEmpty || !otherPushed.isEmpty
      || weekAhead?.days.contains { !$0.tasks.isEmpty || !$0.events.isEmpty } == true
    let sideBySide = availableWidth >= 920 && typeSize < .xxLarge && hasJournalOrCompletions && hasPlans
    let layout = sideBySide
      ? AnyLayout(HStackLayout(alignment: .top, spacing: LorvexDesign.Spacing.xl))
      : AnyLayout(VStackLayout(alignment: .leading, spacing: LorvexDesign.Spacing.xl))
    return VStack(alignment: .leading, spacing: LorvexDesign.Spacing.l) {
      header(sideBySide: sideBySide)
      if sideBySide { Divider() }
      layout {
        if hasJournalOrCompletions {
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.l) {
            if let week {
              LorvexWeekShapeStrip(
                shape: week, words: shape?.words ?? .init(label: words.daysLabel, dayCount: { day, _ in day }),
                today: currentWeekEnding, journalDates: Set(days.map(\.date)),
                daysLabel: words.daysLabel, reserveBars: review.completedThisWeek > 0, openDay: openDay)
            }
            retrospective
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        if hasPlans || weekAhead != nil || words.somedayLine != nil {
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xl) { planning }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
    }
    .frame(maxWidth: sideBySide ? 1080 : 640, alignment: .leading)
    .onChange(of: review.windowTitle) { scope = .all }
    #if os(iOS) || os(macOS)
      .task(id: followUpRead) { await restoreFollowUps(followUpRead) }
      .sheet(item: $selectedBlocker) { blocker in
        if let followUp, let monday = ReviewBlocker.nextMonday(after: followUp.logicalToday) {
          ReviewFollowUpSheet(blocker: blocker, dayLabel: words.dayLabel(blocker.day),
            create: followUp.create, didCreate: { task in
              let receipt = JournalFollowUpTask(id: task.id, title: task.title,
                plannedDay: task.plannedDate.map(LorvexDateFormatters.ymdUTC.string(from:)),
                status: task.status, sourceDay: blocker.day, excerpt: blocker.text)
              if !receipts.contains(where: { $0.id == task.id }) { receipts.append(receipt) }
              reloadCount += 1
            }, plannedDate: monday)
        }
      }
    #endif
  }

  private func restoreFollowUps(_ request: FollowUpRead) async {
    guard let history = followUp?.history else { return }
    do {
      let tasks = try await history.core.loadJournalFollowUpTasks(days: request.days)
      guard !Task.isCancelled, followUpRead == request else { return }
      receipts = tasks
      historyResult = .loaded(request)
    } catch {
      guard !Task.isCancelled, followUpRead == request else { return }
      historyResult = .failed(request)
      await history.onError(error)
    }
  }

  private func header(sideBySide: Bool) -> some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      if let dateLine {
        Text(dateLine)
          .font(LorvexDesign.Typography.pageLabel)
          .foregroundStyle(.secondary)
          .accessibilityIdentifier("review.week.date")
      }
      let headingLayout = typeSize.stacksTimeColumn
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: LorvexDesign.Spacing.s))
        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s))
      headingLayout {
        Text(days.isEmpty ? words.sentence : WeekJournalCopy.journal, serifVoice: .pageSentence)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
          .accessibilityIdentifier("review.week.headline")
        #if os(macOS) || os(iOS)
        if days.count > 1 && scopes.count > 1 {
          if !sideBySide && !typeSize.stacksTimeColumn { Spacer(minLength: 0) }
          scopeMenu
        }
        #endif
        if sideBySide && !days.isEmpty {
          Spacer(minLength: LorvexDesign.Spacing.m)
          openToday
        }
      }
      if !days.isEmpty, LorvexWeekReviewSentence.parts(review) != [.quiet] {
        Text(words.sentence)
          .font(LorvexDesign.Typography.primaryText)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier("review.week.activity")
      }
      if !sideBySide || days.isEmpty { openToday }
    }
  }

  @ViewBuilder
  private var openToday: some View {
    if let today = currentWeekEnding, !days.contains(where: { $0.date == today }) {
      Button { openDay(today) } label: {
        Label(String(localized: "review.week.open_today", defaultValue: "Open today’s journal",
          bundle: CoreL10n.bundle), systemImage: "square.and.pencil")
          .frame(minHeight: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .foregroundStyle(.tint)
      .accessibilityIdentifier("review.week.openToday")
    }
  }

  @ViewBuilder
  private var retrospective: some View {
    let visibleDays = self.visibleDays
    if historyResult == .failed(followUpRead) {
      Button { reloadCount += 1 } label: {
        Label(String(localized: "review.week.reload_tasks", defaultValue: "Reload linked tasks",
          bundle: CoreL10n.bundle), systemImage: "arrow.clockwise")
      }
      .accessibilityIdentifier("review.followup.retry")
    }
    if !days.isEmpty {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
        ForEach(visibleDays, id: \.date) { entry in
          #if os(iOS)
          dayRow(entry).lorvexCard()
          #else
          if entry.date != visibleDays.first?.date { Divider() }
          dayRow(entry)
          #endif
        }
      }
    }
    if !review.topCompleted.isEmpty {
      LorvexReviewMovedList(
        label: words.movedLabel, tasks: review.topCompleted,
        hiddenCount: review.hiddenCompletedCount, moreLine: words.moreLine,
        identifier: "review.week.moved", expansion: completedExpansion, openTask: openTask)
        .id(review.windowTitle)
    }
  }

  @ViewBuilder
  private var planning: some View {
    if let decision = words.decision {
      LorvexDecisionWell(
        title: decision.title, message: decision.message, actionTitle: decision.actionTitle,
        actionIdentifier: "review.week.decision", action: { decide(decision.taskID) })
    }
    if !pastDue.isEmpty {
      LorvexReviewTaskList(
        label: words.overdueLabel, tasks: pastDue,
        // The snapshot lists the earliest few; the sentence counts them all.
        hiddenCount: max(0, review.overdueOpen - review.overdueTasks.count),
        moreLine: words.moreLine, identifier: "review.week.overdue", detail: dueDetail,
        completion: completion, openTask: openTask)
    }
    if !otherPushed.isEmpty {
      LorvexReviewTaskList(
        label: words.pushedLabel, tasks: otherPushed, hiddenCount: 0,
        moreLine: words.moreLine, identifier: "review.week.pushed",
        detail: { words.pushedCount($0.deferCount) }, completion: completion,
        openTask: openTask)
    }
    if let weekAhead {
      LorvexReviewWeekAhead(
        days: weekAhead.days, words: weekAhead.words, identifier: "review.week.ahead",
        eventPreview: eventPreview, openEvent: openEvent, openTask: openTask)
    }
    if let somedayLine = words.somedayLine {
      Text(somedayLine)
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.secondary)
        .accessibilityIdentifier("review.week.someday")
    }
  }

  private var scopes: [WeekJournalScope] {
    WeekJournalScope.allCases.filter { scope in days.contains(where: scope.includes) }
  }

  // A sync or a change of week can remove the last entry matching a filter.
  private var activeScope: WeekJournalScope { days.count > 1 && scopes.contains(scope) ? scope : .all }

  private var visibleDays: [DailyReviewEntry] {
    days.filter(activeScope.includes).sorted { $0.date > $1.date }
  }

  #if os(macOS) || os(iOS)
  /// How far the filter menu's touch region reaches above and below its
  /// label on iOS. The label is one text line high, under half the 44 pt a
  /// finger needs; the menu takes the outset back from its layout, so the
  /// heading keeps its height.
  private static var scopeMenuTouchOutset: CGFloat {
    #if os(iOS)
      LorvexDesign.Spacing.m
    #else
      0
    #endif
  }

  private var scopeMenu: some View {
    Menu {
      Picker(words.daysLabel, selection: $scope) {
        ForEach(scopes, id: \.self) { option in Text(option.title).tag(option) }
      }
      #if os(macOS)
      .pickerStyle(.inline)
      #endif
    } label: {
      Label(activeScope.title, systemImage: "line.3.horizontal.decrease")
        .font(.subheadline)
        .padding(.vertical, Self.scopeMenuTouchOutset)
        .contentShape(Rectangle())
    }
    #if os(macOS)
    .menuStyle(.borderlessButton)
    .fixedSize()
    #endif
    .padding(.vertical, -Self.scopeMenuTouchOutset)
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityIdentifier("review.week.filter")
  }
  #endif

  private var pastDue: [ReviewTaskSummary] {
    LorvexWeekReviewSentence.pastDue(review, decisionID: words.decision?.taskID)
  }

  private var otherPushed: [ReviewTaskSummary] {
    LorvexWeekReviewSentence.otherPushed(review, decisionID: words.decision?.taskID)
  }

  /// "Due 3 days ago", counted from today in the product time zone and
  /// measured from the preview clock when a capture pins it.
  private func dueDetail(_ task: ReviewTaskSummary) -> String? {
    guard let dueDate = task.dueDate,
      let ago = LorvexWeekReviewSentence.dueAgo(
        dayKey: dueDate, now: LorvexPreviewClock.now(in: .current), timeZone: productTimeZone)
    else { return nil }
    return words.dueLine(ago)
  }

  private func dayRow(_ entry: DailyReviewEntry) -> some View {
    let summary = activeScope == .all ? entry.summary.trimmedNilIfEmpty : nil
    let mood = activeScope == .all ? entry.mood : nil
    let energy = activeScope == .all ? entry.energyLevel : nil
    let spoken = [summary,
      mood.map { spokenRating(word: words.feelingWord($0), score: WeekJournalCopy.mood($0)) },
      energy.map { spokenRating(word: words.energyWord($0), score: WeekJournalCopy.energy($0)) }
    ]
      .compactMap { $0 }.joined(separator: ". ")
    return VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      Button { openDay(entry.date) } label: {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.m) {
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
            Text(words.dayLabel(entry.date)).font(.headline)
            if let summary {
              Text(userContent: summary).font(.body).lineLimitUnlessAccessibilitySize(3)
            }
            if mood != nil || energy != nil {
              ViewThatFits(in: .horizontal) {
                HStack(spacing: LorvexDesign.Spacing.m) {
                  ratingLabels(mood: mood, energy: energy)
                }
                .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
                  ratingLabels(mood: mood, energy: energy)
                }
              }
              .labelStyle(.titleAndIcon)
              .font(.subheadline)
              .foregroundStyle(.secondary)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          Image(systemName: "chevron.forward").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        }
        .padding(.vertical, LorvexDesign.Spacing.xs)
        #if os(iOS)
        .frame(minHeight: 44, alignment: .leading)
        #endif
        .contentShape(Rectangle())
      }
      .buttonStyle(LorvexTileButtonStyle())
      .accessibilityLabel(words.dayLabel(entry.date))
      .accessibilityValue(spoken)
      .accessibilityIdentifier("review.week.day.\(entry.date)")
      if activeScope == .all || activeScope == .wins, let win = entry.wins.trimmedNilIfEmpty {
        excerpt(win, label: WeekJournalCopy.wins)
      }
      ForEach(activeScope == .all || activeScope == .blockers ? ReviewBlocker.entries(in: entry) : []) { blocker in
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          excerpt(blocker.text, label: WeekJournalCopy.blockers)
          let linked = receipts.filter { $0.sourceDay == blocker.day && $0.excerpt == blocker.text }
          ForEach(linked) { receipt in
            Button { openTask(receipt.id) } label: {
              Label {
                Text(userContent: [receipt.title, receipt.plannedDay.map(words.dayLabel)]
                  .compactMap { $0 }.joined(separator: " · "))
              } icon: { Image(systemName: receipt.status == .completed ? receipt.status.statusSymbolName : "arrow.up.forward.square") }
              .padding(.vertical, LorvexReviewRowMetrics.rowPadding(LorvexDesign.Spacing.xxs))
              .contentShape(Rectangle())
            }
            .accessibilityValue(receipt.status.localizedName)
            .accessibilityHint(WeekJournalCopy.openTask)
            .accessibilityIdentifier("review.followup.receipt")
          }
          if linked.isEmpty, let followUp, followUp.history == nil || historyResult == .loaded(followUpRead) {
            Button { selectedBlocker = blocker } label: {
              Label(WeekJournalCopy.plan, systemImage: "calendar.badge.plus")
                .padding(.vertical, LorvexReviewRowMetrics.rowPadding(LorvexDesign.Spacing.xxs))
                .contentShape(Rectangle())
            }
            .accessibilityValue(blocker.text)
            .accessibilityIdentifier("review.followup.plan.\(entry.date).\(blocker.index)")
          }
        }
        .buttonStyle(.borderless)
        .font(.subheadline.weight(.medium))
        .padding(.leading, LorvexDesign.Spacing.s)
        .overlay(alignment: .leading) {
          Capsule().fill(.tint.opacity(0.4)).frame(width: 2).accessibilityHidden(true)
        }
      }
      if activeScope == .all || activeScope == .learnings, let learning = entry.learnings.trimmedNilIfEmpty {
        excerpt(learning, label: WeekJournalCopy.learnings)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func excerpt(_ text: String, label: String) -> some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
      if activeScope == .all {
        Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
      }
      Text(userContent: text).font(.body).lineLimitUnlessAccessibilitySize(3)
    }
    .accessibilityElement(children: .combine)
  }

  private func spokenRating(word: String, score: String) -> String {
    word == score ? score : "\(word), \(score)"
  }

  @ViewBuilder
  private func ratingLabels(mood: Int?, energy: Int?) -> some View {
    if let mood { Label(words.feelingWord(mood), systemImage: "face.smiling") }
    if let energy { Label(words.energyWord(energy), systemImage: "bolt") }
  }

}
