import Foundation
import SwiftUI

/// How many tasks were finished on each of a review week's seven days, oldest
/// first, counted in the product's logical time zone.
public struct LorvexWeekShape: Equatable, Sendable {
  public struct Day: Equatable, Sendable, Identifiable {
    /// The logical day as `yyyy-MM-dd`.
    public let key: String
    public let finished: Int
    public var id: String { key }
  }

  public let days: [Day]

  /// The most finished on one day; 0 for a week with nothing finished.
  public var peak: Int { days.map(\.finished).max() ?? 0 }

  /// The seven days ending on `endKey`, each counting the `completedAt`
  /// timestamps (ISO 8601, with or without fractional seconds) that fall on
  /// it in `timeZone`. Timestamps outside the week or unreadable are ignored.
  public static func build(endKey: String, completedAt: [String], timeZone: TimeZone) -> LorvexWeekShape {
    let keys = (0..<7).reversed().compactMap { LorvexDateFormatters.ymdUTCAddingDays(endKey, days: -$0) }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    var counts: [String: Int] = [:]
    for stamp in completedAt {
      guard
        let instant = LorvexDateFormatters.iso8601Fractional.date(from: stamp)
          ?? LorvexDateFormatters.iso8601.date(from: stamp)
      else { continue }
      let parts = calendar.dateComponents([.year, .month, .day], from: instant)
      guard let year = parts.year, let month = parts.month, let day = parts.day else { continue }
      counts[String(format: "%04d-%02d-%02d", year, month, day), default: 0] += 1
    }
    return LorvexWeekShape(days: keys.map { Day(key: $0, finished: counts[$0] ?? 0) })
  }

  /// The seven daily counts from one database snapshot in the requested timezone.
  public static func load(endingOn endKey: String, timeZone: TimeZone, from core: any LorvexCoreServicing)
    async throws -> LorvexWeekShape
  {
    guard LorvexDateFormatters.ymdUTCAddingDays(endKey, days: -6) != nil else {
      return build(endKey: endKey, completedAt: [], timeZone: timeZone)
    }
    return try await core.loadWeekShape(endingOn: endKey, timeZone: timeZone)
  }
}

extension WeeklyReviewSnapshot {
  /// The dates belong to the visible review. A delayed count from a
  /// different week must never open a day outside the displayed range.
  public func navigationWeek(counts: LorvexWeekShape?) -> LorvexWeekShape? {
    let bounds = windowTitle.components(separatedBy: " - ")
    guard bounds.count == 2,
      LorvexDateFormatters.ymdUTCAddingDays(bounds[1], days: -6) == bounds[0]
    else { return counts }
    if let counts, counts.days.count == 7,
      counts.days.first?.key == bounds[0], counts.days.last?.key == bounds[1]
    {
      return counts
    }
    // With no positive count the strip only draws dates, never a row of
    // zeroes that could be mistaken for the result of the pending read.
    return LorvexWeekShape.build(endKey: bounds[1], completedAt: [], timeZone: .gmt)
  }
}

/// Compare like with like. A one-off score belongs on its journal entry,
/// not in a chart with six gaps. Review dates are logical days, not instants.
struct WeekRatings {
  let mood: [String: Int]
  let energy: [String: Int]

  init(week: LorvexWeekShape, journal: [DailyReviewEntry]) {
    let dates = Set(week.days.map(\.key))
    func series(_ key: KeyPath<DailyReviewEntry, Int?>) -> [String: Int] {
      var scores: [String: Int] = [:]
      for day in journal where dates.contains(day.date) {
        if let score = day[keyPath: key], (1...5).contains(score) { scores[day.date] = score }
      }
      return scores.count > 1 ? scores : [:]
    }
    mood = series(\.mood)
    energy = series(\.energyLevel)
  }

  func labels(for key: String) -> [String] {
    [mood[key].map(WeekJournalCopy.mood), energy[key].map(WeekJournalCopy.energy)].compactMap { $0 }
  }
}

/// Seven date buttons for the journal, with the completion distribution
/// when available. Entry markers are independent of task activity.
public struct LorvexWeekShapeStrip: View {
  public struct Words {
    /// "Finished each day".
    public var label: String
    /// "Monday, 2" from a full weekday name and that day's count.
    public var dayCount: (String, Int) -> String

    public init(label: String, dayCount: @escaping (String, Int) -> String) {
      self.label = label
      self.dayCount = dayCount
    }
  }

  private let shape: LorvexWeekShape
  private let words: Words
  private let today: String?
  private let journalDates: Set<String>
  private let ratings: WeekRatings
  private let daysLabel: String
  private let reserveBars: Bool
  private let openDay: ((String) -> Void)?
  @State private var hoveredDay: String?
  @State private var expanded = false
  @ScaledMetric(relativeTo: .body) private var dateDiameter: CGFloat = 28
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  @ScaledMetric(relativeTo: .footnote) private var barHeight: CGFloat = 28
  @ScaledMetric(relativeTo: .footnote) private var barWidth: CGFloat = 12
  #if os(macOS)
    @ScaledMetric(relativeTo: .footnote) private var maxStripWidth: CGFloat = 540
  #else
    /// As wide as the journal's cards under it.
    private let maxStripWidth = CGFloat.infinity
  #endif

  public init(
    shape: LorvexWeekShape, words: Words, today: String? = nil, journal: [DailyReviewEntry] = [],
    daysLabel: String? = nil, reserveBars: Bool = false, openDay: ((String) -> Void)? = nil
  ) {
    self.reserveBars = reserveBars
    self.today = today
    self.journalDates = Set(journal.map(\.date))
    self.ratings = WeekRatings(week: shape, journal: journal)
    self.daysLabel = daysLabel ?? words.label
    self.shape = shape
    self.words = words
    self.openDay = openDay
  }

  private var heading: String { shape.peak > 0 ? words.label : daysLabel }
  private var entry: String {
    String(localized: "review.week.entry", defaultValue: "Journal entry", bundle: CoreL10n.bundle)
  }

  private var dot: some View {
    Circle().fill(LorvexDesign.Palette.accent)
      .frame(width: LorvexDesign.Spacing.sm, height: LorvexDesign.Spacing.sm)
  }

  private var legend: some View {
    HStack(spacing: LorvexDesign.Spacing.sm) {
      dot
      Text(entry).font(LorvexDesign.Typography.tertiaryText).foregroundStyle(LorvexDesign.Palette.taskMetadata)
        .fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityHidden(true)
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      if dynamicTypeSize.isAccessibilitySize, openDay != nil {
        // Seven full-size rows would push the journal several screens down.
        Button {
          expanded.toggle()
        } label: {
          HStack(spacing: LorvexDesign.Spacing.s) {
            Text(heading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            LorvexDisclosureChevron(isExpanded: expanded)
          }
          .font(LorvexDesign.Typography.primaryEmphasis)
          .multilineTextAlignment(.leading)
          .frame(minHeight: 44)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.tint)
        .accessibilityIdentifier("review.week.disclose")
        .lorvexFoldState(isExpanded: expanded)
        if expanded {
          if !journalDates.isEmpty { legend }
          dates
        }
      } else {
        if reserveBars || shape.peak > 0 || !journalDates.isEmpty {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: LorvexDesign.Spacing.s) {
              LorvexPageLabel(heading).fixedSize()
              Spacer(minLength: 0)
              if !journalDates.isEmpty { legend.fixedSize() }
            }
            VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
              LorvexPageLabel(heading)
              if !journalDates.isEmpty { legend }
            }
          }
          .accessibilityHidden(true)
        }
        dates
      }
    }
    .frame(maxWidth: maxStripWidth, alignment: .leading)
    .accessibilityElement(children: openDay == nil ? .ignore : .contain)
    .accessibilityLabel(openDay == nil ? accessibilityText : heading)
    .accessibilityIdentifier("review.week.shape")
  }

  private var dates: some View {
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: LorvexDesign.Spacing.s))
      : AnyLayout(HStackLayout(alignment: .bottom, spacing: 0))
    return layout {
      ForEach(shape.days) { day in
        if let openDay {
          let date = lorvexDayLine(logicalDay: day.key, position: .leading)
          let label = shape.peak > 0 ? words.dayCount(date, day.finished) : date
          let hasEntry = journalDates.contains(day.key)
          let details = ((hasEntry ? [entry] : []) + ratings.labels(for: day.key)).joined(separator: " · ")
          Button {
            openDay(day.key)
          } label: {
            dayMark(day)
              .background(
                hoveredDay == day.key ? LorvexDesign.Palette.hoverFill : .clear,
                in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s)
              )
              .contentShape(Rectangle())
          }
          .buttonStyle(LorvexTileButtonStyle())
          .accessibilityLabel(label)
          .accessibilityValue(details)
          .accessibilityIdentifier("review.week.shape.\(day.key)")
          .help(details.isEmpty ? label : [label, details].joined(separator: " · "))
          #if os(macOS) || os(iOS)
            .onHover { inside in
              if inside { hoveredDay = day.key } else if hoveredDay == day.key { hoveredDay = nil }
            }
          #endif
        } else {
          dayMark(day)
        }
      }
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder
  private func dayMark(_ day: LorvexWeekShape.Day) -> some View {
    if dynamicTypeSize.isAccessibilitySize {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          if journalDates.contains(day.key) { dot }
          Text(lorvexShortDayLine(logicalDay: day.key, position: .leading))
            .foregroundStyle(openDay == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint))
            .fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
          if shape.peak > 0 {
            Text(day.finished, format: .number).monospacedDigit()
          }
        }
        .font(LorvexDesign.Typography.secondaryText)
        if shape.peak > 0 {
          GeometryReader { bounds in
            ZStack(alignment: .leading) {
              Capsule().fill(.quaternary)
              Capsule().fill(LorvexDesign.Palette.done)
                .frame(width: bounds.size.width * CGFloat(day.finished) / CGFloat(shape.peak))
            }
          }
          .frame(height: LorvexDesign.Spacing.xs)
        }
        ForEach(ratings.labels(for: day.key), id: \.self) { label in
          Text(label)
            .font(LorvexDesign.Typography.secondaryText)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .padding(.vertical, LorvexDesign.Spacing.xs)
      .frame(minHeight: 44)
    } else {
      column(day)
    }
  }

  @ViewBuilder
  private func mark(_ kind: LorvexRatingScale.Illustration, _ series: [String: Int], _ key: String) -> some View {
    if !series.isEmpty {
      // Missing answers keep the row aligned. A dash above the date already
      // means zero completed tasks, which is different from a skipped rating.
      let size: CGFloat = 24
      if let score = series[key] {
        LorvexRatingMark(kind: kind, level: score, selected: true, size: size)
      } else {
        Color.clear.frame(width: size, height: size)
      }
    }
  }

  private func column(_ day: LorvexWeekShape.Day) -> some View {
    let isToday = day.key == today
    return VStack(spacing: LorvexDesign.Spacing.xxs) {
      Spacer(minLength: 0)
      // A late activity read should not move a date under a finger.
      // Reserve the tallest mark but avoid rendering a zero as a count.
      if reserveBars || shape.peak > 0 {
        VStack(spacing: LorvexDesign.Spacing.xxs) {
          Text(day.finished, format: .number)
            .font(LorvexDesign.Typography.tertiaryText)
            .foregroundStyle(LorvexDesign.Palette.taskMetadata)
            .monospacedDigit()
            .lineLimit(1)
            .opacity(day.finished > 0 ? 1 : 0)
          Capsule()
            .fill(day.finished > 0 ? AnyShapeStyle(LorvexDesign.Palette.done) : AnyShapeStyle(.quaternary))
            .frame(width: barWidth, height: shape.peak > 0 ? height(day.finished) : barHeight)
        }
        .opacity(shape.peak > 0 ? 1 : 0)
        .frame(minHeight: barHeight, alignment: .bottom)
        .padding(.bottom, LorvexDesign.Spacing.xs)
      }
      ViewThatFits(in: .horizontal) {
        Text(Self.weekday(day.key, style: .abbreviated)).fixedSize()
        Text(Self.weekday(day.key, style: .narrow)).fixedSize()
      }
      .font(LorvexDesign.Typography.tertiaryText)
      .foregroundStyle(LorvexDesign.Palette.taskMetadata)
      Text(Self.dayNumber(day.key))
        .font(LorvexDesign.Typography.primaryEmphasis)
        .monospacedDigit()
        .frame(height: dateDiameter)
        .foregroundStyle(isToday ? LorvexDesign.Palette.textTint(LorvexDesign.Palette.accent) : .primary)
        .background {
          if isToday {
            Circle().fill(LorvexDesign.Palette.accent.opacity(0.14))
              .frame(width: dateDiameter, height: dateDiameter)
          }
        }
      dot.opacity(journalDates.contains(day.key) ? 1 : 0)
        .padding(.vertical, LorvexDesign.Spacing.xxs)
      if !ratings.mood.isEmpty || !ratings.energy.isEmpty {
        VStack(spacing: 0) {
          mark(.mood, ratings.mood, day.key)
          mark(.energy, ratings.energy, day.key)
        }
        .padding(.top, LorvexDesign.Spacing.xxs)
      }
    }
    .padding(.vertical, LorvexDesign.Spacing.xs)
    .frame(minHeight: 44)
    .frame(minWidth: 0, maxWidth: .infinity)
  }

  private static func dayNumber(_ key: String) -> String {
    guard let date = LorvexDateFormatters.ymdUTC.date(from: key) else { return "" }
    var calendar = Calendar.autoupdatingCurrent
    calendar.timeZone = .gmt
    return calendar.component(.day, from: date).formatted(.number)
  }

  private var accessibilityText: String {
    let days = shape.days.map { day in
      let count = words.dayCount(Self.weekday(day.key, style: .wide), day.finished)
      return ([count] + ratings.labels(for: day.key)).joined(separator: " · ")
    }
    return "\(words.label): \(days.formatted(.list(type: .and, width: .narrow)))"
  }

  private func height(_ finished: Int) -> CGFloat {
    guard finished > 0, shape.peak > 0 else { return 3 }
    return max(6, barHeight * CGFloat(finished) / CGFloat(shape.peak))
  }

  /// A day key's weekday in the current locale ("M" / "Monday", "一" / "星期一").
  private static func weekday(_ key: String, style: Date.FormatStyle.Symbol.Weekday) -> String {
    guard let date = LorvexDateFormatters.ymdUTC.date(from: key) else { return "" }
    var format = Date.FormatStyle().weekday(style)
    format.timeZone = TimeZone(identifier: "UTC") ?? .gmt
    return date.formatted(format)
  }
}
