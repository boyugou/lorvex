import LorvexCore
import SwiftUI

/// A readable list without leaving the grid. The week header shows the clock
/// first, so a long all-day strip cannot bury the appointments underneath it.
struct CalendarDayAgenda: View {
  struct Row: Identifiable {
    let id: String
    let entry: CalendarMonthGridEntry
    let time: String?

    init(_ entry: CalendarMonthGridEntry, day: String) {
      self.entry = entry
      id = entry.id
      switch entry {
      case .event(let event):
        time = event.listTimeLabel(on: day, range: TodayCalmCopy.timeRange(start:end:)) ?? TodayCalmCopy.allDay
      case .task:
        time = nil
      case .timedTask(_, let slot):
        time = lorvexClockRangeLabel(startMinutes: slot.lowerBound, endMinutes: slot.upperBound)
      }
    }

    init(_ block: CalendarGridTimedBlock) {
      // A clock change can split one event into two distinct, labelled segments.
      id = "event#" + block.id
      entry = .event(block.event)
      time = block.rangeLabel ?? block.timeLabel
    }
  }

  let date: String
  let rows: [Row]
  let selectEvent: (CalendarTimelineEvent) -> Void
  let openTask: (LorvexTask) -> Void

  static func timedRows(day: String, events: [CalendarGridTimedBlock], tasks: [CalendarGridTaskBlock]) -> [Row] {
    let meetings = events.map { ($0.startMin, $0.lane, Row($0)) }
    let work = tasks.map { block in
      let slot = block.startMin..<block.endMin
      return (block.startMin, block.lane, Row(.timedTask(block.task, time: slot), day: day))
    }
    return (meetings + work).sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
  }

  static func weekRows(_ day: CalendarGridDay) -> [Row] {
    timedRows(day: day.dayKey, events: day.timedBlocks, tasks: day.taskBlocks)
      + day.allDayEvents.map { Row(.event($0), day: day.dayKey) }
      + day.scheduledTasks.map { Row(.task($0), day: day.dayKey) }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.sm) {
      HStack(alignment: .firstTextBaseline) {
        Text(verbatim: date)
          .font(LorvexDesign.Typography.primaryEmphasis)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: LorvexDesign.Spacing.s)
        Text(rows.count.formatted())
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
      }
      .padding(.horizontal, LorvexDesign.Spacing.sm)
      Divider()
      LorvexScrollView {
        LazyVStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          ForEach(rows) { row in
            CalendarAgendaButton(row: row, selectEvent: selectEvent, openTask: openTask)
          }
        }
      }
      .scrollBounceBehavior(.basedOnSize)
      .frame(maxHeight: 360)
      .fixedSize(horizontal: false, vertical: true)
    }
    .padding(LorvexDesign.Spacing.s)
    .padding(.top, LorvexDesign.Spacing.xs)
    .frame(width: 332, alignment: .leading)
  }
}

private struct CalendarAgendaButton: View {
  let row: CalendarDayAgenda.Row
  let selectEvent: (CalendarTimelineEvent) -> Void
  let openTask: (LorvexTask) -> Void
  @State private var hovered = false

  var body: some View {
    switch row.entry {
    case .event(let event):
      button(
        event.title, symbol: "calendar", tint: LorvexDesign.Palette.eventTint(event.color),
        spoken: calendarPillAccessibilityLabel(event)
      ) { selectEvent(event) }
    case .task(let task):
      taskButton(task, spoken: calendarAllDayTaskAccessibilityLabel(task.title))
    case .timedTask(let task, let time):
      taskButton(
        task,
        spoken: calendarTimedTaskAccessibilityLabel(
          title: task.title, startMinutes: time.lowerBound, endMinutes: time.upperBound))
    }
  }

  private func taskButton(_ task: LorvexTask, spoken: String) -> some View {
    let done = task.status == .completed
    let handoff = ScheduleHandoff(task: task, label: TaskDisplayText.delegation)
    let status =
      done
      ? String(localized: "today.list.done", defaultValue: "Done", table: "Localizable", bundle: LorvexL10n.bundle)
      : handoff?.text
    return button(
      task.title, symbol: done ? "checkmark.circle.fill" : "checklist",
      tint: done ? .secondary : LorvexDesign.Palette.accent, spoken: spoken,
      done: done, status: status
    ) { openTask(task) }
  }

  private func button(
    _ title: String, symbol: String, tint: Color, spoken: String,
    done: Bool = false, status: String? = nil, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
        Image(systemName: symbol)
          .foregroundStyle(tint)
          .frame(width: 16)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          Text(userContent: title)
            .font(LorvexDesign.Typography.primaryText)
            .strikethrough(done)
            .foregroundStyle(done ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
          let detail = [row.time, status].compactMap { $0 }.joined(separator: " · ")
          if !detail.isEmpty {
            Text(verbatim: detail)
              .font(LorvexDesign.Typography.secondaryText)
              .monospacedDigit()
              .foregroundStyle(.secondary)
          }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
      }
      .padding(LorvexDesign.Spacing.sm)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        hovered ? Color.secondary.opacity(0.12) : .clear,
        in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .calendarPointingHandCursor()
    .onHover { hovered = $0 }
    .accessibilityLabel(spoken)
    .accessibilityValue(status ?? "")
  }
}
