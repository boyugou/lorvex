import LorvexDomain
import LorvexStore

/// An event of a backup under a new identity.
///
/// Changing or deleting an event "from this day on" splits its series, and each
/// part is deleted on its own, so each part is copied on its own: the copy ends
/// where the next part began. The days changed or cancelled within a part are
/// rows named after it, and are named after the copy here.
struct BackupEventCopy {
  let cutovers: [ExportCalendarSeriesCutover]
  let events: [ExportCalendarEvent]

  /// The events a person can delete: whole ones and the parts of a split series.
  static func parts(in payload: LorvexDataExportPayload) -> [ExportCalendarEvent] {
    let active = CalendarSeriesCutoverState.active.rawValue
    let gone = Set((payload.calendarSeriesCutovers ?? []).filter { $0.state != active }.map(\.id))
    return (payload.calendarEvents ?? []).filter { $0.seriesId == nil && !gone.contains($0.id) }
  }

  init?(of eventID: String, copyID: String, in payload: LorvexDataExportPayload) {
    guard var event = Self.parts(in: payload).first(where: { $0.id == eventID }) else { return nil }
    event.id = copyID
    event.seriesCutoverId = nil

    let boundaries = payload.calendarSeriesCutovers ?? []
    let start = boundaries.first { $0.id == eventID }
    let nextPart = boundaries.filter {
      $0.lineageRootId == start?.lineageRootId ?? eventID
        && $0.cutoverDate > start?.cutoverDate ?? ""
    }.map(\.cutoverDate).min()
    cutovers =
      nextPart.map { day in
        [
          ExportCalendarSeriesCutover(
            id: CalendarSeriesCutoverID.make(lineageRootId: copyID, cutoverDate: day),
            lineageRootId: copyID, cutoverDate: day, state: CalendarSeriesCutoverState.deleted.rawValue)
        ]
      } ?? []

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
