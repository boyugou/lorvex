import Foundation
import LorvexCore
import Observation

/// The form of the Mac event sheet: the event's title, times, place, notes,
/// color, repeat rule and target calendar as they are being edited, with what
/// an edit started from.
///
/// Each sheet owns its own draft, made when the sheet is requested
/// (``AppStore/newCalendarEventDraft()``,
/// ``AppStore/calendarEventDraft(editing:)``) and presented as the sheet's
/// item. The main window and the Calendar window can each show an event
/// sheet, and neither writes into the other's form; a sheet that saved keeps
/// drawing what it saved while it slides away. The store reads a draft only
/// when it saves one, and records in ``saveState`` how that save went; the
/// only other writer is the lookup that fills an edit's calendar picker
/// (``adoptResolvedTargetCalendar(_:)``).
@MainActor
@Observable
final class CalendarEventDraft: Identifiable {
  let id = UUID()
  var title: String
  /// When the event starts and ends, including whether it is all-day. The
  /// form's Start and End rows edit it, so an event can run overnight or
  /// across days.
  var timing: CalendarEventTiming
  var location: String
  var notes: String
  /// `#RRGGBB` hex; nil uses the calendar's color.
  var color: String?
  /// The event being edited, as the sheet opened on it; nil for a new event.
  let editedEvent: CalendarTimelineEvent?
  /// The edited event's fields as the form opened with them, text trimmed;
  /// nil for a new event. Saving an edit writes only the fields that differ
  /// from it, so a field another writer changed while the form was open keeps
  /// that change.
  let editBaseline: EditBaseline?
  /// The repeat rule the form opened with. `.opaque` marks a rule this client
  /// cannot decode, which an unrelated edit must not clear.
  let recurrenceBaseline: RecurrenceBaseline
  /// True once the form changed ``recurrence``. Only an opaque rule needs it:
  /// leaving the Repeat row alone keeps that rule, while choosing None clears
  /// it.
  private(set) var recurrenceWasEdited = false
  private var recurrenceValue: TaskRecurrenceRule?
  /// True once the user picked a calendar in the form. An edit then files the
  /// event's copy in Calendar into the picked calendar; until then it stays
  /// where it is, and the calendar found for it may still fill the picker
  /// (``adoptResolvedTargetCalendar(_:)``).
  private(set) var targetCalendarWasEdited = false
  private var targetCalendarValue: String?
  /// How far the draft's save has come. The store saves a draft only while it
  /// is `.editing`, so a second press during a save, or after it, does
  /// nothing; a failed save returns it to `.editing`.
  var saveState = DraftSaveState.editing

  enum RecurrenceBaseline: Equatable {
    case known(TaskRecurrenceRule?)
    case opaque
  }

  /// An edited event's fields as the edit form opened with them, text
  /// trimmed.
  struct EditBaseline: Equatable {
    var title: String
    var timing: CalendarEventTiming
    /// The repeat rule follows the stored event's zone even when the form
    /// shows its start and end in a different timeline zone.
    var sourceTimeZone: TimeZone?
    var location: String
    var notes: String
    var color: String?
  }

  /// A draft of a new, untitled event at `timing`, filed into the Lorvex
  /// calendar unless the user picks another.
  init(timing: CalendarEventTiming) {
    title = ""
    self.timing = timing
    location = ""
    notes = ""
    color = nil
    editedEvent = nil
    editBaseline = nil
    recurrenceBaseline = .known(nil)
  }

  /// A draft holding `event`, for editing it. `fallbackDay` and
  /// `fallbackTimeZone` stand in for a start date or zone the event does not
  /// carry in a readable form. The picker starts on the Lorvex calendar; the
  /// calendar the event's copy in Calendar lives in is looked up separately
  /// (``AppStore/resolveTargetCalendar(of:into:)``).
  init(editing event: CalendarTimelineEvent, fallbackDay: Date, fallbackTimeZone: TimeZone) {
    let timing = CalendarEventTiming(
      event: event, fallbackDay: fallbackDay, fallbackTimeZone: fallbackTimeZone)
    let location = event.location ?? ""
    let notes = event.notes ?? ""
    self.title = event.title
    self.timing = timing
    self.location = location
    self.notes = notes
    color = event.color
    editedEvent = event
    // The canonical recurrence JSON becomes the typed rule, so the Repeat row
    // opens on the current cadence.
    if let raw = event.recurrenceRule {
      if let rule = TaskRecurrenceRule.bridgeRule(from: raw, requiringKnownFields: true) {
        recurrenceValue = rule
        recurrenceBaseline = .known(rule)
      } else {
        recurrenceBaseline = .opaque
      }
    } else {
      recurrenceBaseline = .known(nil)
    }
    editBaseline = EditBaseline(
      title: event.title.trimmingCharacters(in: .whitespacesAndNewlines),
      timing: timing,
      sourceTimeZone: event.timezone.flatMap(TimeZone.init(identifier:)),
      location: location.trimmingCharacters(in: .whitespacesAndNewlines),
      notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
      color: event.color)
  }

  /// Whether Cancel would lose a changed title, place or note.
  var holdsWriting: Bool {
    func differs(_ text: String, _ opened: String?) -> Bool {
      text.trimmingCharacters(in: .whitespacesAndNewlines) != opened ?? ""
    }
    return differs(title, editBaseline?.title) || differs(location, editBaseline?.location)
      || differs(notes, editBaseline?.notes)
  }

  /// The event's repeat rule, or nil for a one-off event. Edited by the
  /// form's Repeat row; the service serializes it to canonical recurrence
  /// JSON on save.
  var recurrence: TaskRecurrenceRule? {
    get { recurrenceValue }
    set {
      recurrenceValue = newValue
      recurrenceWasEdited = true
    }
  }

  /// The writable EventKit calendar the event's copy in Calendar is filed
  /// into, by `calendarIdentifier`; nil is the dedicated Lorvex calendar.
  /// Bound by the form's calendar picker; setting it counts as the user's
  /// choice.
  var targetCalendarID: String? {
    get { targetCalendarValue }
    set {
      targetCalendarValue = newValue
      targetCalendarWasEdited = true
    }
  }

  /// Fills the calendar picker with the calendar the edited event's copy in
  /// Calendar was found in, unless the user has picked one meanwhile.
  func adoptResolvedTargetCalendar(_ calendarID: String?) {
    guard !targetCalendarWasEdited else { return }
    targetCalendarValue = calendarID
  }

  var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

  /// Whether the Repeat row shows a rule this client cannot decode, untouched.
  var recurrenceIsOpaque: Bool {
    guard !recurrenceWasEdited else { return false }
    if case .opaque = recurrenceBaseline { return true }
    return false
  }

  /// The timing the Repeat row reads weekdays and month days from. They
  /// belong to the event's stored zone: an edited timed event uses that zone,
  /// a new event its pinned zone, and all-day dates and floating clocks stay
  /// civil.
  var recurrenceTiming: CalendarEventTiming {
    guard !timing.allDay, let zone = editBaseline?.sourceTimeZone else { return timing }
    return CalendarEventTiming(
      start: timing.start, end: timing.end, allDay: false,
      calendar: LorvexDateFormatters.gregorianCalendar(timeZone: zone))
  }

  /// The change to the repeat rule a save sends: unset when the rule is as
  /// the form opened with it (an opaque rule left alone included), clear when
  /// the user removed it, set otherwise.
  var recurrencePatch: CalendarEventRecurrencePatch {
    switch recurrenceBaseline {
    case .opaque:
      if let recurrence { return .set(recurrence) }
      return recurrenceWasEdited ? .clear : .unset
    case .known(nil):
      return recurrence.map(CalendarEventRecurrencePatch.set) ?? .unset
    case .known(let original?):
      guard let recurrence else { return .clear }
      return recurrence.isSemanticallyEquivalent(to: original) ? .unset : .set(recurrence)
    }
  }

  /// Whether a save can apply to one occurrence of a repeating event: not
  /// when it changes the repeat rule, which belongs to the series.
  var recurrenceCanApplyToSingleOccurrence: Bool {
    if case .set = recurrencePatch { return false }
    return true
  }

  /// Where a new event's copy in Calendar is filed.
  var eventKitWriteTarget: EventKitWriteTarget {
    targetCalendarID.map(EventKitWriteTarget.calendar(id:)) ?? .lorvexDefault
  }

  /// Where an edited event's copy in Calendar is filed: where it already
  /// lives, unless the user picked a calendar. The picker may still be
  /// waiting for that calendar to be found, or may show a detached
  /// occurrence's calendar while the save edits the whole series.
  var existingEventKitWriteTarget: EventKitWriteTarget {
    targetCalendarWasEdited ? eventKitWriteTarget : .keepExisting
  }
}
