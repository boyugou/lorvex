import LorvexCore
import SwiftUI

/// Tint identifies today. A filled disc identifies the date in focus,
/// with the same contrast in the month, the day strip and the week grid.
struct MobileCalendarDayNumber: View {
  let date: Date
  let calendar: Calendar
  let size: CGFloat
  let isToday: Bool
  let circled: Bool
  var dimmed = false
  var emphasized = false

  var body: some View {
    Text(LorvexDateFormatters.dayNumber(date, timeZone: calendar.timeZone))
      .font(
        LorvexDesign.Typography.secondaryText.weight(isToday || circled || emphasized ? .semibold : .regular)
          .monospacedDigit()
      )
      .foregroundStyle(ink)
      .lineLimit(1)
      .minimumScaleFactor(0.6)
      .frame(width: size, height: size)
      .background {
        if circled {
          Circle().fill(isToday ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .overlay { if isToday { Circle().fill(.black.opacity(0.22)) } }
        }
      }
  }

  private var ink: AnyShapeStyle {
    if circled { return isToday ? AnyShapeStyle(.white) : AnyShapeStyle(.background) }
    if isToday { return AnyShapeStyle(.tint) }
    return dimmed ? AnyShapeStyle(LorvexDesign.Palette.quietText) : AnyShapeStyle(.primary)
  }
}
