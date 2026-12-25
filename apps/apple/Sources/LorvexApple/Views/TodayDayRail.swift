import LorvexCore
import SwiftUI

/// Today on a time grid, in the rail beside the column
/// (``TodayPageLayout``): the day's calendar events and its timed tasks drawn
/// to scale, with a line where the clock sits, so free time shows as room
/// between the blocks.
///
/// It is the Calendar workspace's day grid for today
/// (``CalendarWeekGridView``), so everything a block does there it does here:
/// a block moves and resizes by dragging, a task dragged from the column
/// takes the time it is dropped on, and a click or a drag on free time starts
/// a new event. A click on an event or a task opens it in the window's
/// inspector, as its row in the column does. In a window that fits the
/// column, the rail and the inspector side by side, a second click on the
/// block closes it; in a narrower one the inspector stands in the rail's
/// place until it closes (``TodayPageLayout``).
///
/// The column lists every task, so the rail draws only what has a time:
/// all-day events stand in a strip above the grid, and the strip is left out
/// on a day without one.
struct TodayDayRail: View {
  @Bindable var store: AppStore
  @Environment(\.calendar) private var calendar
  @Environment(\.mainCalendarEventActions) private var eventActions

  @State private var showingSuggestion = true

  var body: some View {
    let preview = store.proposedDayTimes?.preview(in: store.today)
    VStack(alignment: .leading, spacing: 0) {
      Group {
        if preview != nil {
          comparison
        } else {
          LorvexPageLabel(TodayCalmCopy.scheduleTitle)
        }
      }
      .padding(.horizontal, LorvexDesign.Spacing.m)
      .frame(minHeight: 36)
      Divider()
      CalendarWeekGridView(
        store: store,
        weekStart: today,
        visibleDayCount: 1,
        selectEvent: { store.toggleEventInspector($0) },
        editEvent: { event in
          guard let eventActions else { return }
          // The inspector shows one subject, so an open task closes first.
          store.selectedTaskID = nil
          eventActions.beginEditing(event, store: store)
        },
        requestDeleteEvent: { eventActions?.requestDelete($0) },
        openTask: { task in
          store.toggleTaskInspector(task.id) { store.selectOnlyTodayTask(task.id) }
        },
        createAt: { date, minutes, duration in
          // The event sheet belongs to the main window, the only place the
          // rail is drawn; without it there is nothing to open.
          guard let eventActions else { return }
          eventActions.activeSheet = store.newCalendarEventDraft(
            date: date, minutes: minutes, durationMinutes: duration, dayCalendar: calendar)
        },
        showsDayHeader: false,
        hidesEmptyAllDayStrip: true,
        tasks: store.todayTimedTasks, suggestion: showingSuggestion ? preview : nil
      )
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("today.rail")
    .onChange(of: store.proposedDayTimes) { showingSuggestion = true }
  }

  private var comparison: some View {
    ViewThatFits(in: .horizontal) {
      WorkspaceModeControl(
        selection: $showingSuggestion, options: [false, true], label: TodayCalmCopy.scheduleTitle,
        title: comparisonTitle)
      Menu {
        Picker(TodayCalmCopy.scheduleTitle, selection: $showingSuggestion) {
          Text(comparisonTitle(false)).tag(false)
          Text(comparisonTitle(true)).tag(true)
        }
      } label: {
        Label(comparisonTitle(showingSuggestion), systemImage: "calendar")
      }
      .menuStyle(.borderlessButton)
    }
    .accessibilityIdentifier("today.rail.compare")
  }

  private func comparisonTitle(_ proposed: Bool) -> String {
    proposed ? TodayCalmCopy.suggestionTitle : TodayCalmCopy.currentScheduleTitle
  }

  /// The product day as a date in the calendar the grid lays its days out in.
  private var today: Date {
    let anchor =
      PlannedDayBridge.displayDate(
        forLogicalDay: store.logicalTodayDateString, timeZone: calendar.timeZone) ?? Date()
    return calendar.startOfDay(for: anchor)
  }
}
