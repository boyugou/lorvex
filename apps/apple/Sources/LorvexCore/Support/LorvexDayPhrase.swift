import Foundation

/// A stored calendar day named the way a sentence says it, relative to the
/// product's logical today.
///
/// Within a day of the logical today the phrase is "today", "tomorrow", or
/// "yesterday"; within the coming week it is the weekday ("Thursday");
/// otherwise it is the month and day, with the year only when it is not the
/// logical today's year ("Oct 12", "Jan 4, 2027").
///
/// Day-granular values (`planned_date`, `due_date`, `available_from`) are
/// stored as UTC midnights, and the logical today is the configured-timezone
/// day as a `yyyy-MM-dd` key. The phrase compares the two as day keys and
/// formats the day in UTC, so no device timezone moves it across a boundary.
public enum LorvexDayPhrase {
  /// Where the phrase sits in its sentence, which decides its capitalization.
  public enum Position: Sendable {
    /// Opens a sentence or stands alone as a label: "Today for 90 min", a
    /// "Tomorrow" chip.
    case leading
    /// Follows other words: "due today", "Hidden until tomorrow".
    case inline

    /// The capitalization a date formatter applies at this position. A leading
    /// date capitalizes its first word in the languages that capitalize the
    /// start of a sentence ("Lunes, 21 de septiembre"); an inline one never
    /// does.
    public var capitalizationContext: FormatStyleCapitalizationContext {
      switch self {
      case .leading: .beginningOfSentence
      case .inline: .middleOfSentence
      }
    }
  }

  /// The phrase for the stored day `date`.
  ///
  /// - Parameters:
  ///   - logicalDay: the product's logical today, `yyyy-MM-dd`. A value that
  ///     is not a day key leaves only the dated form, with its year.
  ///   - position: where the phrase sits. English capitalizes a relative day
  ///     only at the start ("Today", but "due today"); a weekday or a month
  ///     keeps its own capitalization.
  ///   - locale: the locale the weekday and the date are written in.
  public static func phrase(
    for date: Date, logicalDay: String, position: Position,
    locale: Locale = .autoupdatingCurrent
  ) -> String {
    phrase(
      for: date, storageToday: LorvexDateFormatters.ymdUTC.date(from: logicalDay),
      position: position, locale: locale)
  }

  /// Rows already have today's local day anchored at UTC midnight.
  /// Keep it as a date through both the work day and deadline phrases.
  static func phrase(
    for date: Date, storageToday: Date?, position: Position,
    locale: Locale = .autoupdatingCurrent
  ) -> String {
    let offset = storageToday.flatMap { lorvexDayOffset(fromStorageDay: $0, to: date) }
    switch offset {
    case 0: return today(position)
    case 1: return tomorrow(position)
    case -1: return yesterday(position)
    default:
      var style = Date.FormatStyle(
        locale: locale, calendar: locale.calendar, timeZone: .gmt,
        capitalizationContext: position.capitalizationContext)
      if let offset, (2...6).contains(offset) {
        return date.formatted(style.weekday(.wide))
      }
      style = style.month(.abbreviated).day()
      let sameYear = sharesYear(date, with: storageToday, in: locale.calendar)
      return date.formatted(sameYear ? style : style.year())
    }
  }

  /// A deadline's day as the words after "Due". It reads as ``phrase`` does,
  /// except that a day in the past week counts back ("3 days ago"): how late a
  /// task is matters more than which date it missed.
  public static func deadline(
    _ date: Date, logicalDay: String, locale: Locale = .autoupdatingCurrent
  ) -> String {
    deadline(date, storageToday: LorvexDateFormatters.ymdUTC.date(from: logicalDay), locale: locale)
  }

  static func deadline(
    _ date: Date, storageToday: Date?, locale: Locale = .autoupdatingCurrent
  ) -> String {
    if let days = storageToday.flatMap({ lorvexDayOffset(fromStorageDay: $0, to: date) }), (-6 ... -2).contains(days) {
      return daysAgo(-days)
    }
    return phrase(for: date, storageToday: storageToday, position: .inline, locale: locale)
  }

  /// "3 days ago", for a count of two or more.
  static func daysAgo(_ count: Int) -> String {
    String(
      localized: "day_phrase.days_ago", defaultValue: "\(count) days ago", table: "Localizable",
      bundle: CoreL10n.bundle)
  }

  /// Whether the stored day `date` falls in the logical today's year as
  /// `calendar` counts years: a Persian year turns at Nowruz in March, not on
  /// January 1. False when `logicalDay` is not a day key.
  private static func sharesYear(
    _ date: Date, with today: Date?, in calendar: Calendar
  ) -> Bool {
    guard let today else { return false }
    var calendar = calendar
    calendar.timeZone = .gmt
    return calendar.isDate(date, equalTo: today, toGranularity: .year)
  }

  /// The due day as the word after "due" in a task's sentence, which opens
  /// with the planned day when the task has one.
  ///
  /// A due day that is also the planned day reads "the same day", because the
  /// sentence has just named it ("Today, due the same day"). A deadline that
  /// passed before yesterday carries how late it is ("Sep 20 · 9 days late"),
  /// since a date leaves the reader to count; "yesterday" already says so.
  /// A finished task has nothing left to be late on, so its deadline reads as
  /// the plain day.
  ///
  /// - Parameters:
  ///   - due: the stored due day.
  ///   - plannedDay: the stored planned day, or `nil` when the task has none.
  ///   - logicalDay: the product's logical today, `yyyy-MM-dd`.
  ///   - countsLateness: whether a deadline that has passed carries how late
  ///     it is. `false` for a task that is done or cancelled.
  ///   - locale: the locale a weekday or a date is written in.
  public static func due(
    _ due: Date, plannedDay: Date?, logicalDay: String, countsLateness: Bool = true,
    locale: Locale = .autoupdatingCurrent
  ) -> String {
    let isPlannedDay =
      plannedDay.map {
        LorvexDateFormatters.ymdUTC.string(from: $0) == LorvexDateFormatters.ymdUTC.string(from: due)
      } ?? false
    let day = isPlannedDay ? sameDay : phrase(for: due, logicalDay: logicalDay, position: .inline, locale: locale)
    guard countsLateness, let offset = lorvexDayOffset(from: logicalDay, to: due), offset < -1 else {
      return day
    }
    return "\(day) · \(daysLate(-offset))"
  }

  /// Whether a task's planned day falls after a deadline that has not passed
  /// yet, so working on it that day would finish it late.
  ///
  /// False when either day is missing, when the planned day is on or before
  /// the deadline, and once the deadline has gone by: an overdue task's
  /// deadline already says how late it is, and planning it for today or later
  /// is the expected way to catch up, not a plan to warn about.
  ///
  /// - Parameters:
  ///   - planned: the stored planned day, or `nil`.
  ///   - due: the stored due day, or `nil`.
  ///   - logicalDay: the product's logical today, `yyyy-MM-dd`.
  public static func isPlannedAfterDeadline(planned: Date?, due: Date?, logicalDay: String) -> Bool {
    guard let planned, let due,
      let dueOffset = lorvexDayOffset(from: logicalDay, to: due), dueOffset >= 0,
      let plannedOffset = lorvexDayOffset(from: logicalDay, to: planned)
    else { return false }
    return plannedOffset > dueOffset
  }

  /// A planned day's phrase with the fact that it falls after the deadline
  /// ("Tomorrow · after the deadline"), for a planned day
  /// ``isPlannedAfterDeadline(planned:due:logicalDay:)`` flags. The fact
  /// keeps its words together, so a value too wide for its line wraps after
  /// the separator rather than inside the fact.
  public static func afterDeadline(_ plannedPhrase: String) -> String {
    let fact = String(
      localized: "day_phrase.after_deadline", defaultValue: "after the deadline", table: "Localizable",
      bundle: CoreL10n.bundle)
    return "\(plannedPhrase) · \(lorvexUnbreakable(fact))"
  }

  private static func today(_ position: Position) -> String {
    switch position {
    case .leading:
      String(localized: "day_phrase.today", defaultValue: "Today", table: "Localizable", bundle: CoreL10n.bundle)
    case .inline:
      String(localized: "day_phrase.today.inline", defaultValue: "today", table: "Localizable", bundle: CoreL10n.bundle)
    }
  }

  private static func tomorrow(_ position: Position) -> String {
    switch position {
    case .leading:
      String(localized: "day_phrase.tomorrow", defaultValue: "Tomorrow", table: "Localizable", bundle: CoreL10n.bundle)
    case .inline:
      String(
        localized: "day_phrase.tomorrow.inline", defaultValue: "tomorrow", table: "Localizable",
        bundle: CoreL10n.bundle)
    }
  }

  private static func yesterday(_ position: Position) -> String {
    switch position {
    case .leading:
      String(
        localized: "day_phrase.yesterday", defaultValue: "Yesterday", table: "Localizable", bundle: CoreL10n.bundle)
    case .inline:
      String(
        localized: "day_phrase.yesterday.inline", defaultValue: "yesterday", table: "Localizable",
        bundle: CoreL10n.bundle)
    }
  }

  private static var sameDay: String {
    String(
      localized: "day_phrase.same_day", defaultValue: "the same day", table: "Localizable",
      bundle: CoreL10n.bundle)
  }

  private static func daysLate(_ days: Int) -> String {
    String(
      localized: "day_phrase.days_late", defaultValue: "\(days) days late", table: "Localizable",
      bundle: CoreL10n.bundle)
  }
}

/// Whole days from the logical today to a stored day; negative when the day is
/// in the past. `nil` when `logicalDay` is not a parseable `yyyy-MM-dd`.
public func lorvexDayOffset(from logicalDay: String, to date: Date) -> Int? {
  guard let start = LorvexDateFormatters.ymdUTC.date(from: logicalDay) else { return nil }
  return lorvexDayOffset(fromStorageDay: start, to: date)
}

private func lorvexDayOffset(fromStorageDay start: Date, to date: Date) -> Int? {
  // The day key starts at UTC midnight. Floor so even one second before
  // midnight counts as the previous day, without a formatter round trip.
  return Int(exactly: (date.timeIntervalSince(start) / 86_400).rounded(.down))
}
