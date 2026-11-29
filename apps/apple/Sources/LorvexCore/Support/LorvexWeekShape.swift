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

/// A review week's shape as seven short bars, one per day oldest first, each
/// as tall as the day's finished count against the week's busiest day, with
/// the count above a bar that has one and a day label under
/// every bar. A day with nothing finished keeps a faint stub, so the week
/// still reads as seven days. The seven columns share the width the strip is
/// given, up to a text-scaled maximum, so on a phone it spans the page's
/// content width and in a wide column it stays a compact strip at the leading
/// edge. Interactive columns open their day and announce the date and count.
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
  private let openDay: ((String) -> Void)?
  @State private var hoveredDay: String?
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  @ScaledMetric(relativeTo: .footnote) private var barHeight: CGFloat = 36
  @ScaledMetric(relativeTo: .footnote) private var barWidth: CGFloat = 12
  @ScaledMetric(relativeTo: .footnote) private var maxStripWidth: CGFloat = 360

  public init(shape: LorvexWeekShape, words: Words, openDay: ((String) -> Void)? = nil) {
    self.shape = shape
    self.words = words
    self.openDay = openDay
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      LorvexPageLabel(words.label).accessibilityHidden(true)
      let layout = dynamicTypeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: LorvexDesign.Spacing.s))
        : AnyLayout(HStackLayout(alignment: .bottom, spacing: 0))
      layout {
        ForEach(shape.days) { day in
          if let openDay {
            let label = words.dayCount(lorvexDayLine(logicalDay: day.key, position: .leading), day.finished)
            Button { openDay(day.key) } label: {
              dayMark(day)
                .background(hoveredDay == day.key ? LorvexDesign.Palette.hoverFill : .clear,
                  in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
                .contentShape(Rectangle())
            }
            .buttonStyle(LorvexTileButtonStyle())
            .accessibilityLabel(label)
            .accessibilityIdentifier("review.week.shape.\(day.key)")
            .help(label)
            #if os(macOS) || os(iOS)
              .onHover { inside in
                if inside { hoveredDay = day.key }
                else if hoveredDay == day.key { hoveredDay = nil }
              }
            #endif
          } else {
            dayMark(day)
          }
        }
      }
      .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: maxStripWidth, alignment: .leading)
    .accessibilityElement(children: openDay == nil ? .ignore : .contain)
    .accessibilityLabel(openDay == nil ? accessibilityText : words.label)
    .accessibilityIdentifier("review.week.shape")
  }

  @ViewBuilder
  private func dayMark(_ day: LorvexWeekShape.Day) -> some View {
    if dynamicTypeSize.isAccessibilitySize {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          Text(lorvexShortDayLine(logicalDay: day.key, position: .leading))
            .foregroundStyle(openDay == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint))
          Spacer(minLength: 0)
          Text(day.finished, format: .number).monospacedDigit()
        }
        .font(LorvexDesign.Typography.secondaryText)
        GeometryReader { bounds in
          ZStack(alignment: .leading) {
            Capsule().fill(.quaternary)
            Capsule().fill(LorvexDesign.Palette.done)
              .frame(width: bounds.size.width * CGFloat(day.finished) / CGFloat(max(1, shape.peak)))
          }
        }
        .frame(height: LorvexDesign.Spacing.xs)
      }
      .padding(.vertical, LorvexDesign.Spacing.xs)
      .frame(minHeight: 44)
    } else {
      column(day)
    }
  }

  private func column(_ day: LorvexWeekShape.Day) -> some View {
    VStack(spacing: LorvexDesign.Spacing.xs) {
      Spacer(minLength: 0)
      Text(day.finished > 0 ? "\(day.finished)" : " ")
        .font(LorvexDesign.Typography.tertiaryText)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .fixedSize()
      Capsule()
        .fill(day.finished > 0 ? AnyShapeStyle(LorvexDesign.Palette.done.opacity(0.8)) : AnyShapeStyle(.quaternary))
        .frame(width: barWidth, height: height(day.finished))
      ViewThatFits(in: .horizontal) {
        Text(Self.weekday(day.key, style: .abbreviated)).fixedSize()
        Text(Self.weekday(day.key, style: .narrow)).fixedSize()
      }
      .font(LorvexDesign.Typography.tertiaryText)
      .foregroundStyle(openDay == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
    }
    .padding(.vertical, LorvexDesign.Spacing.xxs)
    .frame(minWidth: 0, maxWidth: .infinity)
  }

  private var accessibilityText: String {
    let days = shape.days.map { words.dayCount(Self.weekday($0.key, style: .wide), $0.finished) }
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
