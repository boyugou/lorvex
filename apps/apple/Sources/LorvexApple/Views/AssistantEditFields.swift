import LorvexCore
import SwiftUI

/// Names the fields of a reviewed edit and writes their values, as the inspector of a task or an
/// event does. A list, a habit and a memory are named by the words of their editors.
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
    case "name":
      String(
        localized: "assistant.edit.field.name", defaultValue: "Name", table: "Localizable", bundle: LorvexL10n.bundle)
    case "key":
      String(
        localized: "memory.field.key", defaultValue: "Title", table: "Localizable", bundle: LorvexL10n.bundle)
    case "content":
      String(
        localized: "memory.composer.content_label", defaultValue: "Content", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case "cue":
      String(
        localized: "assistant.edit.field.cue", defaultValue: "Encouragement", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case "rhythm": HabitDetailFieldCopy.repeatLabel
    case "milestone_target": HabitDetailFieldCopy.goal
    case "icon":
      String(
        localized: "assistant.edit.field.icon", defaultValue: "Icon", table: "Localizable", bundle: LorvexL10n.bundle)
    case "archived": archived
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

  private static var archived: String {
    String(
      localized: "habits.archived.section", defaultValue: "Archived", table: "Localizable", bundle: LorvexL10n.bundle)
  }

  func text(_ field: String, of item: UndoAIChangeResult.Subject) -> String {
    switch item {
    case .task(let task): text(field, of: task)
    case .calendarEvent(let event): text(field, of: event)
    case .list(let list): text(field, of: list)
    case .habit(let habit): text(field, of: habit)
    case .memory(let memory):
      field == "key" ? title(ofMemory: memory.key) : excerpt(memory.content) { $0.memory?.content }
    }
  }

  /// The icon a list or a habit had, for a field that shows one.
  static func icon(_ field: String, of item: UndoAIChangeResult.Subject) -> String? {
    guard field == "icon" else { return nil }
    return LorvexListIconView.symbolName(for: item.list?.icon ?? item.habit?.icon)
  }

  private static func iconName(_ icon: String?) -> String {
    icon.map { LorvexIconCatalog.name(for: $0) ?? $0 }
      ?? String(
        localized: "appearance.icon.default", defaultValue: "Default icon", table: "Localizable",
        bundle: LorvexL10n.bundle)
  }

  private func text(_ field: String, of list: LorvexList) -> String {
    switch field {
    case "name": list.displayName
    case "description": excerpt(list.description ?? "") { $0.list?.description ?? "" }
    case "color": LorvexColorField.swatchName(list.color)
    default: Self.iconName(list.icon)
    }
  }

  private func text(_ field: String, of habit: LorvexHabit) -> String {
    switch field {
    case "name": habit.name
    case "cue": habit.cue ?? ""
    case "rhythm": HabitDisplayText.repeatSummary(habit)
    case "milestone_target": habit.milestoneTarget.map { HabitDetailFieldCopy.goalValue($0, habit: habit) } ?? ""
    case "color": LorvexColorField.swatchName(habit.color)
    case "archived": habit.archived ? Self.archived : ""
    default: Self.iconName(habit.icon)
    }
  }

  /// The title the app shows for a memory, or its key as it is stored where two of them would read alike.
  private func title(ofMemory key: String) -> String {
    let keys = Set([edit.before, edit.after, edit.current].compactMap { $0.memory?.key })
    let titles = Set(keys.map { MemoryEntry.displayTitle(forKey: $0) })
    return titles.count == keys.count ? MemoryEntry.displayTitle(forKey: key) : key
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
