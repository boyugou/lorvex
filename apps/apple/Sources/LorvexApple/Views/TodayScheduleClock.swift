import LorvexCore
import SwiftUI

extension EnvironmentValues {
  @Entry var todayScheduleClock: TodayScheduleClock?
}

/// The same leading edge for meetings, work and the current minute. Keep
/// the full spoken time on the row. Never split a localized range string.
struct TodayScheduleClock: View, Equatable {
  let width: CGFloat
  var span: CGFloat { width + LorvexDesign.Spacing.m }
  let first: String
  let last: String?
  let active: Bool
  let past: Bool

  init(_ row: LorvexTodayTimelineItem, width: CGFloat, active: Bool = false) {
    self.width = width
    self.active = active
    past = row.isPast
    guard let start = row.startMinutes else {
      first = TodayCalmCopy.allDay
      last = nil
      return
    }
    // The timeline already supplies "Until …" on a final day and a
    // complete offset-aware range when wall-clock times are ambiguous.
    first = row.timeLabel.isEmpty ? lorvexClockTimeLabel(minutes: start) : row.timeLabel
    if case .event(let event) = row.kind, row.eventPart != .whole || event.needsClockOffsets {
      last = nil
    } else {
      last = row.endMinutes.flatMap { $0 > start ? lorvexClockTimeLabel(minutes: $0) : nil }
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      Text(verbatim: first)
        .fontWeight(past ? .regular : .medium)
        .foregroundStyle(
          active
            ? AnyShapeStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.accent))
            : past ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
      if let last {
        Text(verbatim: last).foregroundStyle(.secondary)
      }
    }
    .font(LorvexDesign.Typography.secondaryText.monospacedDigit())
    .frame(width: width, alignment: .leading)
    .fixedSize(horizontal: false, vertical: true)
  }
}

struct ScheduleClockInset: ViewModifier {
  let clock: TodayScheduleClock?

  func body(content: Content) -> some View {
    if let clock {
      HStack(alignment: .top, spacing: LorvexDesign.Spacing.m) {
        clock
        content
      }
    } else {
      content
    }
  }
}
