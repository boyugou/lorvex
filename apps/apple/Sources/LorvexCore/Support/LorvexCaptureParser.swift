import Foundation
import LorvexDomain

/// Reads a capture line: the details it names, and the title left once they
/// are taken out.
///
/// The line is read with the vocabularies of the user's languages
/// (``LorvexCaptureVocabulary/vocabularies(for:)``): English and Chinese, in
/// Simplified or Traditional characters, always, and Japanese, Korean,
/// French, Portuguese, Spanish, Italian, Russian, Ukrainian, Polish, Arabic,
/// Persian, Marathi, Hindi, Bengali, Telugu, Tamil, Urdu, Hebrew, German, Dutch,
/// Romanian, Malay, Indonesian, Vietnamese, Turkish, Thai, and Greek for a user
/// who reads them. Each vocabulary lists its words. The details are read one
/// kind at a time:
///
/// 1. `#words`, read as typed. A `#word` names a list when it matches a
///    list's name or alias by its letters and digits, ignoring case and
///    accents ("#offsite2026", "#manana" for "Mañana"); any other `#word` is
///    a tag. A word's combining marks (Devanagari, Bengali, Telugu, Tamil, and Thai
///    vowel signs, Arabic harakat, Hebrew niqqud) and joiners (Persian, Urdu,
///    Indic) are part of it.
/// 2. Text that looks like a detail but is none ("до 18:00", a deadline that
///    is no start time), which a vocabulary lists as text to keep
///    (``LorvexCaptureVocabulary/keptInTitle``). It stays in the title whole:
///    no rule reads a part of it, so English does not take its "18:00" and
///    leave "до" behind.
/// 3. Date ranges ("May 3-5", "del 3 al 5 de mayo", 5月3日到5日), before
///    clock times and lengths, so a range's day numbers are not read as
///    hours or amounts ("de 3 a 5 de maio" is not 15:00 to 17:00), and before
///    the day rules, so none of them reads one end of a range. The range's
///    first day is the planned day and its last the due day for one task.
///    An explicit “until” can bound a series. The whole range is one phrase.
/// 4. Priority, length, and clock time, so the day rules judge a weekday
///    against the title words alone.
/// 5. Repeats, before days, so "every monday" and 每周一 are not read as one
///    planned Monday, and 每月5号 not as one 5th. A valid end date can
///    close a cadence phrase such as “daily” before the deadline rules run.
/// 6. The due day, before the planned day, so "by friday" and "周五前" are not
///    read as planned days.
/// 7. The planned day.
///
/// The first phrase of each kind counts; a later one stays in the title. A
/// date range takes both the planned day and the due day, so any other day
/// phrase in the line stays in the title. Text written as a range that names
/// no days ("May 5-3", an end that is not after its start) stays in the title
/// whole: no other rule reads a part of it. A time range ("3-4pm",
/// 下午3点到5点) names the time and, unless the line names a length, the
/// length. A clock time written without AM, PM, or a part of the day, named
/// with a day's evening ("tonight 8:00", "今晚8点"), is that evening, and its
/// 12 o'clock the midnight that ends the day. A time after the midnight that
/// ends its day ("at midnight", "晚上12点") moves the planned day one day on,
/// and with it the days a repeat names ("每周五晚上12点" repeats on Saturdays
/// at 00:00). Recognized phrases are removed from the title; between two
/// characters of a script written without spaces (Chinese characters,
/// Japanese kana) a phrase leaves no gap, elsewhere a space.
///
/// A capture line is one line: text pasted over several lines is read with each
/// line break, and the whitespace around it, as one space, so the details are
/// read across the breaks and the title never holds one.
public enum LorvexCaptureParser {
  private static let hashWord = LorvexCapturePatterns.regex(#"(?<![\p{L}\p{M}\p{N}])#([\p{L}\p{M}\p{N}_‌‍-]+)"#)

  /// A list the parser can match a `#word` against.
  public struct ListOption: Sendable {
    public var id: String
    /// The name the parse reports, as the interface shows it.
    public var name: String
    /// Other names a `#word` may use for the list, such as the stored English
    /// name of a list the interface shows under a localized one.
    public var aliases: [String]

    public init(id: String, name: String, aliases: [String] = []) {
      self.id = id
      self.name = name
      self.aliases = aliases
    }

    /// The option for `list`: its shown name, answering to its stored name too
    /// (``LorvexList/matchNames``), so `#收件箱` and `#inbox` both find the
    /// seeded Inbox in a Chinese interface.
    public init(list: LorvexList) {
      let names = list.matchNames
      self.init(id: list.id, name: names[0], aliases: Array(names.dropFirst()))
    }
  }

  /// The longest line read for details, in UTF-16 code units: twice the longest
  /// title a task can have (``ValidationLimits/maxTitleLength``). A longer line
  /// would need more than half of its text to be details to fit in a title, and
  /// every pattern scans the whole line, so reading a pasted page would stall the
  /// field that parses its line on each keystroke.
  public static let maxReadLength = 2 * ValidationLimits.maxTitleLength

  /// Compiles every pattern a parse reads `languages` with, so the first line
  /// typed does not wait for it.
  ///
  /// A parse compiles each pattern the first time it is used
  /// (``LorvexCapturePatterns``), which takes up to a third of a second for a
  /// language with many words, Hebrew and Persian among them. Left to the first
  /// parse, that stalls the first keystroke of a capture field, which previews
  /// its line as it is typed. Calling this from a background task once the app is
  /// up moves the cost off the main thread. It is safe from any thread and cheap
  /// once the patterns are compiled.
  public static func warmUp(languages: [String] = Locale.preferredLanguages) {
    _ = parse("Call tomorrow", lists: [], todayWeekday: 1, today: "2026-01-01", languages: languages)
  }

  /// Parse a line against the product’s logical day, including its weekday.
  public static func parse(
    _ text: String, lists: [ListOption], today: String, languages: [String] = Locale.preferredLanguages
  ) -> LorvexCaptureParse {
    parse(text, lists: lists, weekdayOverride: nil, today: today, languages: languages)
  }

  /// Parse one capture line.
  ///
  /// A line longer than ``maxReadLength`` is read as a title and nothing more.
  ///
  /// - Parameters:
  ///   - text: what the user typed.
  ///   - lists: the lists a `#word` may name; matching ignores case, spaces,
  ///     and punctuation, so `#offsite2026` finds "Offsite 2026".
  ///   - todayWeekday: the logical today's weekday, 1 = Sunday … 7 = Saturday
  ///     (the Gregorian `Calendar` convention). A weekday name means the next
  ///     such day, a full week ahead when it names today.
  ///   - today: the logical today as `yyyy-MM-dd`. Dates written out ("Oct 5",
  ///     10月5日) are recognized only when it is given.
  ///   - languages: the languages the user reads, as BCP 47 codes, which
  ///     decide whether Japanese, Korean, French, Portuguese, Spanish,
  ///     Italian, Russian, Ukrainian, Polish, Arabic, Persian, Marathi, Hindi,
  ///     Bengali, Telugu, Tamil, Urdu, Hebrew, German, Dutch, Romanian, Malay,
  ///     Indonesian, Vietnamese, Turkish, Thai, and Greek words are read.
  public static func parse(
    _ text: String, lists: [ListOption], todayWeekday: Int, today: String? = nil,
    languages: [String] = Locale.preferredLanguages
  ) -> LorvexCaptureParse {
    parse(text, lists: lists, weekdayOverride: todayWeekday, today: today, languages: languages)
  }

  /// Detail vocabularies read composed letters. All edits and displayed phrases use
  /// the original line, including the spelling of titles and tags pasted by the user.
  private struct MatchingLine {
    let text: String
    private let originalOffsets: [Int]

    init(_ original: String) {
      guard !original.utf8.allSatisfy({ $0 < 128 }),
        !original.utf8.elementsEqual(original.precomposedStringWithCanonicalMapping.utf8)
      else {
        text = original
        originalOffsets = []
        return
      }
      var composed = ""
      var offsets = [0]
      var originalEnd = 0
      for character in original {
        let typed = String(character)
        let candidate = typed.precomposedStringWithCanonicalMapping
        // Some precomposed Indic letters are excluded from canonical composition.
        // Keep their spelling when NFC would expand them.
        let form = candidate.utf16.count <= typed.utf16.count ? candidate : typed
        composed += form
        originalEnd += typed.utf16.count
        offsets.append(contentsOf: repeatElement(-1, count: form.utf16.count - 1))
        offsets.append(originalEnd)
      }
      text = composed
      originalOffsets = offsets
    }

    func originalRange(_ range: NSRange) -> NSRange? {
      guard !originalOffsets.isEmpty else { return range }
      let start = originalOffsets[range.location]
      let end = originalOffsets[NSMaxRange(range)]
      guard start >= 0, end >= 0 else { return nil }
      return NSRange(location: start, length: end - start)
    }
  }

  /// An unconsumed, contiguous slice of the original line. A read rule can see
  /// the whole slice, including the words around its match.
  private struct Fragment {
    let text: String
    let offset: Int
    let line: MatchingLine
    var readingForms: [Int: String] = [:]

    init(_ text: Substring, offset: Int) {
      self.text = String(text)
      self.offset = offset
      self.line = MatchingLine(self.text)
    }

    func piece(_ range: Range<String.Index>) -> Fragment? {
      let slice = text[range]
      guard !slice.allSatisfy(\.isWhitespace) else { return nil }
      return Fragment(slice, offset: offset + NSRange(range, in: text).location)
    }

    mutating func readingForm(_ vocabulary: LorvexCaptureVocabulary, index: Int) -> String {
      if let cached = readingForms[index] { return cached }
      let form = vocabulary.readingForm(line.text)
      readingForms[index] = form
      return form
    }
  }

  private static func parse(
    _ text: String, lists: [ListOption], weekdayOverride: Int?, today: String?, languages: [String]
  ) -> LorvexCaptureParse {
    typealias Vocabulary = LorvexCaptureVocabulary
    guard !text.isEmpty, text.utf16.count <= maxReadLength else { return plainTitle(text) }
    let text = singleLine(text)
    var result = LorvexCaptureParse(
      title: text, plannedDayOffset: nil, dueDayOffset: nil, estimatedMinutes: nil,
      startMinutes: nil, recurrence: nil, recurrenceStartOffset: nil, listID: nil, listName: nil,
      priority: nil, tags: [], phrases: [])
    let todayDate = today.flatMap(dayDate)
    let todayWeekday = weekdayOverride ?? todayDate.map { Vocabulary.utcCalendar.component(.weekday, from: $0) } ?? 1
    var clockTime: Vocabulary.ClockTime?
    var isPlannedForEvening = false
    // Match against the input as typed. Removing one detail while looking for
    // another could turn "every #work Monday" into an unintended repeat.
    var found: [(range: NSRange, phrase: LorvexCaptureParse.Phrase)] = []
    var claimed: [NSRange] = []
    var fragments = [Fragment(text[...], offset: 0)]
    let vocabularies = Vocabulary.vocabularies(for: languages)
    let hourClockReaders = vocabularies.indices.filter { vocabularies[$0].writesClockTimesWithH }

    // The first eligible match wins. Validate its original character boundaries
    // before recording any task detail, even if a regex matched only part of a letter.
    func take(
      _ expression: NSRegularExpression?, vocabulary index: Int? = nil,
      _ handle: (NSTextCheckingResult, String, NSRange, Fragment) -> LorvexCaptureParse.Kind?
    ) {
      guard let regex = expression else { return }
      var splits: [(index: Int, remaining: [Fragment])] = []
      for i in fragments.indices {
        let matchable: String
        if let index {
          matchable = fragments[i].readingForm(vocabularies[index], index: index)
        } else {
          matchable = fragments[i].text
        }
        let fragment = fragments[i]
        let searchRange = NSRange(matchable.startIndex..., in: matchable)
        var pieces: [Fragment] = []
        var start = fragment.text.startIndex
        for match in regex.matches(in: matchable, range: searchRange) {
          let local = index == nil ? match.range : fragment.line.originalRange(match.range)
          guard let local, let range = Range(local, in: fragment.text),
            range.lowerBound.samePosition(in: fragment.text) != nil,
            range.upperBound.samePosition(in: fragment.text) != nil
          else { continue }
          let offsets = NSRange(location: fragment.offset + local.location, length: local.length)
          guard !claimed.contains(where: { NSIntersectionRange($0, offsets).length > 0 }),
            let kind = handle(match, matchable, offsets, fragment)
          else { continue }
          let typed = String(fragment.text[range]).trimmingCharacters(in: .whitespaces)
          found.append((offsets, .init(kind: kind, text: typed)))
          if let prefix = fragment.piece(start..<range.lowerBound) { pieces.append(prefix) }
          start = range.upperBound
        }
        if start != fragment.text.startIndex {
          if let suffix = fragment.piece(start..<fragment.text.endIndex) { pieces.append(suffix) }
          splits.append((i, pieces))
        }
      }
      for split in splits.reversed() {
        fragments.replaceSubrange(split.index...split.index, with: split.remaining)
      }
    }

    func context(_ match: NSTextCheckingResult, _ source: String) -> Vocabulary.Match {
      Vocabulary.Match(result: match, source: source, todayWeekday: todayWeekday, today: todayDate)
    }
    // Some duration vocabularies read a bare "15h" even inside another
    // language's "um 15h". Yield only to an actual clock or duration
    // phrase in this fragment. Explicit lengths such as Polish "przez 15h"
    // still belong to their own reader.
    var hourReadingEnds: [NSRange: [Int]] = [:]
    func hasHourReading(_ range: NSRange, in fragment: Fragment) -> Bool {
      let key = NSRange(location: fragment.offset, length: fragment.text.utf16.count)
      let end = NSMaxRange(range)
      if let cached = hourReadingEnds[key] { return cached[range.location] >= end }
      // Each position holds the furthest end of a single reading that covers
      // it. Two adjacent phrases cannot jointly cover one candidate.
      var ends = Array(repeating: 0, count: fragment.line.text.utf16.count)
      for index in hourClockReaders {
        let reader = vocabularies[index]
        let source = fragment.readingForms[index] ?? reader.readingForm(fragment.line.text)
        func collect<Value>(_ rules: [Vocabulary.Rule<Value>]) {
          for rule in rules {
            for match in rule.expression?.matches(in: source, range: NSRange(source.startIndex..., in: source)) ?? [] {
              guard let local = fragment.line.originalRange(match.range),
                rule.read(context(match, source)) != nil
              else { continue }
              let offsets = NSRange(location: fragment.offset + local.location, length: local.length)
              guard !claimed.contains(where: { NSIntersectionRange($0, offsets).length > 0 }) else { continue }
              let upper = NSMaxRange(match.range)
              for position in match.range.location..<upper { ends[position] = max(ends[position], upper) }
            }
          }
        }
        collect(reader.time)
        collect(reader.length)
      }
      hourReadingEnds[key] = ends
      return ends[range.location] >= end
    }
    // Tries every vocabulary's rules for one kind of detail. A match is taken
    // while `isOpen` holds and its rule reads a value from it.
    func read<Value>(
      _ rules: KeyPath<Vocabulary, [Vocabulary.Rule<Value>]>, as kind: LorvexCaptureParse.Kind,
      while isOpen: () -> Bool, _ record: (Value) -> Void
    ) {
      for (index, vocabulary) in vocabularies.enumerated() {
        for rule in vocabulary[keyPath: rules] {
          guard isOpen() else { return }
          take(rule.expression, vocabulary: index) { match, source, _, fragment in
            guard isOpen() else { return nil }
            let candidate = context(match, source)
            guard let value = rule.read(candidate) else { return nil }
            if kind == .length, !hourClockReaders.isEmpty, !vocabulary.writesClockTimesWithH,
              candidate.group(0)?.prefixMatch(of: /\d{1,2}[hH]/) != nil,
              hasHourReading(match.range, in: fragment)
            {
              return nil
            }
            record(value)
            return kind
          }
        }
      }
    }

    take(hashWord) { match, source, _, _ in
      guard let range = Range(match.range(at: 1), in: source) else { return nil }
      let name = String(source[range])
      let key = normalized(name)
      if result.listID == nil,
        let list = lists.first(where: { option in
          ([option.name] + option.aliases).contains { normalized($0) == key }
        })
      {
        result.listID = list.id
        result.listName = list.name
        return .list
      }
      result.tags.append(name)
      return .tag
    }
    // Text to keep in the title claims its span, so no rule reads a part of it.
    for (index, vocabulary) in vocabularies.enumerated() {
      for rule in vocabulary.keptInTitle {
        take(rule.expression, vocabulary: index) { match, source, offsets, _ in
          if rule.read(context(match, source)) == true { claimed.append(offsets) }
          return nil
        }
      }
    }
    var span: Vocabulary.DayRange?
    // A date range takes both day slots, so it counts only while both are
    // free; one that names no days claims its text instead.
    for (index, vocabulary) in vocabularies.enumerated() {
      for rule in vocabulary.dateRange {
        take(rule.expression, vocabulary: index) { match, source, offsets, _ in
          guard result.plannedDayOffset == nil, result.dueDayOffset == nil,
            let reading = rule.read(context(match, source))
          else { return nil }
          switch reading {
          case .range(let days):
            if days.boundsRepeat { span = days }
            result.plannedDayOffset = days.start
            result.dueDayOffset = days.end
            return .when
          case .declined:
            claimed.append(offsets)
            return nil
          }
        }
      }
    }
    read(\.priority, as: .priority, while: { result.priority == nil }) { result.priority = $0 }
    read(\.length, as: .length, while: { result.estimatedMinutes == nil }) { result.estimatedMinutes = $0 }
    read(\.time, as: .time, while: { result.startMinutes == nil }) { time in
      result.startMinutes = time.minutes
      clockTime = time
      // A range's span is its length unless the line named one.
      if result.estimatedMinutes == nil { result.estimatedMinutes = time.length }
    }
    var cadence: Vocabulary.Repeat?
    func readCadence() {
      read(\.repeats, as: .repeats, while: { cadence == nil }) { cadence = $0 }
    }
    readCadence()
    // Reserve the end before day readers can mistake it for a deadline.
    // Apply it once the first occurrence is known. A plain task still
    // reads "bis Freitag" as due Friday.
    var repeatEnd: (offset: Int, range: NSRange)?
    if span == nil {
      let original = cadence == nil ? fragments : []
      for (index, vocabulary) in vocabularies.enumerated() {
        func readEnd(_ rules: [Vocabulary.Rule<Vocabulary.Day>], when accepts: (String) -> Bool) {
          for rule in rules where repeatEnd == nil {
            take(rule.expression, vocabulary: index) { match, source, offsets, _ in
              let candidate = context(match, source)
              guard repeatEnd == nil, let phrase = candidate.group(0), accepts(phrase.lowercased()),
                let day = rule.read(candidate)
              else { return nil }
              repeatEnd = (day.offset, offsets)
              return .repeats
            }
          }
        }
        readEnd(vocabulary.repeatEnd) { _ in true }
        if let accepts = vocabulary.dueEndsRepeat {
          readEnd(vocabulary.due, when: accepts)
        }
      }
      // "Daily" and its equivalents are also adjectives. Keep their normal
      // end-of-fragment rule, but give them the boundary of a validated end
      // date. If no cadence emerges, let ordinary day rules see the whole line.
      if cadence == nil, repeatEnd != nil {
        readCadence()
        if cadence == nil {
          fragments = original
          found.removeLast()
          repeatEnd = nil
        }
      }
    }
    if let cadence {
      result.recurrence = cadence.rule
      let start = span?.start ?? 0
      if !cadence.weekdays.isEmpty {
        let weekday = (todayWeekday - 1 + start) % 7 + 1
        result.recurrenceStartOffset =
          cadence.weekdays.map { start + Vocabulary.weekdayDelta($0, todayWeekday: weekday) }.min()
      } else if let monthDay = cadence.monthDay, let todayDate,
        let first = Vocabulary.utcCalendar.date(byAdding: .day, value: start, to: todayDate)
      {
        let offset =
          monthDay == Vocabulary.lastDayOfMonth
          ? Vocabulary.monthEndOffset(from: first) : Vocabulary.offset(to: .init(day: monthDay), from: first)
        result.recurrenceStartOffset = offset.map { start + $0 }
      }
    }
    // An explicit span can bound a series. The last day must not
    // become its first deadline, and a named weekday must land inside it.
    if let span, var rule = result.recurrence {
      if cadence?.monthDay != nil, result.recurrenceStartOffset == nil { return plainTitle(text) }
      let first = result.recurrenceStartOffset ?? span.start
      guard first <= span.end, rule.count == nil, rule.until == nil, let todayDate,
        let last = Vocabulary.utcCalendar.date(byAdding: .day, value: span.end, to: todayDate)
      else { return plainTitle(text) }
      result.plannedDayOffset = first
      result.dueDayOffset = nil
      rule.until = LorvexDateFormatters.ymdUTC.string(from: last)
      result.recurrence = rule
    }
    read(\.due, as: .due, while: { span == nil && result.dueDayOffset == nil }) { result.dueDayOffset = $0.offset }
    read(\.when, as: .when, while: { result.plannedDayOffset == nil }) { day in
      if let weekday = day.weekday, var rule = result.recurrence,
        rule.freq == .weekly, rule.byDay == nil, rule.anchor == .schedule
      {
        rule.byDay = [Vocabulary.weekdayCodes[weekday]]
        result.recurrence = rule
        result.recurrenceStartOffset = Vocabulary.weekdayDelta(weekday, todayWeekday: todayWeekday)
        result.plannedDayOffset = result.recurrenceStartOffset
      } else {
        result.plannedDayOffset = day.offset
      }
      isPlannedForEvening = day.isEvening
    }
    // A day before the first occurrence, or a rule that already counts its
    // occurrences, leaves the phrase in the title whole.
    if let end = repeatEnd {
      if var rule = result.recurrence, rule.count == nil, rule.until == nil,
        end.offset >= (result.resolvedDueDayOffset ?? 0), let todayDate,
        let last = Vocabulary.utcCalendar.date(byAdding: .day, value: end.offset, to: todayDate)
      {
        rule.until = LorvexDateFormatters.ymdUTC.string(from: last)
        result.recurrence = rule
      } else {
        found.removeAll { $0.range == end.range }
      }
    }

    // "Tonight 8:00" and "今晚8点" mean that evening, and "今晚12点" the
    // midnight that ends it.
    if isPlannedForEvening, let time = clockTime, let hour = time.writtenHour,
      let night = Vocabulary.nightTime(hour: hour, minute: time.minutes % 60)
    {
      clockTime = night
      result.startMinutes = night.minutes
    }
    if clockTime?.isAfterMidnight == true {
      moveToNextDay(&result)
    }

    let ordered = found.sorted { $0.range.location < $1.range.location }
    result.phrases = ordered.map(\.phrase)
    // Work from the end so all earlier source offsets remain valid.
    var remaining = text
    for index in ordered.indices.reversed() {
      let detail = ordered[index]
      let previousEnd = index == 0 ? 0 : NSMaxRange(ordered[index - 1].range)
      guard let range = Range(detail.range, in: remaining) else { continue }
      let (span, replacement) = removal(
        of: range, in: remaining, at: detail.range, after: previousEnd, avoiding: claimed)
      guard let removed = Range(span, in: remaining) else { continue }
      remaining.replaceSubrange(removed, with: replacement)
      let shrink = span.length - replacement.utf16.count
      for index in claimed.indices where claimed[index].location >= NSMaxRange(span) {
        claimed[index].location -= shrink
      }
    }
    result.title = cleanTitle(remaining)
    // A line that is nothing but details keeps its text as the title rather than
    // creating a task with no name.
    if result.title.isEmpty { return plainTitle(text) }
    return result
  }

  /// A line read as a title alone: its text on one line, without the
  /// whitespace around it, and no detail.
  public static func plainTitle(_ text: String) -> LorvexCaptureParse {
    LorvexCaptureParse(
      title: singleLine(text).trimmingCharacters(in: .whitespacesAndNewlines),
      plannedDayOffset: nil, dueDayOffset: nil, estimatedMinutes: nil, startMinutes: nil,
      recurrence: nil, recurrenceStartOffset: nil, listID: nil, listName: nil, priority: nil,
      tags: [], phrases: [])
  }

  /// `text` with each line break, and the whitespace around it, replaced by one
  /// space between the words it separated, and dropped at either end of the
  /// text. A single-line field keeps the breaks of a multi-line paste, and a
  /// title holds none. Text without a break comes back unchanged. A parse reads
  /// its line this way, so a surface that shows the line before it is parsed
  /// shows it the same way.
  public static func singleLine(_ text: String) -> String {
    guard text.contains(where: \.isNewline) else { return text }
    var line = ""
    var afterBreak = false
    func dropTrailingWhitespace() {
      while line.last?.isWhitespace == true { line.removeLast() }
    }
    for character in text {
      if character.isNewline {
        afterBreak = true
      } else if afterBreak && character.isWhitespace {
        continue
      } else {
        if afterBreak {
          dropTrailingWhitespace()
          if !line.isEmpty { line.append(" ") }
          afterBreak = false
        }
        line.append(character)
      }
    }
    if afterBreak { dropTrailingWhitespace() }
    return line
  }

  /// Moves a line whose time falls after the midnight ending its day onto the
  /// next day: the planned day (today when the line named none), or, for a
  /// repeat that names its weekdays or its day of the month, those days and
  /// its first occurrence, so the rule and the time agree.
  private static func moveToNextDay(_ result: inout LorvexCaptureParse) {
    guard var rule = result.recurrence, rule.byDay != nil || rule.byMonthDay != nil else {
      result.plannedDayOffset = (result.plannedDayOffset ?? 0) + 1
      return
    }
    let codes = LorvexCaptureVocabulary.weekdayCodes
    rule.byDay = rule.byDay?.map { code in
      codes.firstIndex(of: code).map { codes[($0 + 1) % 7] } ?? code
    }
    // The midnight after the 31st, or the month's last day, opens the next month.
    rule.byMonthDay = rule.byMonthDay?.map { $0 == LorvexCaptureVocabulary.lastDayOfMonth ? 1 : $0 % 31 + 1 }
    result.recurrence = rule
    result.recurrenceStartOffset = result.recurrenceStartOffset.map { $0 + 1 }
    result.plannedDayOffset = result.plannedDayOffset.map { $0 + 1 }
  }

  /// The UTC midnight of a `yyyy-MM-dd` day.
  private static func dayDate(_ text: String) -> Date? {
    typealias Vocabulary = LorvexCaptureVocabulary
    guard let match = text.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})/) else { return nil }
    return Vocabulary.utcCalendar.date(
      from: DateComponents(
        year: Vocabulary.number(match.output.1), month: Vocabulary.number(match.output.2),
        day: Vocabulary.number(match.output.3)))
  }

  /// True for a character of a script written without spaces between words:
  /// a Chinese character (in Chinese or Japanese) or Japanese kana.
  private static func isUnspaced(_ character: Character) -> Bool {
    character.unicodeScalars.contains { scalar in
      scalar.properties.isIdeographic
        || (0x3040...0x30FF).contains(scalar.value)  // Hiragana, Katakana
        || (0x31F0...0x31FF).contains(scalar.value)  // Katakana phonetic extensions
        || (0xFF66...0xFF9F).contains(scalar.value)  // Halfwidth Katakana
    }
  }

  /// A list name or `#word` reduced to what a match compares: its letters and
  /// digits, folded the way search folds text (case, accents, and letter
  /// variants such as ł and ß), so "#manana" finds the list "Mañana" and
  /// "#lodz" finds "Łódź".
  private static func normalized(_ name: String) -> String {
    SearchFold.fold(name).filter { $0.isLetter || $0.isNumber }
  }

  /// The characters that end a sentence. A phrase recognized right before one
  /// ("Call mom tomorrow.") does not take it along.
  private static let sentenceMarks: Set<Character> = [
    ".", "!", "?", "…", "。", "！", "？", "।", "॥", "۔", "؟",
  ]

  /// The separators a title never starts or ends with; ``cleanTitle(_:)`` trims
  /// them where a removed phrase strands one.
  private static let strandedSeparators: Set<Character> = [
    ",", ";", ":", "-", "–", "—", "，", "、", "：", "；", "،", "؛",
  ]

  /// True when removing `phrase` from `text` would put two characters of a
  /// script written without spaces next to each other, where no space is
  /// needed to keep words apart.
  private static func joinsUnspaced(_ phrase: Range<String.Index>, in text: String) -> Bool {
    phrase.lowerBound > text.startIndex && phrase.upperBound < text.endIndex
      && isUnspaced(text[text.index(before: phrase.lowerBound)])
      && isUnspaced(text[phrase.upperBound])
  }

  /// The span a recognized phrase takes out of `text`, and the text that
  /// stands in for it.
  ///
  /// A phrase leaves a space where it stood, so the words around it stay
  /// apart (nothing between two characters of a script written without
  /// spaces). A sentence mark right after the phrase changes that, so the line
  /// does not keep a gap in front of the mark:
  /// - after a word ("Call mom tomorrow."), the whitespace before the phrase
  ///   goes with it and the mark stays on the word ("Call mom.");
  /// - after nothing, a separator, or another mark ("Tomorrow. Call mom"), the
  ///   phrase was a sentence of its own, so the marks that close it go with it.
  ///
  /// `offsets` is the phrase's UTF-16 range in `text`. A span that would reach
  /// into one of the `claimed` spans is not widened.
  private static func removal(
    of phrase: Range<String.Index>, in text: String, at offsets: NSRange, after previousEnd: Int,
    avoiding claimed: [NSRange]
  ) -> (span: NSRange, replacement: String) {
    let plain = (span: offsets, replacement: joinsUnspaced(phrase, in: text) ? "" : " ")
    guard let mark = text[phrase.upperBound...].first, sentenceMarks.contains(mark) else { return plain }
    let before = text[..<phrase.lowerBound]
    let previous = before.last { !$0.isWhitespace }
    let widened: NSRange
    let replacement: String
    if let previous, !sentenceMarks.contains(previous), !strandedSeparators.contains(previous) {
      let gapStart = before.lastIndex { !$0.isWhitespace }.map { before.index(after: $0) } ?? text.startIndex
      let gapLength = text[gapStart..<phrase.lowerBound].utf16.count
      widened = NSRange(location: offsets.location - gapLength, length: offsets.length + gapLength)
      replacement = ""
    } else {
      let marksEnd = text[phrase.upperBound...].firstIndex { !sentenceMarks.contains($0) } ?? text.endIndex
      let marksLength = text[phrase.upperBound..<marksEnd].utf16.count
      widened = NSRange(location: offsets.location, length: offsets.length + marksLength)
      replacement = " "
    }
    guard widened.location >= previousEnd,
      !claimed.contains(where: { NSIntersectionRange($0, widened).length > 0 })
    else { return plain }
    return (widened, replacement)
  }

  /// Collapses the gaps removed phrases leave behind: empty brackets, repeated spaces, commas
  /// with nothing between them, and separators stranded at either end ("Call
  /// the caterer ,", "：整理报销", "اتصل بأمي ،", "मीटिंग ।", "رپورٹ بھیجیں ۔"). The
  /// Arabic comma and semicolon count as separators like the others, and the
  /// Devanagari danda and the Urdu full stop end the sentence a removed phrase
  /// stood in without a gap before it.
  /// Connecting words ("on", "by", "for") are consumed with the phrase they
  /// introduce, so a title's own words are never trimmed.
  private static func cleanTitle(_ text: String) -> String {
    // A removed phrase that stood alone in brackets leaves the pair with a gap
    // inside ("Call mom ( )"). A pair with nothing inside, as in "main()", was
    // typed that way and stays.
    var title = text.replacingOccurrences(
      of: #"[(（\[【]\s+[)）\]】]"#, with: "", options: .regularExpression)
    title = title.replacingOccurrences(of: #"\s*[,，](\s*[,，])+"#, with: ",", options: .regularExpression)
    title = title.replacingOccurrences(of: #"\s*،(\s*[،,，])+"#, with: "،", options: .regularExpression)
    title = title.replacingOccurrences(of: #"\s+([,，،।۔])"#, with: "$1", options: .regularExpression)
    title = title.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
    // Trim whole characters so a combining mark on punctuation keeps its base.
    func keep(_ character: Character) -> Bool {
      guard let base = character.unicodeScalars.first else { return false }
      return !CharacterSet.whitespacesAndNewlines.contains(base) && !strandedSeparators.contains(character)
    }
    guard let first = title.firstIndex(where: keep), let last = title.lastIndex(where: keep) else { return "" }
    return String(title[first...last])
  }
}
