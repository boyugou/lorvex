import LorvexCore
import SwiftUI

private enum CalendarWorkspaceDayMetrics {
  /// Past this a single day's blocks are bars whose title and end sit an arm's
  /// length apart.
  static let maxWidth: CGFloat = 720
}

struct CalendarWorkspaceView: View {
  @Bindable var store: AppStore
  @Environment(MainWindowLayout.self) private var windowLayout: MainWindowLayout?
  @Environment(WorkspaceToolbarContext.self) private var toolbarContext: WorkspaceToolbarContext?
  @Environment(\.mainCalendarEventActions) private var mainEventActions
  @State private var detachedEventActions = CalendarEventActions()
  @State private var toolbarLayout = WorkspaceToolbarLayout(workspace: .calendar)
  /// The day the calendar is on, and the one date every mode shows from: Day
  /// shows it, Week the week containing it, Month the month containing it.
  /// Stepping moves it by the visible period and the toolbar chip's popover
  /// marks it, so switching modes always lands on the period that holds the
  /// day the person was looking at.
  @State private var anchorDate: Date
  /// Persisted like the Tasks workspace's `isTableMode`, so the chosen view
  /// (Day/Week/Month) survives navigation and relaunch.
  @AppStorage("calendar.workspace.mode") private var mode: CalendarPresentationMode = .week
  /// Whether to show unplanned tasks beside the grid when no event is open.
  @AppStorage("calendar.workspace.planRail") private var showsPlanRail = false
  /// The most rows each day shows in the day and week grids' all-day strip,
  /// which the person sets by dragging the strip's bottom edge.
  @AppStorage("calendar.workspace.allDayRows") private var allDayRows = CalendarAllDayRows.defaultRows
  @Environment(AppSettingsStore.self) private var settings: AppSettingsStore?
  @AppStorage(LorvexCalendarOffer.dismissedKey) private var calendarOfferDismissed = false
  @State private var systemHasNotAsked = false
  /// The day a search result moved the grid to. A step, a mode switch, or the
  /// Today button changes the period without it, which ends the search; moving
  /// to this day does not.
  @State private var revealedDay: Date?

  /// The grid (`CalendarWeekGridView`) lays out from `@Environment(\.calendar)`,
  /// so the workspace's week math (step, week range, "is current") reads the same
  /// environment calendar to stay consistent with what's rendered.
  @Environment(\.calendar) var calendar

  /// Opens on the day another surface asked for
  /// (``AppStore/calendarPendingDayKey``), else on today.
  init(store: AppStore) {
    self.store = store
    let calendar = Calendar.current
    _anchorDate = State(
      initialValue: PlannedDayBridge.displayDate(
        forLogicalDay: store.calendarPendingDayKey ?? store.logicalTodayDateString,
        timeZone: calendar.timeZone)
        ?? calendar.startOfDay(for: Date()))
  }

  private var eventActions: CalendarEventActions { mainEventActions ?? detachedEventActions }

  var body: some View {
    if mainEventActions != nil {
      workspace
    } else {
      workspace.calendarEventActions(detachedEventActions, store: store)
    }
  }

  private var workspace: some View {
    let event = store.selectedCalendarEvent
    let inlineEvent = mainEventActions == nil ? event : nil
    let slide = inspectorSlideWidths
    // The event remains selected during dismissal. Restore the rail behind
    // the outgoing inspector as soon as the grid takes its final width.
    let returning = slide != nil && windowLayout?.inspectorIsLeaving == true
    return GeometryReader { proxy in
      // Keep a matching rail underneath the incoming inspector. Hiding it
      // immediately leaves a blank strip until the inspector catches up.
      let covered =
        showsPlanRail && event != nil && !returning
        && slide?.coversPlanRail(height: proxy.size.height, mode: mode) == true
      let railVisible = showsPlanRail && (event == nil || returning || covered)
      let showsTrailingPanel = railVisible || inlineEvent != nil
      let width = covered ? slide?.withoutInspector : slide?.settled
      let size = CGSize(width: width ?? proxy.size.width, height: proxy.size.height)
      let plan = CalendarPlanPlacement.resolve(in: size, mode: mode)
      // A detached event editor still needs a full-height column.
      let placement = inlineEvent == nil ? plan : .trailing
      let panel = placement.panelSize(visible: showsTrailingPanel)
      placement.layout {
        calendarColumn(planBelow: plan.isBottom)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        if showsTrailingPanel { Divider() }
        if showsPlanRail || inlineEvent != nil {
          trailingPanel(event: inlineEvent, railVisible: railVisible, planBelow: placement.isBottom)
            .frame(width: panel.width, height: panel.height)
            .clipped()
            .disabled(covered)
            .allowsHitTesting(!covered)
            .accessibilityHidden(!showsTrailingPanel || covered)
        }
      }
      .frame(width: width, alignment: .leading)
      .frame(maxWidth: .infinity, alignment: .leading)
      .clipped()
      .transaction(value: showsTrailingPanel) { $0.animation = nil }
      .transaction { if slide != nil { $0.animation = nil } }
    }
    .background(WorkspaceToolbarOwner(layout: toolbarLayout))
    .onAppear {
      systemHasNotAsked = LorvexCalendarOffer.systemHasNotAsked
      if toolbarLayout.isRetired { toolbarLayout = WorkspaceToolbarLayout(workspace: .calendar) }
      toolbarLayout.calendarMode = $mode
      toolbarContext?.prepare(toolbarLayout)
      #if DEBUG
        if LorvexUIPreview.isActive && CommandLine.arguments.contains("-uiPreviewResponse") {
          LorvexUIPreview.responseRail = planRailVisibility
        }
      #endif
    }
    // The system's question can be answered from Settings with this page open.
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      systemHasNotAsked = LorvexCalendarOffer.systemHasNotAsked
    }
    .onDisappear {
      if let toolbarContext { toolbarContext.retire(toolbarLayout) } else { toolbarLayout.retire() }
      #if DEBUG
        if LorvexUIPreview.isActive { LorvexUIPreview.responseRail = nil }
      #endif
    }
    .focusedSceneValue(
      \.lorvexCalendarCommandContext,
      LorvexCalendarCommandContext(
        mode: $mode, showsPlanRail: planRailVisibility, isViewingCurrent: isViewingCurrent,
        jumpToCurrent: jumpToCurrent))
  }

  private var inspectorSlideWidths: MainWindowLayout.WorkspaceWidths? {
    guard mainEventActions != nil, let windowLayout else { return nil }
    return windowLayout.inspectorSlideWidths(
      inspectorOpen: windowLayout.presentsInspector(wanted: store.isMainInspectorOpen),
      showsTask: windowLayout.inspectorShowsTask(selected: store.mainInspectorShowsTask))
  }

  private var planRailVisibility: Binding<Bool> {
    Binding(
      get: { showsPlanRail && store.selectedCalendarEvent == nil },
      set: { visible in
        showsPlanRail = visible
        if visible { store.clearSelectedCalendarEvent() }
      })
  }

  private func trailingPanel(event: CalendarTimelineEvent?, railVisible: Bool, planBelow: Bool) -> some View {
    ZStack(alignment: .topLeading) {
      if showsPlanRail {
        // Keep the rail mounted while inspecting an event to preserve search and scroll.
        CalendarPlanRail(
          store: store, openTask: { store.selectTaskFromList($0.id) }, isVisible: railVisible, belowGrid: planBelow)
      }
      if let event {
        CalendarEventInspector(
          event: event,
          actions: .manage(
            edit: { eventActions.beginEditing(event, store: store) },
            requestDelete: { eventActions.requestDelete(event) }),
          close: { store.clearSelectedCalendarEvent() },
          resolveSource: { await store.calendarEventSource(for: $0) },
          fixedWidth: nil,
          selectCopy: { store.selectCalendarEvent($0) }
        )
        .transition(.identity)
      }
    }
    .transition(.identity)
  }

  private func toolbar(planBelow: Bool) -> CalendarWorkspaceToolbar {
    CalendarWorkspaceToolbar(
      anchorDate: $anchorDate,
      mode: $mode,
      showsPlanRail: planRailVisibility,
      periodTitle: periodTitle,
      isViewingCurrent: isViewingCurrent,
      step: step,
      jumpToCurrent: jumpToCurrent,
      createEvent: { eventActions.beginCreating(store: store) },
      toolbarLayout: toolbarLayout,
      showsModePicker: toolbarContext == nil, planBelow: planBelow
    )
  }

  private var offersSystemCalendar: Bool {
    guard !calendarOfferDismissed, !store.hasActiveSearch else { return false }
    #if DEBUG
      if LorvexUIPreview.isActive { return CommandLine.arguments.contains("-uiPreviewCalendarOffer") }
    #endif
    return systemHasNotAsked && store.eventKitCoordinator != nil && !store.eventKitIntegrationEnabled
  }

  private func calendarColumn(planBelow: Bool) -> some View {
    VStack(spacing: 0) {
      CalendarWorkspaceHeader(title: periodTitle, subtitle: dayLoad ?? "", toolbar: toolbar(planBelow: planBelow))

      Divider()

      if let settings, offersSystemCalendar {
        LorvexCalendarOffer(
          turnOn: {
            await store.turnOnSystemCalendar(settings: settings)
            systemHasNotAsked = LorvexCalendarOffer.systemHasNotAsked
          },
          dismiss: { calendarOfferDismissed = true }
        )
        .controlSize(.small)
        .padding(.leading, WorkspaceTaskColumns.textLeading)
        .padding(.trailing, WorkspaceTaskColumns.edge)
        .padding(.vertical, LorvexDesign.Spacing.s)
        Divider()
      }

      Group {
        switch mode {
        case .day:
          CalendarWeekGridView(
            store: store,
            weekStart: visiblePeriod.start,
            visibleDayCount: 1,
            selectEvent: { store.toggleEventInspector($0) },
            editEvent: { eventActions.beginEditing($0, store: store) },
            requestDeleteEvent: { eventActions.requestDelete($0) },
            openTask: { task in
              store.selectTaskFromList(task.id)
            },
            createAt: { date, minutes, duration in
              eventActions.activeSheet = store.newCalendarEventDraft(
                date: date, minutes: minutes, durationMinutes: duration, dayCalendar: calendar)
            },
            // The page's title already names the one day.
            showsDayHeader: false,
            allDayRows: $allDayRows,
            maxDisplayedLanes: 6,
            maxDayWidth: CalendarWorkspaceDayMetrics.maxWidth
          )
        case .week:
          CalendarWeekGridView(
            store: store,
            weekStart: weekStart,
            selectEvent: { store.toggleEventInspector($0) },
            editEvent: { eventActions.beginEditing($0, store: store) },
            requestDeleteEvent: { eventActions.requestDelete($0) },
            openTask: { task in
              store.selectTaskFromList(task.id)
            },
            createAt: { date, minutes, duration in
              eventActions.activeSheet = store.newCalendarEventDraft(
                date: date, minutes: minutes, durationMinutes: duration, dayCalendar: calendar)
            },
            allDayRows: $allDayRows
          )
        case .month:
          CalendarMonthGridView(
            store: store,
            monthAnchor: monthAnchor,
            selectEvent: { store.toggleEventInspector($0) },
            editEvent: { eventActions.beginEditing($0, store: store) },
            requestDeleteEvent: { eventActions.requestDelete($0) },
            openTask: { task in
              store.selectTaskFromList(task.id)
            },
            openDay: { navigateToDay($0) },
            createEvent: { createEvent(on: $0) }
          )
        }
      }
      // The grid stays in the hierarchy under the search results, so the period
      // it shows and its scroll position are still there when the search
      // clears; it is hidden from VoiceOver while the results cover it.
      .accessibilityHidden(store.hasActiveSearch)
      .overlay {
        if store.hasActiveSearch {
          CalendarSearchResultsView(
            store: store, calendar: calendar,
            reveal: { reveal($0) },
            edit: { eventActions.beginEditing($0, store: store) },
            requestDelete: { eventActions.requestDelete($0) }
          )
          .contentShape(Rectangle())
        }
      }
    }
    .navigationTitle(String(localized: SidebarSelection.calendar.macOSLocalizedTitle))
    .toolbar { toolbar(planBelow: planBelow) }
    .lorvexOpenDestinationActivity(selection: .calendar, isActive: store.selection == .calendar)
    // A step, a day picked outside the visible period, and a mode switch all
    // change the period on screen; a day picked inside it changes nothing.
    .onChange(of: visiblePeriod) { _, _ in
      fetchVisiblePeriod()
    }
    // The toolbar's steps, Today button, and mode picker stay in reach while
    // the results cover the grid; each acts on the grid, so it ends the search
    // and shows the result. Moving to the day a result revealed does not.
    .onChange(of: anchorDate) { _, day in
      if let revealedDay, calendar.isDate(day, inSameDayAs: revealedDay) { return }
      store.searchText = ""
    }
    .onChange(of: mode) { _, _ in
      store.searchText = ""
    }
    .onChange(of: store.taskDataGeneration) { _, _ in
      // The store has read task data again after a change. Fetch the period
      // this view shows, so its task pills follow a change to a task on any
      // day in it, and so the grid gets its own period back when another
      // surface loading today's schedule replaced the window the store holds.
      // The Today snapshot is no trigger for this: a task planned for another
      // day leaves it as it was. This view is mounted only while the calendar
      // is on screen.
      fetchVisiblePeriod()
    }
    // A day asked for while the calendar is on screen moves it there. One
    // asked for before it appeared already chose its first day in `init`, so
    // appearing only clears it.
    .onChange(of: store.calendarPendingDayKey) { _, dayKey in
      guard let dayKey else { return }
      if let day = PlannedDayBridge.displayDate(forLogicalDay: dayKey, timeZone: calendar.timeZone) {
        anchorDate = day
      }
      store.calendarPendingDayKey = nil
    }
    .onAppear {
      store.calendarPendingDayKey = nil
      fetchVisiblePeriod()
    }
    .task {
      // The day and week headers size each day's load against the working
      // window; Today loads it too, but Plan can be the first workspace opened.
      if store.workdayEndMinutes == nil { await store.loadWorkdayWindow() }
    }
  }

  /// The first day of the week containing `anchorDate`: the week grid's first
  /// column.
  private var weekStart: Date {
    CalendarPresentationMode.week.periodStart(containing: anchorDate, calendar: calendar)
  }

  /// The first day of the month containing `anchorDate`.
  private var monthAnchor: Date {
    CalendarPresentationMode.month.periodStart(containing: anchorDate, calendar: calendar)
  }

  private var visiblePeriod: CalendarVisiblePeriod {
    CalendarVisiblePeriod(mode: mode, anchor: anchorDate, calendar: calendar)
  }

  private var isViewingCurrent: Bool {
    let today = logicalTodayAnchor
    switch mode {
    case .day:
      return calendar.isDate(anchorDate, inSameDayAs: today)
    case .week:
      return calendar.isDate(
        weekStart,
        inSameDayAs: CalendarGridModel.startOfWeek(
          containing: today, calendar: calendar))
    case .month:
      return calendar.isDate(
        monthAnchor,
        equalTo: CalendarMonthGridModel.startOfMonth(containing: today, calendar: calendar),
        toGranularity: .month)
    }
  }

  private var logicalTodayAnchor: Date {
    PlannedDayBridge.displayDate(
      forLogicalDay: store.logicalTodayDateString,
      timeZone: calendar.timeZone)
      ?? calendar.startOfDay(for: Date())
  }

  private var periodTitle: String { mode.periodTitle(of: anchorDate, today: logicalTodayAnchor, calendar: calendar) }

  /// How full the one day on screen is, which the week's header says under
  /// each day's number.
  private var dayLoad: String? {
    guard mode == .day else { return nil }
    let day = CalendarGridModel.buildDays(
      rangeStart: visiblePeriod.start, dayCount: 1, calendar: calendar,
      events: store.calendarTimeline?.events ?? [], tasks: store.scheduledTasks,
      dayKeyFor: { AppStore.ymdFormatter.string(from: $0) })
    return store.calendarLoad(day).days.first.flatMap(CalendarWeekDayLoadCaption.init)?.sentence
  }

  /// Moves `anchorDate` by one visible period. A week step keeps the weekday
  /// and a month step the day of the month, so a later switch to Day opens the
  /// matching day of the new period.
  private func step(_ direction: Int) {
    anchorDate = mode.anchor(anchorDate, steppedBy: direction, calendar: calendar)
  }

  private func jumpToCurrent() {
    anchorDate = logicalTodayAnchor
  }

  /// Opens the create-event sheet for a month-grid day: an event today starts at
  /// the next full hour, like the toolbar's, and one on another day at 9 AM.
  private func createEvent(on day: Date) {
    if calendar.isDate(day, inSameDayAs: logicalTodayAnchor) {
      eventActions.beginCreating(store: store)
    } else {
      eventActions.activeSheet = store.newCalendarEventDraft(
        date: day, minutes: 9 * 60, dayCalendar: calendar)
    }
  }

  /// Opens a month-grid cell's day in Day mode.
  private func navigateToDay(_ date: Date) {
    anchorDate = date
    mode = .day
  }

  /// Shows a search result: its detail in the inspector and, behind the
  /// results, the grid on the day it starts, which loads the window that holds
  /// it so the inspector can resolve it.
  private func reveal(_ event: CalendarTimelineEvent) {
    if let day = PlannedDayBridge.displayDate(
      forLogicalDay: event.startDate, timeZone: calendar.timeZone)
    {
      revealedDay = day
      anchorDate = day
    }
    store.selectCalendarEvent(event)
  }

  /// Loads the visible period's timeline. Day and Week load the store's
  /// default window from their first day, which also covers the next step;
  /// Month loads exactly the whole weeks its grid shows.
  private func fetchVisiblePeriod() {
    let period = visiblePeriod
    let monthGrid = CalendarMonthGridModel.gridRange(
      forMonthContaining: period.start, calendar: calendar)
    Task {
      do {
        switch period.mode {
        case .day, .week:
          try await store.refreshCalendarTimeline(anchorDate: period.start)
        case .month:
          try await store.refreshCalendarTimeline(
            anchorDate: monthGrid.start, dayCount: monthGrid.dayCount)
        }
      } catch {
        store.toastMessage = Self.timelineLoadErrorMessage
      }
    }
  }

  /// Actionable hint instead of the raw EventKit/sync error, whose
  /// `localizedDescription` ("…(LorvexSync.EnqueueError error 2.)") is meaningless
  /// to a user. A failed timeline load is almost always missing calendar access.
  private static var timelineLoadErrorMessage: String {
    String(
      localized: "calendar.timeline.load_error",
      defaultValue:
        "Couldn’t load calendar events. Check that Lorvex has calendar access in System Settings.",
      table: "Localizable",
      bundle: LorvexL10n.bundle
    )
  }

}
