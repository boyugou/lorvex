import Foundation
import LorvexCore

/// The calendar event forms' working copy of an event: its text fields and its
/// ``CalendarEventTiming``, which holds when the event starts and ends.
public struct MobileCalendarDraft: Equatable, Sendable {
  public var title: String
  public var timing: CalendarEventTiming
  public var location: String
  public var notes: String
  /// The draft as the event initializer filled it; nil for a draft of a
  /// new event. Saving an edit writes only the fields that differ from it, so a
  /// field another writer changed while the sheet was open keeps that change.
  /// With no baseline every field is written.
  private(set) var baseline: Baseline?

  /// The edited event's fields as the editor opened with them, text trimmed.
  struct Baseline: Equatable, Sendable {
    let title: String
    let timing: CalendarEventTiming
    let location: String
    let notes: String
  }

  public init(
    title: String = "",
    timing: CalendarEventTiming = CalendarEventTiming(start: Date(), end: Date(), allDay: true),
    location: String = "",
    notes: String = ""
  ) {
    self.title = title
    self.timing = timing
    self.location = location
    self.notes = notes
  }

  /// An empty all-day draft on the day of `now()`: the state the forms return
  /// to after a save.
  public init(now: @Sendable () -> Date) {
    let date = now()
    self.init(timing: CalendarEventTiming(start: date, end: date, allDay: true))
  }

  /// A timed one-hour draft that starts at `start`. Its end may fall on the
  /// next day, so a late start such as 23:30 runs to 00:30.
  public static func timedDefault(
    start: Date, calendar: Calendar = CalendarEventTiming.deviceCalendar
  ) -> MobileCalendarDraft {
    MobileCalendarDraft(timing: .timed(startingAt: start, calendar: calendar))
  }

  /// A timed one-hour draft on `day` for a New Event that names no time:
  /// from the next full hour when `day` is the day of `now`, as the Mac's
  /// toolbar offers (``CalendarEventTiming/nextHourBlock(after:calendar:)``),
  /// else from 9:00.
  public static func timedDefault(
    on day: Date, now: Date, calendar: Calendar, timeZone: TimeZone? = nil
  ) -> MobileCalendarDraft {
    let morning = CalendarEventTiming.timed(
      on: day, atMinute: 9 * 60, timeZone: timeZone ?? calendar.timeZone, dayCalendar: calendar)
    guard !morning.calendar.isDate(morning.start, inSameDayAs: now) else {
      return MobileCalendarDraft(timing: .nextHourBlock(after: now, calendar: morning.calendar))
    }
    return MobileCalendarDraft(timing: morning)
  }

  public init(event: CalendarTimelineEvent, fallbackDate: Date, timeZone: TimeZone = .current) {
    self.init(
      title: event.title,
      timing: CalendarEventTiming(event: event, fallbackDay: fallbackDate, fallbackTimeZone: timeZone),
      location: event.location ?? "",
      notes: event.notes ?? ""
    )
    baseline = savedFields
  }

  /// The draft's fields as a save reads them, text trimmed.
  private var savedFields: Baseline {
    Baseline(title: trimmedTitle, timing: timing, location: trimmedLocation, notes: trimmedNotes)
  }

  /// Whether the draft holds an edit that dismissing its sheet would lose: a
  /// field that differs from the draft as the sheet opened, text compared
  /// trimmed and the timing by the fields it stores
  /// (``CalendarEventTiming/storesSameFields(as:)``). An edited event's draft
  /// keeps how it opened as its ``baseline``. A new event's draft has none,
  /// because each New Event affordance seeds its own day and time, so its
  /// sheet passes the draft it opened with as `opening`; with neither, any
  /// text is an edit and the timing is not.
  public func hasUnsavedChanges(opening: MobileCalendarDraft? = nil) -> Bool {
    let opened =
      baseline ?? opening?.savedFields
      ?? Baseline(title: "", timing: timing, location: "", notes: "")
    return trimmedTitle != opened.title || trimmedLocation != opened.location
      || trimmedNotes != opened.notes || !timing.storesSameFields(as: opened.timing)
  }

  /// Cancel leaves a changed time in one tap and asks before losing writing: a
  /// title, place or note other than the one the sheet opened with.
  func requiresDiscardConfirmation(opening: MobileCalendarDraft? = nil) -> Bool {
    let opened = baseline ?? opening?.savedFields
    return trimmedTitle != opened?.title ?? "" || trimmedLocation != opened?.location ?? ""
      || trimmedNotes != opened?.notes ?? ""
  }

  public var trimmedTitle: String {
    title.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  public var trimmedLocation: String {
    location.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  public var trimmedNotes: String {
    notes.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// True when the draft can be saved: it has a title and valid timing.
  public var canSubmit: Bool {
    !trimmedTitle.isEmpty && timing.isValid
  }
}
