import SwiftUI

#if os(iOS) || os(macOS)
  /// Position the live time independently of the selectable blocks. The dot
  /// stays on the exact minute even where the label needs room at midnight.
  struct CalendarClockPosition {
    let center: CGFloat
    let pitch: CGFloat
    let labelHeight: CGFloat

    init?(minutes: Int?, hourHeight: CGFloat, labelHeight: CGFloat) {
      guard let minutes, (0..<1440).contains(minutes), hourHeight > 0 else { return nil }
      pitch = hourHeight
      self.labelHeight = labelHeight
      let y = CGFloat(minutes) / 60 * hourHeight
      center = min(max(labelHeight / 2, y), hourHeight * 24 - labelHeight / 2)
    }

    func covers(hour: Int) -> Bool {
      let labelCenter = max(labelHeight / 2, CGFloat(hour) * pitch)
      return abs(center - labelCenter) < labelHeight + LorvexDesign.Spacing.xxs
    }
  }

  public enum LorvexCalendarHourAnchor: Hashable {
    case hour(Int)
  }

  /// Only the scale observes time here. A minute change must never re-pack
  /// the columns or replace the scroll anchor.
  public struct LorvexCalendarHourScale: View {
    /// Keep the preceding quarter-hour visible when landing on an hour.
    /// Common :45 starts and the label on the rule both clear the divider.
    public static func topClearance(hourHeight: CGFloat) -> CGFloat {
      hourHeight / 4
    }

    private let labels: [String]
    private let width: CGFloat
    private let inset: CGFloat
    private let hourHeight: CGFloat
    private let clock: LorvexProductDayClock?
    private let anchorHour: Int?
    @ScaledMetric(relativeTo: .footnote) private var labelHeight: CGFloat = 18

    public init(
      labels: [String], width: CGFloat, inset: CGFloat, hourHeight: CGFloat,
      clock: LorvexProductDayClock?, anchorHour: Int? = nil
    ) {
      self.labels = labels
      self.width = width
      self.inset = inset
      self.hourHeight = hourHeight
      self.clock = clock
      self.anchorHour = anchorHour
    }

    public var body: some View {
      if let clock {
        TimelineView(.everyMinute) { context in
          scale(minutes: clock.nowMinutes(at: context.date))
        }
      } else {
        scale(minutes: nil)
      }
    }

    private func scale(minutes: Int?) -> some View {
      let mark = CalendarClockPosition(minutes: minutes, hourHeight: hourHeight, labelHeight: labelHeight)
      return VStack(spacing: 0) {
        ForEach(labels.indices, id: \.self) { hour in
          let row = Text(verbatim: labels[hour])
            .font(LorvexDesign.Typography.tertiaryText)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .opacity(mark?.covers(hour: hour) == true ? 0 : 1)
            .frame(width: width - inset, height: labelHeight, alignment: .trailing)
            .offset(y: hour == 0 ? 0 : -labelHeight / 2)
            .frame(height: hourHeight, alignment: .top)
          if hour == anchorHour {
            row.id(LorvexCalendarHourAnchor.hour(hour))
          } else {
            row
          }
        }
      }
      .frame(width: width)
      .overlay(alignment: .top) {
        if let mark, let minutes {
          Text(verbatim: Self.shortTime(minutes: minutes))
            .font(LorvexDesign.Typography.tertiaryText.monospacedDigit().weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(LorvexDesign.Palette.nowIndicator.mix(with: .primary, by: 0.32))
            .frame(width: width - inset, height: labelHeight)
            .background(LorvexDesign.Palette.nowIndicator.opacity(0.1), in: Capsule())
            .offset(y: mark.center - labelHeight / 2)
            .accessibilityHidden(true)
        }
      }
    }

    /// The surrounding hours supply the day period. Keep the local digits,
    /// separator and chosen clock in the space of the regular labels.
    static func shortTime(minutes: Int, locale: Locale = LorvexClockFormat.displayLocale) -> String {
      var style = Date.FormatStyle.dateTime.hour(.defaultDigits(amPM: .omitted)).minute(.twoDigits).locale(locale)
      style.timeZone = .gmt
      return style.format(clockReferenceDate(minutes))
    }
  }
#endif
