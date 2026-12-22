import LorvexCore
import SwiftUI

/// The week's load behind the grid header: under each day number, how much of
/// the working window that day's meetings and tasks already take (a timed
/// task counts its time, any other task its estimate), or the overrun in the
/// overdue tint when the day holds more than the window; and in the week that
/// holds today, which days are already past. Today's column counts the same
/// tasks as Today's page (see ``loadTasks(scheduled:todaysList:)``), so the
/// two state one overrun for one day.
extension CalendarWeekGridView {
  /// The load of the visible columns, one day per column in column order,
  /// measured against the stored working hours.
  func weekLoad(_ columns: [CalendarGridDay]) -> LorvexWeekLoad {
    let workStart =
      store.workdayStartMinutes
      ?? WorkingHoursPreference.minutesOfDay(WorkingHoursPreference.defaultWindow.start) ?? 8 * 60
    let workEnd =
      store.workdayEndMinutes
      ?? WorkingHoursPreference.minutesOfDay(WorkingHoursPreference.defaultWindow.end) ?? 18 * 60
    let todayKey = store.logicalTodayDateString
    return LorvexWeekLoad.build(
      days: columns.map { day in
        LorvexWeekLoad.DayInput(
          key: day.dayKey,
          // A timed event of a day or more sits in the all-day strip but still
          // takes the day's hours, as Today counts it.
          events: day.timedBlocks.map(\.event) + day.allDayEvents.filter { !$0.allDay },
          tasks: Self.loadTasks(
            scheduled: day.scheduledTasks + day.taskBlocks.map(\.task),
            todaysList: day.dayKey == todayKey ? store.today.tasks : nil))
      },
      todayKey: todayKey,
      workStart: workStart,
      workEnd: max(workEnd, workStart + 60),
      nowMinutes: store.nowMinutesInProductDay)
  }

  /// The tasks one column's load counts: those scheduled on its day or
  /// time-blocked in it, and, on today, Today's whole list as well (`todaysList`
  /// is nil for any other day). Today's list also holds the tasks due today and
  /// the ones carried over from earlier days, which Today's overbooked decision
  /// measures, so counting them keeps today's column and Today's page from
  /// stating different overruns. A scheduled task the list lacks still counts,
  /// and no task counts twice.
  nonisolated static func loadTasks(scheduled: [LorvexTask], todaysList: [LorvexTask]?) -> [LorvexTask] {
    guard let todaysList else { return scheduled }
    let listed = Set(todaysList.map(\.id))
    return todaysList + scheduled.filter { !listed.contains($0.id) }
  }
}

/// A day's load under its number in the week header. A day that fits its day
/// hours shows a short bar filled by the share of them its meetings and tasks
/// take (for today, the share of the hours still ahead); a day that runs past
/// them says by how much, in the overdue tint. Either way the full sentence
/// ("4 hr 35 min planned, 10 hr 25 min free") is the column's tooltip and
/// what VoiceOver reads. No caption means the load metric has nothing to
/// report within its window; the day can still have events outside it.
enum CalendarWeekDayLoadCaption: Equatable {
  case busy(minutes: Int, freeMinutes: Int)
  case over(minutes: Int)

  /// The caption for one day of the week's load, or nil when nothing takes
  /// time in the measured window.
  init?(_ day: LorvexWeekLoad.Day) {
    if day.overMinutes > 0 {
      self = .over(minutes: day.overMinutes)
    } else {
      let total = day.meetingMinutes + day.taskMinutes
      guard total > 0 else { return nil }
      self = .busy(minutes: total, freeMinutes: day.freeMinutes)
    }
  }

  /// How much of the bar fills, 0...1: the planned share of planned plus free
  /// time, and all of it for a day that runs over.
  var fill: Double {
    switch self {
    case .busy(let minutes, let free):
      return minutes + free > 0 ? Double(minutes) / Double(minutes + free) : 1
    case .over:
      return 1
    }
  }

  /// The words shown under the day number: only the overrun, which the bar
  /// alone could not size.
  var visibleText: String? {
    guard case .over(let minutes) = self else { return nil }
    return Self.overrun(minutes)
  }

  /// The overrun to the nearest hour, for a column too narrow for
  /// ``visibleText``; the same words where it is under an hour.
  var shortText: String? {
    guard case .over(let minutes) = self else { return nil }
    return Self.overrun(minutes < 60 ? minutes : (minutes + 30) / 60 * 60)
  }

  private static func overrun(_ minutes: Int) -> String {
    String(
      localized: "calendar.week.load.over",
      defaultValue: "\(LorvexDurationFormat.hoursAndMinutes(minutes)) over",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }

  /// The full sentence for the tooltip and VoiceOver.
  var sentence: String {
    switch self {
    case .busy(let minutes, let free):
      return String(
        localized: "calendar.week.load.sentence",
        defaultValue:
          "\(LorvexDurationFormat.hoursAndMinutes(minutes)) planned, \(LorvexDurationFormat.hoursAndMinutes(free)) free",
        table: "Localizable", bundle: LorvexL10n.bundle)
    case .over(let minutes):
      return String(
        localized: "calendar.week.load.over_sentence",
        defaultValue: "\(LorvexDurationFormat.hoursAndMinutes(minutes)) more than your day hours hold",
        table: "Localizable", bundle: LorvexL10n.bundle)
    }
  }

  func scopedSentence(isToday: Bool) -> String {
    let scope =
      isToday
      ? String(
        localized: "calendar.week.load.remaining_hours", defaultValue: "Remaining day hours",
        table: "Localizable", bundle: LorvexL10n.bundle)
      : String(
        localized: "settings.working_hours.title", defaultValue: "Day Hours",
        table: "Localizable", bundle: LorvexL10n.bundle)
    return "\(scope), \(sentence)"
  }
}

/// The line under a day number in the week header: the overrun in words, or
/// the load bar, on a line as tall as a caption so every column's number
/// stays level whether or not its day has anything planned. A past day's bar
/// takes the secondary style, as its number does.
struct CalendarWeekDayLoadLine: View {
  let caption: CalendarWeekDayLoadCaption?
  let description: String?
  let isPast: Bool

  @ScaledMetric(relativeTo: .caption) private var barWidth: CGFloat = 36
  @ScaledMetric(relativeTo: .caption) private var barHeight: CGFloat = 4

  var body: some View {
    // A blank caption holds the line's height for every column. An overrun cut
    // short would lose the word that says it is one.
    ViewThatFits(in: .horizontal) {
      Text(caption?.visibleText ?? " ")
      Text(caption?.shortText ?? " ")
    }
    .font(LorvexDesign.Typography.tertiaryText)
    .foregroundStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.overdue))
    .lineLimit(1)
    .overlay {
      if let caption, caption.visibleText == nil {
        Capsule()
          .fill(.quaternary)
          .frame(width: barWidth, height: barHeight)
          .overlay(alignment: .leading) {
            Capsule()
              .fill(isPast ? AnyShapeStyle(.secondary) : AnyShapeStyle(LorvexDesign.Palette.accent))
              .frame(width: max(barHeight, barWidth * caption.fill), height: barHeight)
          }
      }
    }
    .help(description ?? "")
  }
}
