import LorvexDomain
import LorvexStore

/// An event of a backup under a new identity.
///
/// Changing or deleting an event "from this day on" splits its series, and each
/// part is deleted on its own, so each part is copied on its own. A later part
/// stays a later part, of a series whose first part does not exist: only its
/// boundary says from which day on it shows, since its own first day can be
/// earlier. The copy ends where the next part began. The days changed or
/// cancelled within a part are rows named after it, and are named after the copy
/// here.
struct BackupEventCopy {
  let cutovers: [ExportCalendarSeriesCutover]
  let events: [ExportCalendarEvent]

  /// The events a person can delete: whole ones and the parts of a split series.
  static func parts(in payload: LorvexDataExportPayload) -> [ExportCalendarEvent] {
    let active = CalendarSeriesCutoverState.active.rawValue
    let gone = Set((payload.calendarSeriesCutovers ?? []).filter { $0.state != active }.map(\.id))
    return (payload.calendarEvents ?? []).filter { $0.seriesId == nil && !gone.contains($0.id) }
  }

  /// The day each later part of a split series begins, by the part's ID.
  static func boundaryDays(in payload: LorvexDataExportPayload) -> [String: String] {
    Dictionary(
      (payload.calendarSeriesCutovers ?? []).map { ($0.id, $0.cutoverDate) }, uniquingKeysWith: { first, _ in first })
  }

  /// The series an event belongs to, and the day it begins there as a later part.
  static func place(
    of eventID: String, in payload: LorvexDataExportPayload
  ) -> (rootID: String, boundaryDay: String?) {
    let boundary = payload.calendarSeriesCutovers?.first { $0.id == eventID }
    return (boundary?.lineageRootId ?? eventID, boundary?.cutoverDate)
  }

  /// The ID of a copy in the series `rootID` that begins at `boundaryDay`.
  static func id(rootID: String, boundaryDay: String?) -> String {
    boundaryDay.map { CalendarSeriesCutoverID.make(lineageRootId: rootID, cutoverDate: $0) } ?? rootID
  }

  /// `endingBy` is where a part that is still in Lorvex begins, which the backup
  /// does not know when the series was split later.
  init?(
    of eventID: String, rootID: String, in payload: LorvexDataExportPayload, endingBy livePart: String?
  ) {
    guard var event = Self.parts(in: payload).first(where: { $0.id == eventID }) else { return nil }
    let place = Self.place(of: eventID, in: payload)
    let boundaryDays = (payload.calendarSeriesCutovers ?? []).filter { $0.lineageRootId == place.rootID }
      .map(\.cutoverDate)
    let end = (boundaryDays.filter { $0 > place.boundaryDay ?? "" } + [livePart].compactMap(\.self)).min()

    let copyID = Self.id(rootID: rootID, boundaryDay: place.boundaryDay)
    event.id = copyID
    event.seriesCutoverId = place.boundaryDay == nil ? nil : copyID
    cutovers = [(place.boundaryDay, CalendarSeriesCutoverState.active), (end, .deleted)].compactMap { day, state in
      day.map {
        ExportCalendarSeriesCutover(
          id: Self.id(rootID: rootID, boundaryDay: $0), lineageRootId: rootID, cutoverDate: $0,
          state: state.rawValue)
      }
    }

    let days = (payload.calendarEvents ?? []).compactMap { day -> ExportCalendarEvent? in
      guard day.seriesId == eventID, let generation = day.recurrenceGeneration,
        let date = day.recurrenceInstanceDate
      else { return nil }
      var copy = day
      copy.seriesId = copyID
      copy.id = CalendarOccurrenceDecisionID.make(
        seriesId: copyID, recurrenceGeneration: generation, recurrenceInstanceDate: date)
      return copy
    }
    events = [event] + days
  }
}
