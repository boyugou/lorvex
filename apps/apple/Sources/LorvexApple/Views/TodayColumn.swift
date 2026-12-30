import LorvexCore
import SwiftUI

/// Today's main column, every task on it once.
///
/// The date and one line of facts open it, then the assistant's briefing and,
/// when the day holds more estimated work than free working time, one decision
/// that offers to move the least urgent work to tomorrow. What follows
/// depends on where the day's schedule stands
/// (``TodayColumnContent/schedulePlacement``):
///
/// - In the column: the day on the clock (``TodayScheduleSection``), calendar
///   events and timed tasks in time order, then the tasks without a time
///   under a "Tasks" label that shows only when a schedule stands above them.
///   Done leaves out finished timed tasks, which keep their place in the
///   schedule.
/// - Beside the column, in the day rail (``TodayDayRail``): one list of every
///   task, a timed one with its time on its row, and no labels. Suggested
///   times, while they wait for an answer, stand above the list. Done holds
///   everything finished today.
///
/// Either list puts started tasks first and the rest in the canonical order.
/// Quick Add stays in its own row below this scrolling column. Done folds
/// on request, since it is a record rather than work.
struct TodayColumn: View {
  @Bindable var store: AppStore
  /// The day as of this render, built once (``AppStore/todayColumnContent``).
  let content: TodayColumnContent
  @State private var suggestionSession = SuggestionReviewSession()
  @State private var planningDay: String?
  @Environment(\.undoManager) private var undoManager
  @State private var showsFullBriefing = false
  /// Whether the three-line limit cuts the briefing at the column's current
  /// width, which is what brings the "Show more" toggle.
  @State private var briefingHidesText = false

  private var page: LorvexCalmToday { content.page }
  private var nowMinutes: Int? { content.nowMinutes }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      header
      if suggestionSession.presented || !suggestionSession.added.isEmpty || !store.today.suggestions.isEmpty {
        TaskSuggestionsEntry(
          store: store, session: suggestionSession,
          followsBriefing: LorvexCalmToday.briefing(from: store.today.briefing) != nil
        )
        .padding(.top, LorvexDesign.Spacing.s)
      }
      if let item = content.featured {
        // A held row in the featured place has no cue: its task is done.
        TodayTaskRow(
          task: item.task, store: store, isBlocked: item.task.status.isActive && store.isBlocked(item.task),
          timeLabel: item.time.map { TodayCalmCopy.timeRange(start: $0.lowerBound, end: $0.upperBound) },
          timeIsRunning: item.isRunning, pushedLabel: Self.pushedLabel(for: item), workCue: content.workCue,
          isFeatured: true
        )
        .padding(.top, LorvexDesign.Spacing.m)
        .id(item.id)
      }
      // Keep the editor, the schedule disclosure and keyboard selection alive
      // when time passes or a task takes the lead.
      ForEach(sectionOrder, id: \.self) { section in
        switch section {
        case .routine:
          if let catalog = store.habits, catalog.habits.contains(where: { !$0.archived }) {
            routine(catalog).padding(.top, LorvexDesign.Spacing.m)
          }
        case .work:
          remainingWork
        }
      }
      if !content.doneListTasks.isEmpty {
        doneSection
          .padding(.top, LorvexDesign.Spacing.l)
      }
    }
    .frame(maxWidth: TodayPageMetrics.columnMaxWidth, alignment: .leading)
    .reduceMotionAnimation(LorvexDesign.Motion.standard, value: page)
    .sheet(isPresented: Binding(get: { planningDay != nil }, set: { if !$0 { planningDay = nil } })) {
      if let day = planningDay, let tomorrow = LorvexDateFormatters.ymdUTCAddingDays(day, days: 1),
        let load = page.overbooked
      {
        TodayTomorrowPlanSheet(
          store: store, dayKey: tomorrow, tasks: load.planningRows,
          todayRemaining: load.freeMinutes - load.workMinutes, suggestedIDs: Set(load.candidates.map(\.id))
        ) { chosen, committed in
          await store.moveTodayOverflow(chosen, on: day, undoManager: undoManager, onCommitted: committed)
        }
      }
    }
    .onChange(of: store.logicalTodayDateString) { planningDay = nil }
    .onChange(of: page.overbooked?.candidates.isEmpty != false) { _, unavailable in
      if unavailable { planningDay = nil }
    }
  }

  private enum DaySection { case routine, work }

  private var sectionOrder: [DaySection] {
    let leads =
      content.featured == nil
      && store.habits?.routineIsTimely(on: store.logicalTodayDateString, at: nowMinutes) == true
    return leads ? [.routine, .work] : [.work, .routine]
  }

  @ViewBuilder private var remainingWork: some View {
    if let overbooked = page.overbooked {
      overbookedWell(overbooked)
        .padding(.top, LorvexDesign.Spacing.l)
    }
    if showsSchedule {
      TodayScheduleSection(
        store: store, rows: content.schedule, nowMinutes: nowMinutes, workCue: content.workCue,
        items: Dictionary(page.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
      )
      .padding(.top, LorvexDesign.Spacing.l)
    } else if content.schedulePlacement == .besideColumn, let proposal = store.proposedDayTimes {
      TodaySuggestedTimesSection(
        store: store, proposal: proposal, dayRows: content.schedule, undoManager: undoManager
      )
      .padding(.top, LorvexDesign.Spacing.l)
      .transition(.opacity)
    }
    if !listItems.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        if showsSchedule {
          TodayColumnLabel(title: TodayCalmCopy.tasksTitle)
        }
        taskList
      }
      .padding(.top, LorvexDesign.Spacing.l)
    } else if page.items.isEmpty, !showsSchedule, let nowMinutes {
      LorvexSunArc(
        nowMinutes: nowMinutes, startLabel: TodayCalmCopy.sunStart, endLabel: TodayCalmCopy.sunEnd
      )
      .frame(height: 150)
      .padding(.horizontal, LorvexDesign.Spacing.xl)
      .padding(.top, LorvexDesign.Spacing.l)
      .accessibilityIdentifier("today.sun")
    }
  }

  private func routine(_ catalog: HabitCatalogSnapshot) -> some View {
    TodayHabitRoutine(
      catalog: catalog, day: store.logicalTodayDateString, nowMinutes: nowMinutes,
      checkIn: { await store.checkInHabit($0, on: store.logicalTodayDateString) },
      undoOne: { await store.adjustHabitCompletion($0, delta: -1) },
      skip: { await store.toggleHabitSkip($0) }
    ) { period, routine in
      try await store.core.saveHabitRoutine(routine, for: period)
      store.habits = try await store.core.loadHabits(date: store.logicalTodayDateString)
      await store.republishSurfacesAfterLocalMutation()
    }
  }

  // MARK: Header

  private var header: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      LorvexDayHeading(
        logicalDay: store.logicalTodayDateString,
        page: page, facts: TodayCalmCopy.facts(page.facts, workIsStated: page.overbooked != nil),
        nowMinutes: nowMinutes,
        delegated: TaskDisplayText.delegation(.withAssistant),
        done: TodayCalmCopy.doneTitle,
        open: { id in store.selectOnlyTodayTask(id) }
      )
      if let briefing = LorvexCalmToday.briefing(from: store.today.briefing) {
        briefingView(briefing)
          .padding(.top, LorvexDesign.Spacing.s)
      }
    }
  }

  /// The assistant's briefing in the system face, marked by the sparkles
  /// glyph rather than italics. One that takes more than three lines at the
  /// column's width opens on three, with a toggle for the rest; the heading
  /// can fold even a short note without hiding suggestions.
  private func briefingView(_ text: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: WorkspaceTaskColumns.markerSpacing) {
      Image(systemName: "sparkles")
        .foregroundStyle(LorvexDesign.Palette.accent)
        .frame(width: WorkspaceTaskColumns.markerWidth)
        .accessibilityHidden(true)
      LorvexBriefingDisclosure(
        title: TodayCalmCopy.briefingLabel, time: store.today.briefingTimeLabel
      ) {
        Text(userContent: text)
          .font(LorvexDesign.Typography.briefing)
          .foregroundStyle(.primary)
          .lorvexLineClamp(3, isClamped: !showsFullBriefing, hidesText: $briefingHidesText)
          .textSelection(.enabled)
        if briefingHidesText {
          Button(showsFullBriefing ? TodayCalmCopy.briefingLess : TodayCalmCopy.briefingMore) {
            lorvexAnimated(LorvexDesign.Motion.quick) { showsFullBriefing.toggle() }
          }
          .buttonStyle(.link)
          .font(LorvexDesign.Typography.secondaryText)
          .accessibilityIdentifier("today.briefing.toggle")
        }
      }
    }
    .padding(.vertical, LorvexDesign.Spacing.xs)
    .padding(.horizontal, LorvexDesign.Spacing.s)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .contain)
    .id(text)
    .id(store.today.briefingUpdatedAt)
    .onChange(of: text) { showsFullBriefing = false }
    .accessibilityIdentifier("today.briefing")
  }

  // MARK: The list

  /// The schedule stands in the column when that is its place and the day
  /// has anything on the clock (an event or a timed task) or suggested times
  /// are waiting for an answer.
  private var showsSchedule: Bool {
    content.schedulePlacement == .inColumn
      && (store.proposedDayTimes != nil || content.schedule.contains { $0.kind != .now })
  }

  /// The column's task list (``TodayColumnContent/listItems``).
  private var listItems: [LorvexCalmToday.Item] { content.listItems }

  /// The task list, started tasks first. Under an in-column schedule its
  /// tasks have no time; beside the rail a timed task reads its time on its
  /// row, "Until 12:30 PM" while that time runs.
  /// Defer offscreen rows on long days.
  private var taskList: some View {
    LazyVStack(alignment: .leading, spacing: 0) {
      ForEach(listItems) { item in
        TodayTaskRow(
          task: item.task, store: store,
          isBlocked: item.task.status.isActive && store.isBlocked(item.task),
          timeLabel: item.time.map { time in
            item.isRunning
              ? TodayCalmCopy.untilLabel(end: time.upperBound)
              : TodayCalmCopy.timeRange(start: time.lowerBound, end: time.upperBound)
          },
          timeIsRunning: item.isRunning,
          pushedLabel: Self.pushedLabel(for: item)
        )
        .id(item.id)
      }
    }
    .accessibilityIdentifier("today.list")
  }

  /// "Pushed 3 times" once a task has been deferred often.
  static func pushedLabel(for item: LorvexCalmToday.Item) -> String? {
    item.task.deferCount >= LorvexCalmToday.deferredOftenThreshold
      ? TodayCalmCopy.pushedLabel(item.task.deferCount) : nil
  }

  // MARK: Overbooked

  /// Today holds more estimated work than free working time: one well says so
  /// and offers to move the named tasks to tomorrow. With nothing that can move
  /// on its own, it states the fact alone.
  @ViewBuilder
  private func overbookedWell(_ overbooked: LorvexCalmToday.Overbooked) -> some View {
    let title = TodayCalmCopy.overbookedTitle(overbooked)
    let message = TodayCalmCopy.overbookedMessage(overbooked)
    Group {
      if overbooked.candidates.isEmpty {
        LorvexDecisionWell(title: title, message: message)
      } else {
        LorvexDecisionWell(
          title: title, message: message, actionTitle: ReviewTomorrowPlanSheet.title + "…",
          actionIdentifier: "today.overbooked.action"
        ) {
          planningDay = store.logicalTodayDateString
        }
      }
    }
    .transition(.opacity)
    .accessibilityIdentifier("today.overbooked")
  }

  // MARK: Done

  /// What is already done today, newest first; the header folds it away and
  /// counts the rows only while they are folded, since open rows are their own
  /// count.
  private var doneSection: some View {
    VStack(alignment: .leading, spacing: 0) {
      Button {
        lorvexAnimated(LorvexDesign.Motion.quick) { store.isTodayDoneCollapsed.toggle() }
      } label: {
        // A record rather than work, so a quiet line, not a section title.
        HStack(spacing: WorkspaceTaskColumns.markerSpacing) {
          LorvexDisclosureChevron(isExpanded: !store.isTodayDoneCollapsed)
            .imageScale(.small)
            .foregroundStyle(.tertiary)
            .frame(width: WorkspaceTaskColumns.markerWidth)
          HStack(spacing: LorvexDesign.Spacing.xs) {
            Text(TodayCalmCopy.doneTitle)
            if store.isTodayDoneCollapsed {
              Text("\(content.doneListTasks.count)")
                .monospacedDigit()
                .transition(.opacity)
            }
          }
          Spacer(minLength: 0)
        }
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.secondary)
        .padding(.horizontal, LorvexDesign.Spacing.s)
        .padding(.bottom, LorvexDesign.Spacing.xxs)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityAddTraits(.isHeader)
      .lorvexFoldState(isExpanded: !store.isTodayDoneCollapsed)
      .accessibilityIdentifier("today.done.toggle")
      if !store.isTodayDoneCollapsed {
        LazyVStack(alignment: .leading, spacing: 0) {
          ForEach(content.doneListTasks) { task in
            // A finished task is not held up. A task just reopened stays in
            // this list until the list is read again, and is open by then.
            TodayTaskRow(
              task: task, store: store, isBlocked: task.status == .open && store.isBlocked(task))
          }
        }
      }
    }
    .accessibilityIdentifier("today.done")
  }
}

/// Sits outside the scroller so adding several tasks keeps the current
/// reading position. The day rail gets its full height alongside this field.
struct TodayQuickAdd: View {
  let store: AppStore
  @State private var choosing = false
  @State private var hasChoices = false

  private struct Availability: Equatable {
    let day: String
    let revision: UInt64
  }

  var body: some View {
    VStack(spacing: LorvexDesign.Spacing.s) {
      if choosing {
        TodayTaskPicker(store: store, close: { choosing = false })
          .transition(.opacity)
      }
      HStack(spacing: LorvexDesign.Spacing.m) {
        capture
        if !choosing && hasChoices {
          Button {
            choosing = true
          } label: {
            ViewThatFits(in: .horizontal) {
              Label(CalendarPlanRailCopy.title, systemImage: "tray.full")
                .fixedSize()
              Image(systemName: "tray.full")
            }
            .font(LorvexDesign.Typography.secondaryText.weight(.medium))
            .frame(minWidth: 30, minHeight: 32)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .foregroundStyle(.secondary)
          .help(CalendarPlanRailCopy.title)
          .accessibilityLabel(CalendarPlanRailCopy.title)
          .accessibilityIdentifier("today.plan.open")
        }
      }
    }
    .frame(maxWidth: TodayPageMetrics.columnMaxWidth)
    .reduceMotionAnimation(LorvexDesign.Motion.quick, value: choosing)
    .onChange(of: store.logicalTodayDateString) { choosing = false }
    .task(id: Availability(day: store.logicalTodayDateString, revision: store.taskDataGeneration)) {
      let page = try? await store.core.listTasks(query: .todayAdditions(limit: 1))
      guard !Task.isCancelled else { return }
      hasChoices = page?.tasks.isEmpty != true
      if !hasChoices { choosing = false }
      #if DEBUG
        if hasChoices, LorvexUIPreview.isActive && CommandLine.arguments.contains("-uiPreviewTodayChoices") {
          choosing = true
        }
      #endif
    }
  }

  private var capture: some View {
    QuickAddRow(
      draft: store.inlineDraft(for: .today),
      placeholder: String(
        localized: "today.quick_add.placeholder", defaultValue: "Add a task for today",
        table: "Localizable", bundle: LorvexL10n.bundle),
      edge: .bottom,
      focusToken: store.quickAddFocusToken,
      claimFocus: store.claimQuickAddFocus,
      openTask: store.inspectRelatedTask, store: store
    ) { line in
      await store.createInlineTask(
        line.text, destination: .today, keepOriginalTitle: line.keepOriginal, corrections: line.corrections)
    }
    .frame(maxWidth: .infinity)
  }
}
