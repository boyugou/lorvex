import SwiftUI

/// A day review's look at the next day, shown while the review is of today:
/// tomorrow's events and tasks in time order, or a short line for an empty day.
///
/// Interactive rows identify the event or task they open.
public struct LorvexReviewTomorrow: View {
  private let label: String
  private let day: LorvexAgendaDay?
  private let emptyLine: String
  private let allDay: String
  private let timeRange: (Int, Int?) -> String
  private let identifier: String
  private let openEvent: ((CalendarTimelineEvent) -> Void)?
  private let openTask: (String) -> Void

  /// `timeRange` words a start and optional end in minutes after midnight
  /// ("9:00 – 9:30") the way the platform's Today does.
  public init(
    label: String, day: LorvexAgendaDay?, emptyLine: String, allDay: String,
    timeRange: @escaping (Int, Int?) -> String, identifier: String,
    openEvent: ((CalendarTimelineEvent) -> Void)? = nil, openTask: @escaping (String) -> Void
  ) {
    self.label = label
    self.day = day
    self.emptyLine = emptyLine
    self.allDay = allDay
    self.timeRange = timeRange
    self.identifier = identifier
    self.openEvent = openEvent
    self.openTask = openTask
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      LorvexPageLabel(label)
      if let day, !day.events.isEmpty || !day.tasks.isEmpty {
        ForEach(day.reviewItems) { item in
          switch item.kind {
          case .event(let event): eventRow(event, dayKey: day.key)
          case .task(let task): taskRow(task, dayKey: day.key)
          case .now: EmptyView()
          }
        }
      } else {
        Text(emptyLine)
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
          .accessibilityIdentifier("\(identifier).empty")
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(identifier)
  }

  @ViewBuilder private func eventRow(_ event: CalendarTimelineEvent, dayKey: String) -> some View {
    let row = LorvexReviewAheadRow(
      mark: .event(LorvexDesign.Palette.eventTint(event.color)),
      title: event.title, time: eventTime(event, dayKey: dayKey)
    )
    if let openEvent {
      ReviewAheadButton(id: "\(identifier).event.\(event.id)", action: { openEvent(event) }) { row }
    } else {
      row.accessibilityElement(children: .combine).accessibilityIdentifier("\(identifier).event")
    }
  }

  private func taskRow(_ task: LorvexTask, dayKey: String) -> some View {
    ReviewAheadButton(id: "\(identifier).\(task.id)", action: { openTask(task.id) }) {
      LorvexReviewAheadRow(
        mark: .task, title: task.title,
        time: task.time(on: dayKey).map { timeRange($0.lowerBound, $0.upperBound) }
      )
    }
  }

  /// An event's time on the day: its range, the all-day word, or for one day
  /// of an event that runs past midnight its start on the first day and
  /// "Until 1:30 AM" on the last.
  private func eventTime(_ event: CalendarTimelineEvent, dayKey: String) -> String {
    event.listTimeLabel(on: dayKey, range: timeRange) ?? allDay
  }
}
