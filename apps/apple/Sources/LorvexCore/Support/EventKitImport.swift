#if canImport(EventKit)
  @preconcurrency import EventKit
  import Foundation
  import LorvexDomain
  import LorvexStore

  /// Convert on the calling store's actor. Only the value snapshot leaves that actor.
  public enum EventKitImport {
    public enum Representation {
      /// The Mac assembles a series even when its rule cannot be encoded.
      case series(rule: String?)
      /// Mobile stores individual occurrences. Attaching a rule would expand them again.
      case occurrence
    }

    public static let markerPrefix = "lorvex-event-id:"

    /// Both pickers omit our dedicated calendar and group the remaining
    /// calendars by account, with stable ordering for equal display names.
    public static func calendars(
      _ calendars: [EKCalendar], excluding lorvexID: String?,
      untitled: @autoclosure () -> String, color: (EKCalendar) -> String? = { _ in nil }
    ) -> [EventKitCalendarDescriptor] {
      calendars.compactMap { calendar -> EventKitCalendarDescriptor? in
        let id = calendar.calendarIdentifier
        guard !id.isEmpty, id != lorvexID else { return nil }
        let sourceTitle = calendar.source?.title
        return EventKitCalendarDescriptor(
          id: id, title: calendar.title.isEmpty ? untitled() : calendar.title,
          sourceTitle: sourceTitle?.isEmpty == false ? sourceTitle : nil,
          colorHex: color(calendar))
      }.sorted {
        ($0.sourceTitle ?? "", $0.title, $0.id) < ($1.sourceTitle ?? "", $1.title, $1.id)
      }
    }

    /// Stable provider event key: the cross-store external identifier when
    /// present (survives calendar moves), else the event identifier.
    public static func stableKey(for event: EKEvent) -> String {
      if let external = event.calendarItemExternalIdentifier, !external.isEmpty {
        return external
      }
      return event.eventIdentifier ?? event.calendarItemIdentifier
    }

    /// The Lorvex form of `event`, or nil when EventKit reports it without a
    /// start date: `EKEvent.startDate` is an implicitly unwrapped optional, and
    /// reading it as a plain `Date` traps when it is nil.
    public static func project(
      _ event: EKEvent, as representation: Representation, color: String?,
      untitledCalendar: @autoclosure () -> String
    ) -> EventKitFetchedEvent? {
      guard let start = event.startDate else { return nil }
      let eventTimeZone = event.timeZone ?? .current
      let startDay = AllDayEventSpan.dayKey(for: start, timeZone: eventTimeZone)
      let startTime = event.isAllDay ? nil : clockTimeKey(for: start, timeZone: eventTimeZone)
      var key = importedKey(for: event)
      let recurrence: String?
      switch representation {
      case .series(let rule):
        recurrence = rule
      case .occurrence:
        recurrence = nil
        if event.hasRecurrenceRules {
          key += ":" + startDay
          if let startTime { key += "T" + startTime }
        }
      }
      return EventKitFetchedEvent(
        key: key,
        title: event.title?.isEmpty == false ? event.title : nil,
        notes: event.notes,
        startDate: startDay,
        startTime: startTime,
        endDate: lorvexEndDate(from: event, timeZone: eventTimeZone),
        endTime: event.isAllDay
          ? nil : event.endDate.map { clockTimeKey(for: $0, timeZone: eventTimeZone) },
        allDay: event.isAllDay,
        location: event.location?.isEmpty == false ? event.location : nil,
        timezone: event.timeZone?.identifier,
        recurrence: recurrence,
        color: color,
        organizerEmail: participantEmail(event.organizer),
        url: event.url?.absoluteString,
        attendees: fetchedAttendees(from: event.attendees),
        occurrenceInstants: !event.isAllDay && event.timeZone != nil
          ? [
            ProviderOccurrenceInstant(
              date: startDay,
              start: start, end: event.endDate)
          ] : nil,
        origin: event.calendar.flatMap { calendar in
          guard !calendar.calendarIdentifier.isEmpty,
            let signature = EventKitComparison.signature(for: event)
          else { return nil }
          return ProviderCalendarOrigin(
            calendarID: calendar.calendarIdentifier,
            calendarTitle: calendar.title.isEmpty ? untitledCalendar() : calendar.title,
            accountTitle: calendar.source?.title, contentSignature: signature)
        },
        leavesTimeFree: leavesTimeFree(
          availability: event.availability, status: event.status,
          ownReply: event.attendees?.first(where: \.isCurrentUser)?.participantStatus))
    }

    /// Whether an event leaves its time open. `ownReply` is the person's answer
    /// to the invitation, or nil when they are not on its guest list.
    static func leavesTimeFree(
      availability: EKEventAvailability, status: EKEventStatus, ownReply: EKParticipantStatus?
    ) -> Bool {
      availability == .free || status == .canceled || ownReply == .declined
    }

    private static func importedKey(for event: EKEvent) -> String {
      let base = stableKey(for: event)
      guard let id = event.calendar?.calendarIdentifier, !id.isEmpty else { return base }
      return EventKitProviderIdentity.key(base: base, calendarID: id)
    }

    /// EventKit reports an all-day end as the last occupied day at 23:59:59,
    /// and Lorvex stores that day itself (``AllDayEventSpan``). Timed events
    /// already share instant semantics and pass through unchanged.
    private static func lorvexEndDate(from event: EKEvent, timeZone: TimeZone) -> String? {
      guard let endDate = event.endDate else { return nil }
      guard event.isAllDay else {
        return AllDayEventSpan.dayKey(for: endDate, timeZone: timeZone)
      }
      let inclusiveEnd = AllDayEventSpan.inclusiveEnd(
        start: event.startDate ?? endDate,
        eventKitEnd: endDate,
        calendar: AllDayEventSpan.gregorianCalendar(timeZone: timeZone))
      return AllDayEventSpan.dayKey(for: inclusiveEnd, timeZone: timeZone)
    }

    /// Render an instant as the event's own 24-hour wall-clock time. The date
    /// and time fields must use the same timezone later stored in `source_tzid`;
    /// formatting them in the device timezone and merely labelling them with the
    /// event timezone changes the represented instant during timeline projection.
    private static func clockTimeKey(for date: Date, timeZone: TimeZone) -> String {
      let components = AllDayEventSpan.gregorianCalendar(timeZone: timeZone)
        .dateComponents([.hour, .minute], from: date)
      return String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
    }

    /// Map `EKEvent.attendees` into the platform-neutral projection, dropping
    /// participants with no addressable email (the read path keys attendees by
    /// email, so a name-only participant renders nothing) and normalizing each
    /// `EKParticipantStatus` to the canonical RFC 5545 PARTSTAT subset.
    private static func fetchedAttendees(from participants: [EKParticipant]?) -> [EventKitFetchedAttendee] {
      guard let participants else { return [] }
      return participants.compactMap { participant in
        guard let email = participantEmail(participant) else { return nil }
        return EventKitFetchedAttendee(
          email: email,
          name: participant.name?.isEmpty == false ? participant.name : nil,
          status: attendeeStatus(from: participant.participantStatus))
      }
    }

    /// A participant's email, stripped of the `mailto:` scheme EventKit wraps it
    /// in. `nil` when the participant carries no non-empty address.
    private static func participantEmail(_ participant: EKParticipant?) -> String? {
      guard let participant else { return nil }
      let raw = participant.url.absoluteString
      let email =
        raw.lowercased().hasPrefix("mailto:")
        ? String(raw.dropFirst("mailto:".count)) : raw
      return email.isEmpty ? nil : email
    }

    /// Map `EKParticipantStatus` onto the canonical attendee-status vocabulary.
    /// Undecided (`pending`) and indeterminate (`unknown`, plus delegated /
    /// completed / in-process) states fold to `needs-action`, matching RFC 5545.
    private static func attendeeStatus(from status: EKParticipantStatus) -> AttendeeStatus {
      switch status {
      case .accepted: return .accepted
      case .declined: return .declined
      case .tentative: return .tentative
      default: return .needsAction
      }
    }
  }
#endif
