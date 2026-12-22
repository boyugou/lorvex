import Foundation

// A repeating event is written in its own time zone (`DTSTART;TZID=`), as RFC
// 5545 section 3.3.10 reads a rule: BYDAY and BYMONTHDAY name days in DTSTART's
// zone, and each occurrence keeps DTSTART's clock time. Written in UTC, a
// Monday 20:00 in New York would be a Tuesday whose rule says Monday, and
// 09:00 would move an hour when the clocks change. A one-off event names a
// single instant, so it stays in UTC.

extension NaiveDateTime {
  init(_ date: LorvexDate, _ time: TimeOfDay) {
    self.init(
      year: date.ymd.year, month: date.ymd.month, day: date.ymd.day,
      hour: time.hour, minute: time.minute, second: time.second)
  }
}

extension CalendarIcsEvent {
  /// Whether the event is a series or a changed occurrence of one, whose
  /// `RECURRENCE-ID` has to be written the way the series writes its days.
  var isInSeries: Bool {
    recurrenceID != nil || recurrence?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
  }

  /// The zones the event's local times are written in.
  fileprivate var writtenZones: [String] {
    guard isInSeries, !isDateValueEvent(self) else { return [] }
    var zones = [timezone].compactMap(namedIcsZone)
    if case .dateTime(_, _, let zone)? = recurrenceID, let zone = namedIcsZone(zone) { zones.append(zone) }
    return zones
  }
}

/// The identifier of a zone whose offset a reader has to look up; nil for no
/// zone, an unknown one, and UTC, which are written as UTC timestamps.
private func namedIcsZone(_ timezone: String?) -> String? {
  guard let timezone, let zone = TimeZone(identifier: timezone),
    !["UTC", "GMT", "Etc/UTC", "Etc/GMT"].contains(zone.identifier)
  else { return nil }
  return timezone
}

/// The parameters and value of a series' `DTSTART`, `DTEND`, `EXDATE`, or
/// `RECURRENCE-ID`: `;TZID=America/New_York:20260318T093000`, or a UTC
/// timestamp for an event without a named zone.
func seriesIcsDateTime(date: LorvexDate, time: TimeOfDay, timezone: String?) -> String {
  seriesIcsDateTime(NaiveDateTime(date, time), timezone: timezone)
}

func seriesIcsDateTime(_ local: NaiveDateTime, timezone: String?) -> String {
  guard let zone = namedIcsZone(timezone) else {
    return ":" + localNaiveToUtcIcsString(local, timezone: timezone)
  }
  return ";TZID=\(zone):\(formatNaiveIcs(local))"
}

/// One `VTIMEZONE` for each zone the events name, which RFC 5545 requires and
/// readers without a zone database need. Each change of offset is written out,
/// from the first event that uses the zone until ten years from now.
func vtimezoneLines(for events: [CalendarIcsEvent], now: Date = Date()) -> [String] {
  var firstDayByZone: [String: LorvexDate] = [:]
  for event in events {
    for zone in event.writtenZones {
      var first = min(event.startDate.asString, firstDayByZone[zone]?.asString ?? event.startDate.asString)
      if case .dateTime(let day, _, _)? = event.recurrenceID { first = min(first, day.asString) }
      firstDayByZone[zone] = try? LorvexDate.parse(first).get()
    }
  }
  let horizon = now.addingTimeInterval(10 * 366 * 86_400)
  return firstDayByZone.sorted { $0.key < $1.key }.flatMap { identifier, firstDay -> [String] in
    guard let zone = TimeZone(identifier: identifier),
      let firstInstant = IsoDate.calendar.date(
        from: DateComponents(year: firstDay.ymd.year, month: firstDay.ymd.month, day: firstDay.ymd.day))
    else { return [] }
    // The local day may start before its UTC day does.
    var instant = firstInstant.addingTimeInterval(-86_400)
    let base = zone.secondsFromGMT(for: instant)
    var lines = ["BEGIN:VTIMEZONE", "TZID:\(identifier)"]
    lines += observance(
      isDaylight: zone.isDaylightSavingTime(for: instant), start: "19700101T000000", from: base, to: base)
    while let next = zone.nextDaylightSavingTimeTransition(after: instant), next <= horizon {
      let before = zone.secondsFromGMT(for: next.addingTimeInterval(-1))
      lines += observance(
        isDaylight: zone.isDaylightSavingTime(for: next), start: localStamp(next, offset: before),
        from: before, to: zone.secondsFromGMT(for: next))
      instant = next
    }
    lines.append("END:VTIMEZONE")
    return lines
  }
}

private func observance(isDaylight: Bool, start: String, from: Int, to: Int) -> [String] {
  let kind = isDaylight ? "DAYLIGHT" : "STANDARD"
  return [
    "BEGIN:\(kind)", "DTSTART:\(start)", "TZOFFSETFROM:\(icsOffset(from))", "TZOFFSETTO:\(icsOffset(to))",
    "END:\(kind)",
  ]
}

private func localStamp(_ instant: Date, offset: Int) -> String {
  let c = IsoDate.calendar.dateComponents(
    [.year, .month, .day, .hour, .minute, .second], from: instant.addingTimeInterval(Double(offset)))
  return formatNaiveIcs(
    NaiveDateTime(
      year: c.year ?? 0, month: c.month ?? 0, day: c.day ?? 0, hour: c.hour ?? 0, minute: c.minute ?? 0,
      second: c.second ?? 0))
}

private func icsOffset(_ seconds: Int) -> String {
  let size = abs(seconds)
  let stamp = String(format: "%@%02d%02d", seconds < 0 ? "-" : "+", size / 3_600, size / 60 % 60)
  return size % 60 == 0 ? stamp : stamp + String(format: "%02d", size % 60)
}
