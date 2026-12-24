import LorvexCore
import SwiftUI

enum CalendarMonthGridDayCellMetrics {
  static let cellPadding: CGFloat = 5
  static let dayNumberSize: CGFloat = 20
  /// A chip's height: one line of tertiary text plus its vertical padding.
  static let chipHeight: CGFloat = 16
  static let chipSpacing: CGFloat = LorvexDesign.Spacing.xxs
  static let chipCornerRadius: CGFloat = 4
  static let chipAccentRailWidth: CGFloat = 2
}

/// One month-grid day cell: the day number, a bounded stack of event and task
/// chips, and a "+N" overflow when the day has more items than
/// `maxVisibleChips`, which the grid sizes to the row (``chipsFitting(in:)``).
/// A chip names its title, then its time in the secondary color where the
/// width allows (``LorvexCalendarStripLabel``): an event's start on the day it
/// starts and "Until 6:00 AM" on a later day it ends, a timed task's start. An
/// event fills its line with its color; a task is its circle and its title.
/// The "+N" chip opens a popover listing the whole day under its date.
///
/// Clicking anywhere in the cell background (including the day number) opens
/// that day (`onOpenDay`) — the whole cell is one Tab-focusable, Return/Space-
/// activatable region, matching the codebase's other "big region, not a
/// `Button`" affordances (`CalendarWeekGridEventBlock`). Each chip and the
/// overflow badge are real `Button`s layered on top, exactly the way
/// `LorvexTaskRow`'s completion circle nests inside its row's own tap
/// gesture: SwiftUI resolves a click to whichever region's own recognizer
/// contains the point, innermost first, so the cell-level "open day" gesture
/// and the chips' own taps never fight over the same click. `.contain`
/// grouping (rather than `.combine`) keeps every chip and the overflow badge
/// independently reachable to VoiceOver alongside the cell's own "open day"
/// action.
///
/// A task chip drags by id and the whole cell is a drop target: a task dropped
/// on a day is planned for it (``AppStore/planTasks(ids:on:time:undoManager:)``
/// with ``TaskPlanTime/unchanged``, so a timed task keeps its time), and the
/// cell tints while a task is over it.
struct CalendarMonthGridDayCell: View {
  let store: AppStore
  let day: CalendarMonthGridDay
  let isToday: Bool
  let chips: CalendarMonthWeekPlan.Cell
  let eventColor: (CalendarTimelineEvent) -> Color
  let onSelectEvent: (CalendarTimelineEvent) -> Void
  let onEditEvent: (CalendarTimelineEvent) -> Void
  let onDeleteEvent: (CalendarTimelineEvent) -> Void
  /// Opens the create-event sheet for this day.
  let onCreateEvent: () -> Void
  let onOpenTask: (LorvexTask) -> Void
  /// Called with the ids of the tasks dropped on this day.
  let onDropTasks: ([LorvexTask.ID]) -> Void
  @Environment(\.calendar) private var calendar
  @Environment(\.undoManager) private var undoManager
  @State private var isDropTargeted = false
  let onOpenDay: () -> Void
  @Binding var isOverflowPresented: Bool
  let onShowOverflow: () -> Void

  /// How many chips (the "+N" chip included) a cell `rowHeight` tall can stack
  /// under its day number without running into the row below; at least one.
  static func chipsFitting(in rowHeight: CGFloat) -> Int {
    let metrics = CalendarMonthGridDayCellMetrics.self
    let stack = rowHeight - metrics.cellPadding * 2 - metrics.dayNumberSize - metrics.chipSpacing
    return max(1, Int(stack / (metrics.chipHeight + metrics.chipSpacing)))
  }

  var body: some View {
    let metrics = CalendarMonthGridDayCellMetrics.self
    VStack(alignment: .leading, spacing: CalendarMonthGridDayCellMetrics.chipSpacing) {
      dayNumber
      ForEach(chips.entries.indices, id: \.self) { index in
        Group {
          if let entry = chips.entries[index] {
            chipRow(entry)
          } else {
            Color.clear.accessibilityHidden(true)
          }
        }
        .frame(height: metrics.chipHeight)
      }
      if chips.overflow > 0 {
        overflowChip(count: chips.overflow)
      }
      Spacer(minLength: 0)
    }
    .padding(CalendarMonthGridDayCellMetrics.cellPadding)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    // Kept inside the cell: a background reaches into the safe area by default,
    // and the first column's tint would then show through the sidebar.
    .background(isToday ? Color.accentColor.opacity(0.07) : Color.clear, ignoresSafeAreaEdges: [])
    .contentShape(Rectangle())
    .onTapGesture(perform: onOpenDay)
    .calendarPointingHandCursor()
    .lorvexKeyboardActivation(onOpenDay)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(dayAccessibilityLabel)
    .accessibilityAddTraits(.isButton)
    .accessibilityAction(.default, onOpenDay)
    .accessibilityAction(named: Text(Self.createEventTitle), onCreateEvent)
    .contextMenu {
      Button(Self.createEventTitle, systemImage: "plus", action: onCreateEvent)
    }
    .accessibilityIdentifier("calendar.month.day.\(day.dayKey)")
    .overlay {
      if isDropTargeted {
        Rectangle().fill(.tint.opacity(0.14)).allowsHitTesting(false)
      }
    }
    .dropDestination(for: LorvexTaskRef.self) { refs, _ in
      let ids = refs.droppedTaskIDs
      guard !ids.isEmpty else { return false }
      onDropTasks(ids)
      return true
    } isTargeted: {
      isDropTargeted = $0
    }
    .popover(isPresented: $isOverflowPresented) {
      overflowPopover
    }
  }

  private var dayNumber: some View {
    Text(LorvexDateFormatters.dayNumber(day.date, timeZone: calendar.timeZone))
      .font(isToday ? LorvexDesign.Typography.primaryEmphasis : LorvexDesign.Typography.secondaryText)
      .foregroundStyle(dayNumberStyle)
      .frame(
        width: CalendarMonthGridDayCellMetrics.dayNumberSize,
        height: CalendarMonthGridDayCellMetrics.dayNumberSize
      )
      .background {
        if isToday {
          Circle().fill(.tint.opacity(0.18))
        }
      }
      .accessibilityHidden(true)
  }

  private var dayNumberStyle: AnyShapeStyle {
    if isToday { return AnyShapeStyle(.tint) }
    if !day.isCurrentMonth { return AnyShapeStyle(LorvexDesign.Palette.quietText) }
    return AnyShapeStyle(.primary)
  }

  /// On a day of another month the fills and circles fade, and the words are
  /// only quieter, so they can still be read.
  private var markOpacity: Double { day.isCurrentMonth ? 1 : 0.55 }

  @ViewBuilder
  private func chipRow(_ entry: CalendarMonthGridEntry) -> some View {
    switch entry {
    case .event(let event):
      Button {
        onSelectEvent(event)
      } label: {
        chip(title: event.title, time: event.pillTimeLabel(on: day.dayKey), color: eventColor(event))
      }
      .buttonStyle(.plain)
      .calendarPointingHandCursor()
      .accessibilityLabel(calendarPillAccessibilityLabel(event))
      .lorvexDeleteKey { onDeleteEvent(event) }
      .contextMenu {
        CalendarEventContextMenu(
          event: event, select: onSelectEvent, edit: onEditEvent, requestDelete: onDeleteEvent)
      }
    case .task(let task):
      let isOverdue = store.isOverdue(task)
      taskButton(
        task, label: calendarAllDayTaskAccessibilityLabel(task.title), isOverdue: isOverdue,
        line: taskLine(task, time: nil, isOverdue: isOverdue))
    case .timedTask(let task, let time):
      taskButton(
        task,
        label: calendarTimedTaskAccessibilityLabel(
          title: task.title, startMinutes: time.lowerBound, endMinutes: time.upperBound),
        isOverdue: false,
        line: taskLine(task, time: lorvexClockTimeLabel(minutes: time.lowerBound), isOverdue: false))
    }
  }

  /// A task's `line` as one control: a click opens the task, an open task
  /// drags by id to another day, and completing it is a named VoiceOver
  /// action. A finished or cancelled task opens but does not drag, since a
  /// plan change would not move it.
  @ViewBuilder
  private func taskButton(
    _ task: LorvexTask, label: String, isOverdue: Bool, line: some View
  ) -> some View {
    let base =
      line
      .contentShape(Rectangle())
      .onTapGesture { onOpenTask(task) }
      .calendarPointingHandCursor()
      .contextMenu { WorkspaceTaskContextMenu(store: store, task: task) }
      .accessibilityElement(children: .ignore)
      .accessibilityAddTraits(.isButton)
      .accessibilityLabel(label)
      .accessibilityValue(
        isOverdue
          ? String(
            localized: "task_detail.pill.overdue", defaultValue: "Overdue", table: "Localizable",
            bundle: LorvexL10n.bundle) : ""
      )
      .accessibilityAction(.default) { onOpenTask(task) }
      .accessibilityAction(named: CalendarTaskCompletionCircle.label(isDone: task.status == .completed)) {
        Task { await store.toggleCalendarTaskCompletion(id: task.id, undoManager: undoManager) }
      }
    if task.status.isActionable {
      base.draggable(LorvexTaskRef(id: task.id, title: task.title)) {
        TaskDragPreview(title: task.title, count: 1)
      }
    } else {
      base
    }
  }

  /// A task's line: its circle, which completes it, and its title on the bare
  /// cell, where an event fills its line with its calendar's color. A finished
  /// task is struck through. `time` follows the title where the width allows.
  /// `isOverdue` ends the line with the overdue flag, as the week's all-day
  /// strip does for a task past its due day; a timed task's line, like its
  /// week block, leaves it off.
  private func taskLine(_ task: LorvexTask, time: String?, isOverdue: Bool) -> some View {
    let isDone = task.status == .completed
    return HStack(spacing: LorvexDesign.Spacing.xxs) {
      CalendarTaskCompletionCircle(store: store, task: task)
        .opacity(markOpacity)
      LorvexCalendarStripLabel(title: task.title, time: time, isQuiet: isDone || !day.isCurrentMonth)
        .font(LorvexDesign.Typography.tertiaryText)
        .strikethrough(isDone)
        .frame(maxWidth: .infinity, alignment: .leading)
      if isOverdue {
        Image(systemName: "flag.fill")
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(LorvexDesign.Palette.overdue)
          .opacity(markOpacity)
      }
    }
    .padding(.trailing, LorvexDesign.Spacing.xs)
  }

  /// An event's chip: its title and `time` (``LorvexCalendarStripLabel``) on
  /// the event's color, with a rail at its leading edge.
  private func chip(title: String, time: String?, color: Color) -> some View {
    LorvexCalendarStripLabel(title: title, time: time, isQuiet: !day.isCurrentMonth)
      .font(LorvexDesign.Typography.tertiaryText)
      .padding(.leading, LorvexDesign.Spacing.sm)
      .padding(.trailing, LorvexDesign.Spacing.xs)
      .padding(.vertical, LorvexDesign.Spacing.hairline)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        color.opacity(0.18 * markOpacity),
        in: RoundedRectangle(cornerRadius: CalendarMonthGridDayCellMetrics.chipCornerRadius)
      )
      .overlay(alignment: .leading) {
        Rectangle()
          .fill(color.opacity(markOpacity))
          .frame(width: CalendarMonthGridDayCellMetrics.chipAccentRailWidth)
          .clipShape(RoundedRectangle(cornerRadius: CalendarMonthGridDayCellMetrics.chipAccentRailWidth / 2))
      }
  }

  private func overflowChip(count: Int) -> some View {
    Button(action: onShowOverflow) {
      CalendarOverflowLabel(count: count)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(
      String(
        localized: "calendar.overflow.more_events.a11y",
        defaultValue: "\(count) more events",
        table: "Localizable", bundle: LorvexL10n.bundle)
    )
    .accessibilityIdentifier("calendar.month.day.\(day.dayKey).overflow")
  }

  /// The whole day under its date, each entry with its time on the day's
  /// clock: an event's span ("9:30 – 10:00 AM"), its start or "Until 6:00 AM"
  /// on one day of an event that runs past midnight, or "All day"; a timed
  /// task's span. An untimed task has no time line.
  private var overflowPopover: some View {
    CalendarDayAgenda(
      date: dayAccessibilityLabel,
      rows: day.entries.map { .init($0, day: day.dayKey) },
      selectEvent: { event in
        isOverflowPresented = false
        onSelectEvent(event)
      },
      openTask: { task in
        isOverflowPresented = false
        onOpenTask(task)
      })
  }

  private static var createEventTitle: String {
    String(
      localized: "calendar.create_event", defaultValue: "Create Event", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }

  private var dayAccessibilityLabel: String {
    let base = LorvexDateFormatters.string(day.date, dateStyle: .full, timeZone: calendar.timeZone)
    return isToday
      ? String(
        format: String(
          localized: "calendar.today_date.a11y", defaultValue: "Today, %@",
          table: "Localizable",
          bundle: LorvexL10n.bundle),
        base)
      : base
  }
}
