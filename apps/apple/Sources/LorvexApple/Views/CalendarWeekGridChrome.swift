import LorvexCore
import SwiftUI

extension CalendarWeekGridView {
  // MARK: Header

  func header(_ columns: [CalendarGridDay]) -> some View {
    let load = weekLoad(columns)
    return HStack(spacing: 0) {
      // Fixed-width *and* fixed-height spacer: a bare `Color.clear.frame(width:)`
      // stays vertically greedy, so the header HStack would compete with the
      // scrollable time grid for slack height and balloon into a tall band with
      // the day numbers floating in its centre. Pinning the gutter height (and
      // the whole row via `fixedSize` below) keeps the header content-sized.
      Color.clear.frame(width: gutterWidth, height: CalendarWeekGridMetrics.headerGutterHeight)
      ForEach(Array(columns.enumerated()), id: \.element.id) { index, day in
        let loadDay = load.days.indices.contains(index) ? load.days[index] : nil
        let caption = loadDay.flatMap(CalendarWeekDayLoadCaption.init)
        // A day the week has left behind steps back: its number takes the
        // secondary style its weekday and caption already have. The column
        // never fades as a whole, which would put its words under 2.5:1.
        let isPast = loadDay?.isPast == true
        let today = isToday(day.date)
        let loadDescription = caption?.scopedSentence(isToday: today)
        let label = VStack(spacing: LorvexDesign.Spacing.xxs) {
          Text(LorvexDateFormatters.string(day.date, template: "EEE", timeZone: calendar.timeZone))
            .textCase(.uppercase)
            .font(LorvexDesign.Typography.tertiaryText)
            .foregroundStyle(.secondary)
          Text(LorvexDateFormatters.dayNumber(day.date, timeZone: calendar.timeZone))
            .font(LorvexDesign.Typography.primaryEmphasis)
            .foregroundStyle(
              today ? AnyShapeStyle(.tint) : isPast ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)
            )
            .frame(width: CalendarWeekGridMetrics.dayNumberSize, height: CalendarWeekGridMetrics.dayNumberSize)
            .background {
              if today {
                Circle().fill(.tint.opacity(0.15))
              }
            }
            .overlay(alignment: .trailing) {
              if !day.isEmpty {
                Image(systemName: "chevron.down")
                  .font(LorvexDesign.Typography.tertiaryText.weight(.semibold))
                  .imageScale(.small)
                  .foregroundStyle(.secondary)
                  .offset(x: LorvexDesign.Spacing.m)
                  .accessibilityHidden(true)
              }
            }
          CalendarWeekDayLoadLine(caption: caption, description: loadDescription, isPast: isPast)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
          [headerAccessibilityLabel(day.date), loadDescription].compactMap { $0 }.joined(separator: ", ")
        )
        .accessibilityAddTraits(.isHeader)
        if day.isEmpty {
          label
        } else {
          CalendarAgendaHeader(
            day: day, date: headerAccessibilityLabel(day.date),
            selectEvent: selectEvent, openTask: openTask, label: label)
        }
      }
    }
    .padding(.vertical, CalendarWeekGridMetrics.headerVerticalPadding)
    .fixedSize(horizontal: false, vertical: true)
  }

  // MARK: Day grouping

  /// One day's column of the all-day strip as an accessibility container named
  /// by its day, so VoiceOver reads one day's pills before the next day's and
  /// says which day they belong to. A day with nothing in `column` is hidden,
  /// so it is no stop. A single-day grid needs no grouping: its header already
  /// names the day.
  @ViewBuilder
  func groupedByDay<Column: View>(
    _ column: Column, day: CalendarGridDay, totalDays: Int, isEmpty: Bool
  ) -> some View {
    if totalDays > 1 {
      column
        .accessibilityElement(children: .contain)
        .accessibilityLabel(headerAccessibilityLabel(day.date))
        .accessibilityHidden(isEmpty)
    } else {
      column
    }
  }

  /// The sort priority VoiceOver orders the grid's blocks by, higher first: an
  /// earlier day reads before a later one, and within a day the block that
  /// starts earliest reads first; blocks that start together keep the grid's
  /// own order. Events and task blocks share one scale, so the week reads day
  /// by day in time order whatever each block is. The day columns are not
  /// containers, so the priorities order every block of the grid at once.
  static func accessibilitySortPriority(dayIndex: Int, totalDays: Int, startMinutes: Int) -> Double {
    Double((totalDays - dayIndex) * 2 * 24 * 60 + 24 * 60 - startMinutes)
  }

  /// `label` for a block of the grid, followed by its day when the grid shows
  /// more than one, since its column header is not beside it for VoiceOver.
  func blockAccessibilityLabel(_ label: String, on day: CalendarGridDay, totalDays: Int) -> String {
    totalDays > 1 ? "\(label), \(headerAccessibilityLabel(day.date))" : label
  }

  // MARK: All-day strip

  /// The strip's row label as the display locale words it.
  var allDayLabel: String {
    String(
      localized: "calendar.all_day_strip", defaultValue: "all-day", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }

  /// The all-day strip: each day's pills under `cap`
  /// (``CalendarAllDayRows/shown(events:tasks:cap:)``), as tall as its
  /// busiest day.
  func allDayStrip(_ columns: [CalendarGridDay], cap: Int) -> some View {
    let hasContent = columns.contains {
      !$0.allDayEvents.isEmpty || !$0.scheduledTasks.isEmpty
    }
    let rows = CalendarAllDayRows.rows(itemCounts: columns.map(\.allDayItemCount), cap: cap)
    return HStack(alignment: .top, spacing: 0) {
      Text(allDayLabel)
        .font(LorvexDesign.Typography.tertiaryText)
        .foregroundStyle(.secondary)
        // Framed as the hour labels are, so the label ends where they end and a
        // label that wraps keeps each line against that edge. The strip's width
        // stays the gutter's, so its day columns start where the grid's do.
        .multilineTextAlignment(.trailing)
        .frame(width: gutterWidth - CalendarWeekGridMetrics.gutterLabelInset, alignment: .trailing)
        .frame(width: gutterWidth)
      HStack(alignment: .top, spacing: 0) {
        ForEach(columns) { day in
          groupedByDay(
            allDayColumn(day, cap: cap), day: day, totalDays: columns.count,
            isEmpty: day.allDayEvents.isEmpty && day.scheduledTasks.isEmpty)
        }
      }
      .onGeometryChange(for: CGFloat.self) { proxy in
        CalendarAllDayRows.pitch(columnsHeight: proxy.size.height, rows: rows)
      } action: { pitch in
        allDayMeasured(rowPitch: pitch)
      }
    }
    .padding(
      .vertical,
      hasContent ? CalendarWeekGridMetrics.allDayStripContentPadding : CalendarWeekGridMetrics.allDayStripEmptyPadding
    )
    .frame(minHeight: CalendarWeekGridMetrics.allDayStripMinHeight)
    // Size to content so the strip never competes with the scrollable grid for
    // slack height (see the header note).
    .fixedSize(horizontal: false, vertical: true)
  }

  /// One day's stack in the all-day strip: event pills, then task pills. Task
  /// pills are draggable by id and every column is a drop target, so a task
  /// can be re-planned onto another day without opening it. The stack
  /// holds at most `cap` rows; anything past them collapses into a "+N more"
  /// overflow pill so a busy day can't grow the strip without bound.
  func allDayColumn(_ day: CalendarGridDay, cap: Int) -> some View {
    let layout = allDayLayout(for: day, cap: cap)
    return VStack(spacing: CalendarAllDayRows.spacing) {
      ForEach(layout.events) { event in
        allDayEventPill(event, on: day)
      }
      ForEach(layout.tasks) { task in
        allDayTaskPill(task, on: day)
      }
      if !layout.hiddenEvents.isEmpty || !layout.hiddenTasks.isEmpty {
        allDayOverflowPill(day: day, hidden: layout.hiddenEvents, hiddenTasks: layout.hiddenTasks)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, LorvexDesign.Spacing.xxs)
    .frame(minHeight: CalendarWeekGridMetrics.allDayStripMinHeight, alignment: .top)
    .contentShape(Rectangle())
    .background {
      if dropTargetedDay == day.date {
        RoundedRectangle(cornerRadius: LorvexDesign.Radius.s).fill(.tint.opacity(0.14))
      }
    }
    // Typed `LorvexTaskRef` (not a raw `String`) so the all-day strip accepts
    // task drags from every other surface and arbitrary dropped text can't plan
    // a task. A task dropped here takes the day and no time; one that had a time
    // gives it up.
    .dropDestination(for: LorvexTaskRef.self) { refs, _ in
      let ids = refs.droppedTaskIDs
      guard !ids.isEmpty else { return false }
      Task {
        await store.planTasks(ids: ids, on: day.date, time: .dayOnly, undoManager: undoManager)
      }
      return true
    } isTargeted: { targeted in
      dropTargetedDay = targeted ? day.date : (dropTargetedDay == day.date ? nil : dropTargetedDay)
    }
  }

  /// The bounded slices for one column: the events and tasks it shows under
  /// `cap`, and the ones that spill into the overflow pill.
  private func allDayLayout(for day: CalendarGridDay, cap: Int) -> (
    events: [CalendarTimelineEvent], tasks: [LorvexTask],
    hiddenEvents: [CalendarTimelineEvent], hiddenTasks: [LorvexTask]
  ) {
    let shown = CalendarAllDayRows.shown(
      events: day.allDayEvents.count, tasks: day.scheduledTasks.count, cap: cap)
    return (
      Array(day.allDayEvents.prefix(shown.events)), Array(day.scheduledTasks.prefix(shown.tasks)),
      Array(day.allDayEvents.dropFirst(shown.events)), Array(day.scheduledTasks.dropFirst(shown.tasks))
    )
  }

  /// An event's pill: its title, followed by its start on the day a timed
  /// event of a day or more starts and by its end on the day it ends. Its
  /// right-click menu is the one the timed blocks carry.
  private func allDayEventPill(_ event: CalendarTimelineEvent, on day: CalendarGridDay) -> some View {
    allDayPill(title: event.title, time: event.pillTimeLabel(on: day.dayKey), color: eventColor(event))
      .onTapGesture { selectEvent(event) }
      .lorvexKeyboardActivation { selectEvent(event) }
      .lorvexDeleteKey { requestDeleteEvent(event) }
      .calendarPointingHandCursor()
      .accessibilityElement(children: .ignore)
      .accessibilityAddTraits(.isButton)
      .accessibilityLabel(calendarPillAccessibilityLabel(event))
      .accessibilityAction { selectEvent(event) }
      .contextMenu {
        CalendarEventContextMenu(
          event: event, select: selectEvent, edit: editEvent, requestDelete: requestDeleteEvent)
      }
  }

  /// A task in the all-day strip speaks the timed blocks' task vocabulary,
  /// never an event pill's fill and rail: a leading circle that completes it,
  /// on the calendar task surface. A finished task stays, struck through and
  /// faded, as the day's record. A task past its due day ends with the
  /// overdue clock Today's rows use, since the circle's tint already speaks
  /// for priority. The pill opens the task on a click, Return, or Space.
  private func allDayTaskPill(_ task: LorvexTask, on day: CalendarGridDay) -> some View {
    let isDone = task.status == .completed
    let isOverdue = store.isOverdue(task)
    return HStack(spacing: LorvexDesign.Spacing.xxs) {
      taskCompletionCircle(for: task)
        .accessibilityIdentifier("calendar.allDay.task.complete")
      Text(task.title)
        .font(LorvexDesign.Typography.tertiaryText)
        .strikethrough(isDone)
        .foregroundStyle(isDone ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
      if isOverdue {
        Image(systemName: "clock.badge.exclamationmark")
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(LorvexDesign.Palette.overdue)
          .accessibilityHidden(true)
      }
    }
    .padding(.leading, LorvexDesign.Spacing.xs)
    .padding(.trailing, LorvexDesign.Spacing.sm)
    .padding(.vertical, LorvexDesign.Spacing.xxs)
    .frame(maxWidth: .infinity, alignment: .leading)
    .lorvexCalendarTaskSurface(isDone: isDone, cornerRadius: LorvexDesign.Radius.s)
    .contentShape(Rectangle())
    .onTapGesture { openTask(task) }
    .lorvexKeyboardActivation { openTask(task) }
    .calendarPointingHandCursor()
    .draggable(LorvexTaskRef(id: task.id, title: task.title))
    // Pointer-free counterpart to drag-to-reschedule: the same moves,
    // reachable through the context menu / VoiceOver actions rotor.
    .contextMenu { taskContextMenu(for: task, isDone: isDone, from: day.date) }
    // One stop per pill: the circle would otherwise read the pill's label too.
    // Opening the task is the default action and completing it a named one.
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isButton)
    .accessibilityLabel(calendarAllDayTaskAccessibilityLabel(task.title))
    .accessibilityValue(
      isOverdue
        ? String(
          localized: "task_detail.pill.overdue", defaultValue: "Overdue", table: "Localizable",
          bundle: LorvexL10n.bundle)
        : ""
    )
    .accessibilityAction { openTask(task) }
    .accessibilityAction(named: taskCompletionLabel(isDone: isDone)) { toggleCompletion(of: task) }
  }

  /// The "+N more" pill capping a busy all-day column. Opens a popover listing
  /// the hidden events and tasks, each still tappable to open.
  private func allDayOverflowPill(
    day: CalendarGridDay, hidden: [CalendarTimelineEvent], hiddenTasks: [LorvexTask]
  ) -> some View {
    let count = hidden.count + hiddenTasks.count
    return Button {
      allDayOverflowDayID = day.id
    } label: {
      Text("+\(count)")
        .font(LorvexDesign.Typography.tertiaryText.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, LorvexDesign.Spacing.sm)
        .padding(.vertical, LorvexDesign.Spacing.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(
      String(
        localized: "calendar.all_day.more.a11y", defaultValue: "\(count) more all-day items",
        table: "Localizable", bundle: LorvexL10n.bundle)
    )
    .accessibilityIdentifier("calendar.allDay.overflow")
    .popover(
      isPresented: Binding(
        get: { allDayOverflowDayID == day.id },
        set: { if !$0 { allDayOverflowDayID = nil } })
    ) {
      CalendarAllDayOverflow(
        date: headerAccessibilityLabel(day.date), events: hidden, tasks: hiddenTasks,
        selectEvent: { event in
          allDayOverflowDayID = nil
          selectEvent(event)
        },
        openTask: { task in
          allDayOverflowDayID = nil
          openTask(task)
        })
    }
  }

  /// The context menu of a task block or pill on the week grid: Open Task, the
  /// plan-later moves from the block's own day (an unfinished task only), then
  /// the menu every other task surface offers (``WorkspaceTaskContextMenu``:
  /// Start, Defer, Complete, Move to List, Copy as Text, and the rest), so the
  /// block acts like the task's row.
  @ViewBuilder
  func taskContextMenu(for task: LorvexTask, isDone: Bool, from day: Date) -> some View {
    Button(
      String(
        localized: "calendar.task.open", defaultValue: "Open Task", table: "Localizable", bundle: LorvexL10n.bundle),
      systemImage: "arrow.up.forward.square"
    ) { openTask(task) }
    if !isDone {
      planLaterButtons(for: task, from: day)
    }
    Divider()
    WorkspaceTaskContextMenu(store: store, task: task)
  }

  /// The context-menu items that plan `task` a day or a week after `day`, the
  /// pointer-free counterpart of dragging it to another column. The task keeps
  /// its own time, if it has one.
  @ViewBuilder
  func planLaterButtons(for task: LorvexTask, from day: Date) -> some View {
    Button(
      String(
        localized: "calendar.task.plan_day_later", defaultValue: "Plan a Day Later",
        table: "Localizable",
        bundle: LorvexL10n.bundle),
      systemImage: "arrow.forward"
    ) {
      plan(task, byDays: 1, from: day)
    }
    Button(
      String(
        localized: "calendar.task.plan_week_later", defaultValue: "Plan a Week Later",
        table: "Localizable",
        bundle: LorvexL10n.bundle),
      systemImage: "arrow.forward.to.line"
    ) {
      plan(task, byDays: 7, from: day)
    }
  }

  private func plan(_ task: LorvexTask, byDays days: Int, from day: Date) {
    guard let target = calendar.date(byAdding: .day, value: days, to: day) else { return }
    Task {
      await store.planTasks(
        ids: [task.id], on: target, time: .unchanged, undoManager: undoManager)
    }
  }

  /// An event's pill in the all-day strip: the title, followed by `time`
  /// where the width allows (``LorvexCalendarStripLabel``).
  func allDayPill(title: String, time: String?, color: Color) -> some View {
    LorvexCalendarStripLabel(title: title, time: time)
      .font(LorvexDesign.Typography.tertiaryText)
      .padding(.horizontal, LorvexDesign.Spacing.sm)
      .padding(.vertical, LorvexDesign.Spacing.xxs)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(color.opacity(0.18), in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
      .overlay(alignment: .leading) {
        Rectangle().fill(color).frame(width: 2)
          .clipShape(RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
      }
      .contentShape(Rectangle())
  }

  // MARK: Hour gutter

  func hourGutter() -> some View {
    let labels = LorvexDateFormatters.hourLabels(timeZone: calendar.timeZone)
    let gutter = gutterWidth
    return VStack(spacing: 0) {
      ForEach(0..<24, id: \.self) { hour in
        Text(labels[hour])
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(.secondary)
          .frame(
            width: gutter - CalendarWeekGridMetrics.gutterLabelInset, height: hourHeight,
            alignment: .topTrailing)
      }
    }
    .frame(width: gutter)
    // Twenty-four labels would be twenty-four stops, and each block already
    // names its own time.
    .accessibilityHidden(true)
  }

  /// The now line across one day column, centered on the product clock: red
  /// on today, a faint guide on the other days so the time reads across the
  /// week. The grid draws it under the blocks; today's dot is ``nowDot(minutes:)``.
  func nowLine(minutes: Int, isToday: Bool) -> some View {
    let lineColor = isToday ? LorvexDesign.Palette.nowIndicator : Color.secondary.opacity(0.22)
    let thickness: CGFloat = isToday ? 1.5 : 1
    return Rectangle().fill(lineColor).frame(height: thickness)
      .offset(y: nowOffset(minutes) - thickness / 2)
      .accessibilityHidden(true)
  }

  /// Today's now dot, centered on the column's leading edge at the product time of
  /// day. The grid draws it above the blocks, so a block that spans the current
  /// time never covers it while the line itself runs beneath them.
  func nowDot(minutes: Int) -> some View {
    Circle().fill(LorvexDesign.Palette.nowIndicator).frame(width: 7, height: 7)
      .offset(x: -3.5, y: nowOffset(minutes) - 3.5)
      .accessibilityHidden(true)
  }

  /// The distance from the grid's midnight line to the product time of day.
  private func nowOffset(_ minutes: Int) -> CGFloat {
    return CGFloat(minutes) / 60 * hourHeight
  }

  func isToday(_ date: Date) -> Bool {
    AppStore.ymdFormatter.string(from: date) == productClock.logicalDay
  }

  func eventColor(_ event: CalendarTimelineEvent) -> Color {
    LorvexDesign.Palette.eventTint(event.color)
  }

  func headerAccessibilityLabel(_ date: Date) -> String {
    let base = LorvexDateFormatters.string(date, dateStyle: .full, timeZone: calendar.timeZone)
    return isToday(date)
      ? String(
        format: String(
          localized: "calendar.today_date.a11y",
          defaultValue: "Today, %@",
          table: "Localizable",
          bundle: LorvexL10n.bundle),
        base)
      : base
  }
}

/// Keep hover and presentation local to the column. Changing weeks discards
/// this header along with the date it belongs to.
private struct CalendarAgendaHeader<Label: View>: View {
  let day: CalendarGridDay
  let date: String
  let selectEvent: (CalendarTimelineEvent) -> Void
  let openTask: (LorvexTask) -> Void
  let label: Label
  @State private var showsAgenda = false
  @State private var hovered = false

  var body: some View {
    Button {
      showsAgenda.toggle()
    } label: {
      label
        .background(
          hovered || showsAgenda ? Color.secondary.opacity(0.10) : .clear,
          in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s)
        )
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovered = $0 }
    .calendarPointingHandCursor()
    .help(TodayCalmCopy.scheduleTitle)
    .accessibilityHint(TodayCalmCopy.scheduleTitle)
    .accessibilityIdentifier("calendar.schedule." + day.dayKey)
    .popover(isPresented: $showsAgenda) {
      CalendarDayAgenda(
        date: date,
        rows: CalendarDayAgenda.weekRows(day),
        selectEvent: { event in
          showsAgenda = false
          selectEvent(event)
        },
        openTask: { task in
          showsAgenda = false
          openTask(task)
        })
    }
  }
}
