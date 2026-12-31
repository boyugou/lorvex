import LorvexCore
import SwiftUI

/// Phone-native calendar time grid: one vertical time axis (hour gutter on
/// the left, events as lane-packed blocks, all-day strip on top, live
/// now-line) whose two modes, Day and Week, differ only in how many days it
/// shows; Month mode is ``MobileCalendarMonthView``. Day mode shows one
/// day on a phone held upright (two or three on a wide iPad, with the agenda
/// beside it), swiped by day, under a week strip that jumps to any day of the
/// week. A phone on its side has the width of three days and the height of a
/// few hours, so Day mode shows three days there, each named by its column
/// header, without the week strip. Week mode has a seven-day grid for
/// comparing times and an agenda for reading appointments. Both share a
/// week offset, focused weekday, event sheet and date range. The agenda is
/// the default at accessibility text sizes.
///
/// Reuses the hoisted pure `CalendarGridModel` lane packer for the visible
/// day(s) and the mobile store's existing `loadCalendarTimeline` fetch path
/// (windowed around the visible date via `refreshCalendarTimeline(around:)`),
/// so it never forks the data path. Tapping a block opens the existing mobile
/// edit sheet; tapping an empty slot prefills + opens the create sheet.
@MainActor
public struct MobileCalendarDayView: View {
  @Bindable var store: MobileStore
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  /// Compact on a phone on its side.
  @Environment(\.verticalSizeClass) private var verticalSizeClass

  @Environment(\.dynamicTypeSize) private var typeSize
  @AppStorage("calendar.week.prefersAgenda") private var standardAgenda = false
  @AppStorage("calendar.week.accessibilityPrefersAgenda") private var accessibilityAgenda = true

  private var showsWeekAgenda: Bool {
    typeSize.isAccessibilitySize ? accessibilityAgenda : standardAgenda
  }

  /// When true, the grid shows the seven days of a week and pages by week.
  var weekMode: Bool = false
  @State var pages = MobileCalendarPages(selection: 0)
  var dayOffset: Int { pages.selection }
  @State var chosenWeekDay: Date?
  /// In week mode, the day of the visible week a switch to Day mode opens, in
  /// days from the week's first day. It starts on today, or on the day Day
  /// mode handed over, and keeps its weekday as the weeks page.
  @State var weekDayIndex = 0
  @State var agendaJumpCount = 0
  @State var loadedAnchor: Date?
  @State var isShowingCreateEvent = false
  @State var editingEvent: CalendarTimelineEvent?
  @State private var weekItems: MobileCalendarWeekItems?
  @State private var overlap: MobileCalendarWeekOverlap?
  @State private var pendingSelection: MobileCalendarWeekSelection?
  /// The deletion the grid is asking about, shared by every block and pill so
  /// one question shows at a time. Its ``MobileCalendarEventDeletion/Request/scope``
  /// is the page that raised it (``pageScope(startingOn:)``).
  @State private var eventPendingDeletion: MobileCalendarEventDeletion.Request?
  /// The calendar's width, so the mode picker names the day grid ("Day",
  /// "3 Days") even while the week is showing. The day count is derived when
  /// the picker draws rather than stored, because it also depends on the
  /// size class, which can settle after the width is first measured.
  @State private var calendarWidth: CGFloat = 0
  /// The pager's width, handed to each page so its column is drawn once, at
  /// its final width, when it is built. 0 until measured.
  @State private var pagerWidth: CGFloat = 0

  let calendar = Calendar.current
  var span: MobileCalendarSpan { MobileCalendarSpan(today: today, calendar: calendar) }
  private var pageRange: ClosedRange<Int> {
    pages.range(within: weekMode ? span.weekOffsets : span.dayOffsets)
  }

  /// Opens on the day a mode switch handed over
  /// (``MobileStore/calendarPendingDay(in:)``), or on today. The view starts
  /// on that day rather than moving there once it appears, so the week strip
  /// takes its first position on the right week.
  public init(store: MobileStore, weekMode: Bool = false) {
    self.store = store
    self.weekMode = weekMode
    let pending = store.calendarPendingDay(in: calendar)
    let day = span.day(pending ?? today)
    _pages = State(initialValue: MobileCalendarPages(selection: offset(showing: day)))
    _chosenWeekDay = State(initialValue: weekMode && pending != nil ? day : nil)
    _weekDayIndex = State(initialValue: Self.dayIndexInWeek(of: day, calendar: calendar))
  }

  var today: Date { store.calendarToday(in: calendar) }

  var productClock: LorvexProductDayClock {
    LorvexProductDayClock(logicalDay: store.logicalTodayString, timeZone: store.logicalTimeZone)
  }

  /// The events of the loaded window.
  var loadedEvents: [CalendarTimelineEvent] {
    store.calendarTimeline?.events ?? []
  }

  /// First day of the current week, honoring the locale's first weekday.
  var weekStart: Date {
    calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
  }

  func date(forOffset offset: Int) -> Date {
    if weekMode {
      return calendar.date(byAdding: .day, value: offset * 7, to: weekStart) ?? weekStart
    }
    return calendar.date(byAdding: .day, value: offset, to: today) ?? today
  }

  var visibleDate: Date { date(forOffset: dayOffset) }

  /// A date chosen in the browser, via a link or in another mode stays
  /// visibly selected while its week is showing.
  var selectedWeekDay: Date? {
    guard weekMode, let chosenWeekDay, calendar.isDate(chosenWeekDay, inSameDayAs: modeSwitchDay) else { return nil }
    return chosenWeekDay
  }

  var defaultCreateDate: Date {
    Self.defaultCreateDate(
      weekMode: weekMode,
      visibleDate: visibleDate,
      today: today,
      calendar: calendar,
      agendaDay: showsWeekAgenda ? modeSwitchDay : selectedWeekDay)
  }

  /// Use the agenda focus or the date selected in the grid. Without a
  /// selection, use today in the current week and the first day elsewhere.
  nonisolated static func defaultCreateDate(
    weekMode: Bool,
    visibleDate: Date,
    today: Date,
    calendar: Calendar,
    agendaDay: Date? = nil
  ) -> Date {
    guard weekMode else { return visibleDate }
    if let agendaDay { return agendaDay }
    let visibleWeekStart = CalendarGridModel.startOfWeek(
      containing: visibleDate, calendar: calendar)
    let currentWeekStart = CalendarGridModel.startOfWeek(containing: today, calendar: calendar)
    return calendar.isDate(visibleWeekStart, inSameDayAs: currentWeekStart)
      ? today
      : visibleWeekStart
  }

  public var body: some View {
    Group {
      if weekMode {
        VStack(spacing: 0) {
          MobileCalendarWeekHeader(
            title: LorvexDateFormatters.weekRange(startingOn: visibleDate, now: today, calendar: calendar),
            selectedDay: modeSwitchDay, today: today, choose: jump,
            showsAgenda: showsWeekAgenda, offset: $pages.selection,
            pageRange: pageRange,
            isOnToday: dayOffset == 0
              && ((!showsWeekAgenda && selectedWeekDay == nil) || calendar.isDate(modeSwitchDay, inSameDayAs: today)),
            modePicker: horizontalSizeClass == .regular ? modePicker : nil,
            goToToday: { jump(to: today) },
            toggleLayout: {
              if typeSize.isAccessibilitySize { accessibilityAgenda.toggle() } else { standardAgenda.toggle() }
            })
          if showsWeekAgenda {
            weekAgenda
          } else {
            pager(dayCount: 7).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
          }
        }
      } else if horizontalSizeClass == .regular || verticalSizeClass == .compact {
        GeometryReader { geo in
          let dayCount = dayCount(for: geo.size.width)
          if usesAgendaPanel(for: geo.size.width) {
            regularBody(dayCount: dayCount)
          } else {
            dayGrid(dayCount: dayCount)
          }
        }
      } else {
        dayGrid(dayCount: 1)
      }
    }
    .navigationTitle(MobileDestination.calendar.title)
    // Inline title: a large title over a TabView grid reserves a big empty
    // collapse band (the week grid otherwise floated mid-screen), and a compact
    // title is the right idiom for a calendar anyway.
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar {
      MobileCalendarToolbar(
        modePicker: modePicker, isCompactWidth: horizontalSizeClass != .regular,
        createEvent: {
          store.calendarDraft = .timedDefault(
            on: defaultCreateDate, now: store.now(), calendar: calendar, timeZone: store.logicalTimeZone)
          isShowingCreateEvent = true
        })
    }
    .onGeometryChange(for: CGFloat.self) {
      $0.size.width
    } action: { width in
      calendarWidth = width
    }
    .task(id: visibleDate) {
      await ensureWindowLoaded()
    }
    .task {
      if store.workdayEndMinutes == nil { await store.loadWorkdayWindow() }
    }
    .onAppear {
      if let day = store.consumeCalendarPendingDay(in: calendar) { jump(to: day) }
    }
    .onChange(of: store.calendarPendingDayKey) {
      if let day = store.consumeCalendarPendingDay(in: calendar) { jump(to: day) }
    }
    #if DEBUG
      .onAppear {
        // Dev/QA only: the `lorvex://sheet/event` screenshot hook raises the
        // New Event sheet on a staged draft so it can be captured without a tap.
        if let draft = MobileCalendarDebugState.takeInitialCreateDraft() {
          store.calendarDraft = draft
          isShowingCreateEvent = true
        }
      }
    #endif
    .sheet(isPresented: $isShowingCreateEvent) {
      MobileStoreCreateCalendarEventSheet(store: store, isPresented: $isShowingCreateEvent)
    }
    .sheet(item: $weekItems, onDismiss: openSelection) { day in
      MobileCalendarWeekItemSheet(store: store, day: day, calendar: calendar) { selection in
        pendingSelection = selection
        weekItems = nil
      }
    }
    .sheet(item: $overlap, onDismiss: openSelection) { group in
      MobileCalendarWeekOverlapSheet(store: store, group: group, calendar: calendar) { selection in
        pendingSelection = selection
        overlap = nil
      }
    }
    .sheet(item: $editingEvent) { event in
      MobileStoreCalendarEventSheet(
        event: event,
        store: store,
        // See CalendarWorkspaceView: constant-true getter avoids the
        // double-dismiss flash from deriving the binding off `editingEvent`,
        // which `.sheet(item:)` already owns.
        isPresented: Binding(
          get: { true },
          set: { if !$0 { editingEvent = nil } }
        )
      )
    }
  }

  private var modePicker: MobileCalendarModePicker {
    MobileCalendarModePicker(
      mode: store.calendarPresentationMode, gridDayCount: dayCount(for: calendarWidth),
      switchMode: { switchMode(to: $0) })
  }

  /// Whether the week strip sits over the grid: in Day mode, except on a phone
  /// on its side, where the strip would take the height of an hour from a
  /// grid that shows only a few. Week mode's column headers already name
  /// every day of the week, and so do the three columns of a phone on its
  /// side.
  var showsWeekStrip: Bool {
    !weekMode && verticalSizeClass != .compact
  }

  // The time grid in either mode. Its text stops growing at the largest
  // standard size: the week strip, column headers, and hour rows have fixed
  // geometry, so at accessibility sizes weekday names would break letter by
  // letter and event titles would clip. The agenda beside it keeps growing.
  func dayGrid(dayCount: Int) -> some View {
    let months = Self.visibleMonths(starting: visibleDate, dayCount: dayCount, calendar: calendar)
    return VStack(spacing: 0) {
      MobileCalendarHeaderRow(
        title: months.title, compactTitle: months.compact,
        selectedDay: visibleDate, today: today, choose: jump,
        paging: MobilePeriodPager(
          today: today, step: .day, identifier: "mobileCalendar", canGoBack: dayOffset > pageRange.lowerBound,
          canGoForward: dayOffset < pageRange.upperBound, isOnToday: dayOffset == 0,
          previous: { jump(to: date(forOffset: dayOffset - 1)) }, goToToday: { jump(to: today) },
          next: { jump(to: date(forOffset: dayOffset + 1)) }),
        modePicker: horizontalSizeClass == .regular ? modePicker : nil
      ) { EmptyView() }
      if showsWeekStrip {
        MobileCalendarWeekStripPager(
          visibleDate: visibleDate, today: today, calendar: calendar,
          weekRange: span.weekOffsets,
          selectDay: { jump(to: $0) }
        ) { day in
          MobileCalendarWeekStrip(visibleDate: day, today: today, calendar: calendar) {
            jump(to: $0)
          }
        }
        Divider()
      }
      pager(dayCount: dayCount)
    }
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
  }

  /// A page advances by one day, even when two or three dates are visible.
  /// Include the last column's month in both widths of the date button.
  static func visibleMonths(
    starting first: Date, dayCount: Int, calendar: Calendar, locale: Locale = LorvexClockFormat.displayLocale
  ) -> (title: String, compact: String) {
    let last = calendar.date(byAdding: .day, value: dayCount - 1, to: first) ?? first
    func heading(_ template: String) -> String {
      if calendar.isDate(first, equalTo: last, toGranularity: .month) {
        return LorvexDateFormatters.string(
          first, template: template, timeZone: calendar.timeZone, locale: locale, position: .leading)
      }
      return LorvexDateFormatters.range(
        from: first, to: last, template: template, timeZone: calendar.timeZone, locale: locale, position: .leading)
    }
    return (heading("yMMMM"), heading("yMMM"))
  }

  /// Regular-width iPad can mean anything from a narrow Stage Manager tile to a
  /// full landscape canvas. Use the actual width so columns stay legible.
  func dayCount(for width: CGFloat) -> Int {
    Self.adaptiveDayCount(
      for: width, isRegularWidth: horizontalSizeClass == .regular,
      isCompactHeight: verticalSizeClass == .compact)
  }

  func usesAgendaPanel(for width: CGFloat) -> Bool {
    Self.usesAgendaPanel(
      for: width, isRegularWidth: horizontalSizeClass == .regular,
      isCompactHeight: verticalSizeClass == .compact)
  }

  /// The days Day mode shows: one in a compact width, two or three by the
  /// actual width in a regular one, and three on a phone on its side (a
  /// compact height), whose landscape width holds three readable columns on
  /// every iPhone.
  nonisolated static func adaptiveDayCount(
    for width: CGFloat, isRegularWidth: Bool, isCompactHeight: Bool = false
  ) -> Int {
    if isCompactHeight { return 3 }
    guard isRegularWidth else { return 1 }
    if width < 760 { return 1 }
    if width < 1_020 { return 2 }
    return 3
  }

  /// Whether the agenda stands beside the grid: in a regular width of at
  /// least 860 points, and never in a compact height, where a list beside
  /// the grid would show only a few rows.
  nonisolated static func usesAgendaPanel(
    for width: CGFloat, isRegularWidth: Bool, isCompactHeight: Bool = false
  ) -> Bool {
    isRegularWidth && !isCompactHeight && width >= 860
  }

  // MARK: Pager

  private func openSelection() {
    guard let pendingSelection else { return }
    self.pendingSelection = nil
    switch pendingSelection {
    case .event(let event): openEvent(event)
    case .task(let task): openTask(task)
    }
  }

  private func openEvent(_ event: CalendarTimelineEvent) {
    store.prepareCalendarDraft(for: event)
    editingEvent = event
  }

  private func openTask(_ task: LorvexTask) {
    store.cacheTasks([task])
    store.openTaskRouteOnCurrentStack(task.id)
  }

  /// One full-width calendar column (1, 2, 3, or 7 days) starting on
  /// `startDate`, wired to the store's mutation callbacks.
  private func column(
    startDate: Date, dayCount: Int, showsHeaders: Bool, events: [CalendarTimelineEvent],
    tasks: [LorvexTask], pageWidth: CGFloat
  ) -> MobileCalendarDayColumn {
    MobileCalendarDayColumn(
      startDate: startDate,
      dayCount: dayCount,
      showsHeaders: showsHeaders,
      circlesTodayInHeaders: !showsWeekStrip,
      chosenDay: selectedWeekDay,
      events: events,
      tasks: tasks,
      calendar: calendar,
      productClock: productClock,
      onOpenDay: weekMode ? { day in openInDayMode(day) } : nil,
      onTapEvent: openEvent,
      deletion: MobileCalendarEventDeletion(
        pending: $eventPendingDeletion,
        deleteEvent: { await store.deleteCalendarEvent($0) },
        deleteScoped: { await store.deleteScopedCalendarEvent($0, scope: $1) },
        scope: pageScope(startingOn: startDate)),
      onOpenWeekItems: { weekItems = $0 },
      onOpenOverlap: { overlap = $0 },
      onTapTask: openTask,
      onDropTask: { ref, day in
        Task { @MainActor in
          await store.planTask(ref.id, on: day)
        }
      },
      onTapEmpty: { day, window in
        prepareCreate(at: day, window: window)
      },
      onReschedule: { event, targetDay, newStartMinute in
        Task { @MainActor in
          await reschedule(event, toDay: targetDay, minute: newStartMinute)
        }
      },
      onToggleTask: { task in
        Task { @MainActor in await store.toggleTaskCompletion(task) }
      },
      isRunningNow: { block, day in
        guard day.dayKey == store.logicalTodayString, let now = store.nowMinutesInProductDay
        else { return false }
        return block.startMin <= now && now < block.endMin
      },
      pageWidth: pageWidth
    )
  }

  /// Names the pager page whose first day is `startDate`. The pages of a
  /// multi-day grid overlap by whole days, so a deletion question carries the
  /// page that raised it and only that page's drawing of the event shows it.
  private func pageScope(startingOn startDate: Date) -> String {
    Self.keyFormatter.string(from: startDate)
  }

  /// The page at `offset` of the grid's pager: a column while the page is
  /// near the visible one, an empty placeholder otherwise (``MobileLivePages``).
  private func page(
    forOffset offset: Int, dayCount: Int, events: [CalendarTimelineEvent], tasks: [LorvexTask]
  ) -> MobileCalendarDayPage {
    guard MobileLivePages.holdsContent(offset: offset, visibleOffset: dayOffset) else {
      return MobileCalendarDayPage()
    }
    let startDate = date(forOffset: offset)
    let scope = pageScope(startingOn: startDate)
    let inputs = MobileCalendarDayPage.Inputs(
      startDate: startDate, dayCount: dayCount, showsHeaders: true,
      circlesTodayInHeaders: !showsWeekStrip, opensDays: weekMode, events: events, tasks: tasks,
      pageWidth: pagerWidth, chosenDay: selectedWeekDay,
      openDeletion: eventPendingDeletion.flatMap { $0.scope == scope ? $0.id : nil },
      calendar: calendar, productClock: productClock)
    return MobileCalendarDayPage(inputs: inputs) {
      column(
        startDate: startDate, dayCount: dayCount, showsHeaders: true, events: events, tasks: tasks,
        pageWidth: pagerWidth)
    }
  }

  /// The grid's pager, one page per day (or per week in week mode). Every
  /// page of the range stays in the pager's list so a page keeps its
  /// identity; only the pages near the visible one hold a column
  /// (``MobileLivePages``), and a page whose inputs did not change is skipped
  /// when the pager is evaluated again. The now-line ticks inside each
  /// column's own scoped `TimelineView`, so the per-minute refresh never
  /// re-instantiates the pages or re-runs the lane-packer
  /// (`CalendarGridModel.buildDays`) — only the thin now-line overlay
  /// rebuilds.
  private func pager(dayCount: Int) -> some View {
    let events = loadedEvents
    let tasks = store.calendarScheduledTasks
    return TabView(selection: $pages.selection) {
      ForEach(pageRange, id: \.self) { offset in
        page(forOffset: offset, dayCount: dayCount, events: events, tasks: tasks)
          .equatable()
          .environment(\.mobileCalendarPageIsReachable, offset == dayOffset)
          .tag(offset)
      }
    }
    .id(pages.center)
    #if os(iOS)
      .tabViewStyle(.page(indexDisplayMode: .never))
    #endif
    // The week pager sits below its separate navigation header. Letting the
    // pager expand into the bottom safe area can pull its weekday labels
    // behind that header when the current page is laid out.
    .ignoresSafeArea(.container, edges: weekMode ? [] : .bottom)
    .onGeometryChange(for: CGFloat.self) {
      $0.size.width
    } action: {
      pagerWidth = $0
    }
  }

  // MARK: Actions

  static var keyFormatter: DateFormatter { LorvexDateFormatters.ymd }

  /// Switches to Day mode on `day`.
  private func openInDayMode(_ day: Date) {
    switchMode(to: .grid, on: day)
  }

  /// Switches the calendar to `mode` on the day this view is showing, so the
  /// other mode opens where the person was: Day mode hands over its first
  /// visible day, Week mode the focused day of its visible week, and Month
  /// mode opens on that day's month with the day chosen.
  private func switchMode(to mode: MobileCalendarPresentationMode) {
    switchMode(to: mode, on: modeSwitchDay)
  }

  /// Switches the calendar to `mode` on `day`, which the view that replaces
  /// this one opens on.
  private func switchMode(to mode: MobileCalendarPresentationMode, on day: Date) {
    store.switchCalendarPresentationMode(to: mode, onDayKey: Self.keyFormatter.string(from: day))
  }

}
