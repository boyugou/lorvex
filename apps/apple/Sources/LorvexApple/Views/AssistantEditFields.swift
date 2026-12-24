import LorvexCore
import SwiftUI

/// Names the fields of a reviewed edit and writes their values, as the inspector of a task or an
/// event does.
struct AssistantEditFields {
  let edit: AssistantEdit
  /// The time zone the calendar shows.
  let timeZone: TimeZone

  static func label(_ field: String) -> String {
    switch field {
    case "title":
      String(
        localized: "tasks.column.title", defaultValue: "Title",
        table: "Localizable", bundle: LorvexL10n.bundle)
    case "notes", "description":
      String(
        localized: "task_detail.notes.title", defaultValue: "Notes",
        table: "Localizable", bundle: LorvexL10n.bundle)
    case "status":
      String(
        localized: "tasks.column.status", defaultValue: "Status",
        table: "Localizable", bundle: LorvexL10n.bundle)
    case "list_id": TaskDetailSentenceCopy.addList
    case "priority": TaskDetailSentenceCopy.addPriority
    case "estimated_minutes": TaskDetailSentenceCopy.addLength
    case "due_date": TaskDetailSentenceCopy.addDue
    case "planned_date": TaskDetailSentenceCopy.addWhen
    case "available_from": TaskDetailSentenceCopy.addHideUntil
    case "tags": TaskDetailSentenceCopy.addTag
    case "depends_on": TaskDetailSentenceCopy.addWaitsOn
    case "schedule":
      String(
        localized: "calendar.event.field.when", defaultValue: "When", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case "location":
      String(
        localized: "calendar.section.location", defaultValue: "Location", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case "url":
      String(
        localized: "calendar.event.field.url", defaultValue: "URL", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case "color":
      String(
        localized: "appearance.field.color", defaultValue: "Color", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case "attendees":
      String(
        localized: "calendar.event.field.attendees", defaultValue: "Attendees", table: "Localizable",
        bundle: LorvexL10n.bundle)
    default: TaskDetailSentenceCopy.addReminder
    }
  }

  func text(_ field: String, of item: UndoAIChangeResult.Subject) -> String {
    switch item {
    case .task(let task): text(field, of: task)
    case .calendarEvent(let event): text(field, of: event)
    }
  }

  /// What the edit changed in `text`, which can be long.
  private func excerpt(_ text: String, _ version: (UndoAIChangeResult.Subject) -> String?) -> String {
    AssistantEditExcerpt.excerpt(text, among: [edit.before, edit.after, edit.current].compactMap(version))
  }

  private func text(_ field: String, of task: LorvexTask) -> String {
    func day(_ value: Date?) -> String {
      value.map { LorvexDateFormatters.string($0, template: "yMMMd", timeZone: .gmt) } ?? ""
    }
    switch field {
    case "title": return task.title
    case "notes": return excerpt(task.notes) { $0.task?.notes }
    case "status": return task.status.localizedName
    case "list_id": return task.listID.flatMap { edit.listNames[$0] } ?? AssistantEditCopy.unavailable
    case "priority": return task.priority.localizedName
    case "estimated_minutes": return task.estimatedMinutes.map { LorvexDurationFormat.minutes($0) } ?? ""
    case "due_date": return day(task.dueDate)
    case "planned_date":
      let date = day(task.plannedDate)
      guard let time = task.plannedTime else { return date }
      return date + " · " + TodayCalmCopy.timeRange(start: time.lowerBound, end: time.upperBound)
    case "available_from": return day(task.availableFrom)
    case "tags": return task.tags.joined(separator: " · ")
    case "depends_on":
      return task.dependsOn.map { edit.dependencyTitles[$0] ?? AssistantEditCopy.unavailable }
        .joined(separator: " · ")
    default:
      guard let reminder = task.reminders.first(where: { "reminders." + $0.id == field }) else { return "" }
      return TaskReminderDateTime.displayString(reminderAt: reminder.reminderAt, timeZone: .autoupdatingCurrent)
    }
  }

  private func text(_ field: String, of event: CalendarTimelineEvent) -> String {
    switch field {
    case "title": return event.title
    case "description": return excerpt(event.notes ?? "") { $0.event?.notes ?? "" }
    case "schedule": return schedule(event)
    case "location": return event.location ?? ""
    case "url": return event.url ?? ""
    case "color": return LorvexColorField.swatchName(event.color)
    default:
      return (event.attendees ?? []).map { attendee in
        attendee.name.flatMap { $0.isEmpty ? nil : $0 } ?? attendee.email
      }.joined(separator: "\n")
    }
  }

  /// The day and the times. An edit that only gave the event another time zone can leave both as
  /// they were on screen, so it names the zones.
  private func schedule(_ event: CalendarTimelineEvent) -> String {
    let sameTimes = edit.before.event.map(when) == edit.after.event.map(when)
    guard sameTimes, let zone = event.timezone.flatMap(TimeZone.init(identifier:)) else { return when(event) }
    let start = CalendarEventTiming(event: event, fallbackDay: .distantPast)
    return when(event) + "\n"
      + (LorvexTimeZoneChoice(identifier: zone.identifier, now: start.start)?.summary ?? zone.identifier)
  }

  private func when(_ event: CalendarTimelineEvent) -> String {
    let lines = event.shown(in: timeZone).whenLines(
      allDay: String(
        localized: "calendar.event.all_day", defaultValue: "All day", table: "Localizable",
        bundle: LorvexL10n.bundle))
    return [lines.first, lines.second].compactMap { $0 }.joined(separator: "\n")
  }
}
