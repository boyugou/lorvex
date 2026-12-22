import Foundation

/// Canonical typed wrapper around a UTC instant rendered in the canonical
/// sync-timestamp wire form: RFC 3339, **millisecond** precision, trailing `Z`
/// (`YYYY-MM-DDTHH:MM:SS.mmmZ`, exactly 24 characters).
///
/// Ordering is instant-backed (byte-compares become value-compares), and the
/// only way to produce one is ``now()`` / ``init(date:)`` / ``parse(_:)`` — every
/// constructor renders through ``SyncTimestampFormat/format(_:)``, so the
/// canonical shape is type-system enforced. JSON encoding preserves the same
/// canonical string.
///
/// The fixed millisecond precision matches SQLite's
/// `strftime('%Y-%m-%dT%H:%M:%fZ', 'now')` and the CloudKit record format, so
/// lexicographic comparisons against peer-emitted timestamps stay correct
/// regardless of the precision a peer happened to render.
public struct SyncTimestamp: Sendable, Equatable, Hashable, Comparable, Codable {
  /// The instant truncated to whole milliseconds (the canonical form carries no
  /// finer precision, so equality / ordering must compare at that resolution).
  let epochMilliseconds: Int64

  init(epochMilliseconds: Int64) {
    self.epochMilliseconds = epochMilliseconds
  }

  /// Wrap a `Foundation.Date` (interpreted as a UTC instant), truncating to
  /// millisecond precision to match the rendered canonical form.
  public init(date: Date) {
    self.epochMilliseconds = SyncTimestampFormat.epochMillis(from: date)
  }

  /// Capture the current wall clock as a canonical sync timestamp.
  public static func now() -> SyncTimestamp {
    SyncTimestamp(date: Date())
  }

  /// The instant as a `Foundation.Date`, at the canonical millisecond
  /// resolution. Use when a caller needs to re-project the instant into a
  /// local calendar (e.g. folding a completion timestamp to its local day).
  public var date: Date {
    Date(timeIntervalSince1970: Double(epochMilliseconds) / 1000.0)
  }

  /// Owned canonical-form rendering (`YYYY-MM-DDTHH:MM:SS.mmmZ`).
  public var asString: String {
    SyncTimestampFormat.format(epochMilliseconds: epochMilliseconds)
  }

  /// Parse a sync timestamp from the canonical wire form. Accepts any
  /// second/ms/µs-precision RFC 3339 string with a UTC offset (`Z` or `+00:00`)
  /// and re-renders at canonical millisecond precision. Rejects non-UTC offsets.
  public static func parse(_ raw: String) -> SyncTimestamp? {
    guard let parsed = SyncTimestampFormat.parseRfc3339(raw), parsed.offsetSeconds == 0 else {
      return nil
    }
    return SyncTimestamp(epochMilliseconds: parsed.epochMilliseconds)
  }

  /// ``parse(_:)`` for a timestamp from outside the sync wire, whose offset may
  /// be any: `2026-06-01T09:00:00+02:00` is 07:00 in UTC.
  public static func parse(anyOffset raw: String) -> SyncTimestamp? {
    SyncTimestampFormat.parseRfc3339(raw).map { SyncTimestamp(epochMilliseconds: $0.epochMilliseconds) }
  }

  public static func < (lhs: SyncTimestamp, rhs: SyncTimestamp) -> Bool {
    lhs.epochMilliseconds < rhs.epochMilliseconds
  }

  public init(from decoder: Decoder) throws {
    let raw = try decoder.singleValueContainer().decode(String.self)
    guard let ts = SyncTimestamp.parse(raw) else {
      throw DecodingError.dataCorrupted(
        .init(
          codingPath: decoder.codingPath,
          debugDescription:
            "invalid sync timestamp: expected RFC 3339 with a UTC offset (`Z` or `+00:00`)"))
    }
    self = ts
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(asString)
  }
}

/// RFC 3339 / canonical sync-timestamp string functions (the `format_*` /
/// `normalize_*` family). All math runs in UTC on the Gregorian calendar, so
/// output is deterministic regardless of the host time zone.
public enum SyncTimestampFormat {
  static let utcCalendar: Calendar = IsoDate.calendar

  /// Whole milliseconds since the Unix epoch, rounding toward negative infinity
  /// so sub-millisecond fractions never round a timestamp forward.
  static func epochMillis(from date: Date) -> Int64 {
    let seconds = date.timeIntervalSince1970
    return Int64((seconds * 1000.0).rounded(.down))
  }

  /// Canonical millisecond-precision render of the current wall clock.
  public static func syncTimestampNow() -> String {
    format(epochMilliseconds: epochMillis(from: Date()))
  }

  /// Format a `Foundation.Date` (UTC instant) in the canonical sync-timestamp
  /// shape.
  public static func formatSyncTimestamp(_ date: Date) -> String {
    format(epochMilliseconds: epochMillis(from: date))
  }

  /// Canonicalize a user-supplied RFC 3339 instant into the stored sync-timestamp
  /// form. Unlike ``normalizeSyncTimestamp(_:)`` this accepts non-UTC offsets and
  /// converts them to UTC.
  public static func canonicalizeRfc3339Instant(_ raw: String) -> String? {
    guard let parsed = parseRfc3339(raw) else { return nil }
    return format(epochMilliseconds: parsed.epochMilliseconds)
  }

  /// Normalize an RFC 3339 UTC timestamp to the canonical millisecond form.
  /// Rejects non-UTC offsets.
  public static func normalizeSyncTimestamp(_ raw: String) -> String? {
    guard let parsed = parseRfc3339(raw), parsed.offsetSeconds == 0 else { return nil }
    return format(epochMilliseconds: parsed.epochMilliseconds)
  }

  /// Render whole milliseconds since epoch as `YYYY-MM-DDTHH:MM:SS.mmmZ`.
  static func format(epochMilliseconds: Int64) -> String {
    let wholeSeconds = Int(floorDiv(epochMilliseconds, 1000))
    let millis = Int(epochMilliseconds - Int64(wholeSeconds) * 1000)
    let day = Int(floorDiv(epochMilliseconds, 86_400_000))
    if IsoDate.computedDays.contains(day) {
      let ymd = IsoDate.ymdFromDayNumber(day)
      let second = wholeSeconds - day * 86_400
      return FixedWidthText.string(length: 24) { text in
        text.number(ymd.year, width: 4)
        text.mark("-")
        text.number(ymd.month, width: 2)
        text.mark("-")
        text.number(ymd.day, width: 2)
        text.mark("T")
        text.number(second / 3600, width: 2)
        text.mark(":")
        text.number(second / 60 % 60, width: 2)
        text.mark(":")
        text.number(second % 60, width: 2)
        text.mark(".")
        text.number(millis, width: 3)
        text.mark("Z")
      }
    }
    let date = Date(timeIntervalSince1970: TimeInterval(wholeSeconds))
    let c = utcCalendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    return String(
      format: "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ",
      c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0, millis)
  }

  static func floorDiv(_ a: Int64, _ b: Int64) -> Int64 {
    let q = a / b
    return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q
  }

  /// Parsed RFC 3339 result: the instant in whole milliseconds since epoch and
  /// the source offset in seconds (`0` for `Z` / `+00:00`).
  struct Parsed {
    let epochMilliseconds: Int64
    let offsetSeconds: Int
  }

  /// Strict RFC 3339 date-time parser sufficient for sync timestamps:
  /// `YYYY-MM-DDTHH:MM:SS[.fraction]<offset>` where offset is `Z`, `z`, or
  /// `±HH:MM`. The `T` separator may also be a space (RFC 3339 §5.6 allows it).
  /// Fractional seconds of any digit count are accepted and truncated to
  /// milliseconds. Returns `nil` on any deviation.
  static func parseRfc3339(_ raw: String) -> Parsed? {
    var raw = raw
    return raw.withUTF8 { parseRfc3339($0) }
  }

  private static func parseRfc3339(_ bytes: UnsafeBufferPointer<UInt8>) -> Parsed? {
    guard bytes.count >= 20, bytes[4] == UInt8(ascii: "-"), bytes[7] == UInt8(ascii: "-"),
      [UInt8(ascii: "T"), UInt8(ascii: "t"), UInt8(ascii: " ")].contains(bytes[10]),
      bytes[13] == UInt8(ascii: ":"), bytes[16] == UInt8(ascii: ":"),
      let year = IsoDate.number(bytes[0..<4]), let month = IsoDate.number(bytes[5..<7]),
      let day = IsoDate.number(bytes[8..<10]), let hour = IsoDate.number(bytes[11..<13]),
      let minute = IsoDate.number(bytes[14..<16]), let second = IsoDate.number(bytes[17..<19]),
      (1...12).contains(month), (1...31).contains(day),
      (0...23).contains(hour), (0...59).contains(minute), (0...60).contains(second)
    else { return nil }

    // optional fraction, then offset
    var idx = 19
    var fractionMillis = 0
    if bytes[idx] == UInt8(ascii: ".") {
      let first = idx + 1
      idx = bytes[first...].firstIndex { !IsoDate.isAsciiDigit($0) } ?? bytes.count
      guard idx > first else { return nil }
      // truncate to milliseconds (first 3 digits, zero-padded)
      for position in first..<first + 3 {
        fractionMillis = fractionMillis * 10 + (position < idx ? IsoDate.digit(bytes[position]) : 0)
      }
    }

    var offsetSeconds = 0
    guard idx < bytes.count else { return nil }
    switch bytes[idx] {
    case UInt8(ascii: "Z"), UInt8(ascii: "z"):
      guard idx + 1 == bytes.count else { return nil }
    case UInt8(ascii: "+"), UInt8(ascii: "-"):
      // ±HH:MM
      guard idx + 6 == bytes.count, bytes[idx + 3] == UInt8(ascii: ":"),
        let hours = IsoDate.number(bytes[idx + 1..<idx + 3]), let minutes = IsoDate.number(bytes[idx + 4..<idx + 6]),
        (0...23).contains(hours), (0...59).contains(minutes)
      else { return nil }
      offsetSeconds = (hours * 3600 + minutes * 60) * (bytes[idx] == UInt8(ascii: "-") ? -1 : 1)
    default:
      return nil
    }

    // A leap second normalizes into the next minute, and the next day at
    // midnight, which the calendar's round trip below rejects.
    if second < 60, let ymd = IsoDate.validatedYMD(year: year, month: month, day: day) {
      let dayNumber = IsoDate.dayNumber(ymd)
      if IsoDate.computedDays.contains(dayNumber) {
        let seconds = Int64(dayNumber * 86_400 + hour * 3600 + minute * 60 + second - offsetSeconds)
        return Parsed(epochMilliseconds: seconds * 1000 + Int64(fractionMillis), offsetSeconds: offsetSeconds)
      }
    }

    var dc = DateComponents()
    dc.year = year
    dc.month = month
    dc.day = day
    dc.hour = hour
    dc.minute = minute
    dc.second = second
    guard let date = utcCalendar.date(from: dc) else { return nil }
    // Validate the date round-trips (rejects 2026-13-01 etc.).
    let back = utcCalendar.dateComponents([.year, .month, .day], from: date)
    guard back.year == year, back.month == month, back.day == day else { return nil }
    let utcEpochMs = Int64((date.timeIntervalSince1970).rounded(.down)) * 1000 + Int64(fractionMillis)
    // Subtract the source offset to get the true UTC instant.
    let epochMs = utcEpochMs - Int64(offsetSeconds) * 1000
    return Parsed(epochMilliseconds: epochMs, offsetSeconds: offsetSeconds)
  }
}
