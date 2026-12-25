import LorvexCore
import SwiftUI

/// One target across the whole day column. Its vertical edges still line up
/// with the occupied time, including when another meeting abuts the group.
struct MobileCalendarWeekOverlapButton: View {
  let group: MobileCalendarWeekOverlap
  let calendar: Calendar
  let width: CGFloat
  let hourHeight: CGFloat
  let open: (MobileCalendarWeekOverlap) -> Void
  @ScaledMetric(relativeTo: .caption2) private var lineHeight: CGFloat = 14

  var body: some View {
    let y = CGFloat(group.start) / 60 * hourHeight
    let height = CGFloat(group.drawnEnd - group.start) / 60 * hourHeight
    let padding = group.hitPadding(hourHeight: hourHeight)
    let tint = LorvexDesign.Palette.accent
    let inset = LorvexDesign.Spacing.xs
    let titleHeight = lineHeight * 3 + inset
    let room = max(0, Int((height - lineHeight - inset * 2) / titleHeight))
    let count = Text(group.entries.count, format: .number).monospacedDigit()
    Button {
      open(group)
    } label: {
      VStack(alignment: .leading, spacing: inset) {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: inset) {
            Image(systemName: "rectangle.stack")
            count
          }
          .fixedSize()
          count
        }
        .font(LorvexDesign.CalendarMetrics.compactBlockText.weight(.bold))
        .foregroundStyle(tint.mix(with: .primary, by: 0.38))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.vertical, min(inset, max(0, (height - lineHeight) / 2)))
        .frame(maxWidth: .infinity)
        .background(tint.opacity(0.09))
        ForEach(group.entries.prefix(room)) { entry in
          LorvexCalendarCompactBlockTitle(entry.title, width: width - 2 - inset * 2, inStack: true)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, inset)
        }
      }
      .lorvexCalendarScrollingLabel(
        blockHeight: height, topMargin: LorvexCalendarHourScale.topClearance(hourHeight: hourHeight)
      )
      .frame(width: max(1, width - 2), height: height, alignment: .topLeading)
      .clipShape(RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
      .lorvexOpaqueTintBackground(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
      .overlay {
        RoundedRectangle(cornerRadius: LorvexDesign.Radius.s)
          .strokeBorder(tint.opacity(0.32), lineWidth: 1)
      }
      .frame(width: width, height: height, alignment: .leading)
      .padding(.top, padding.top)
      .padding(.bottom, padding.bottom)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .alignmentGuide(.top) { _ in padding.top - y }
    .zIndex(1)
    .accessibilityLabel(group.label(calendar: calendar))
    .accessibilitySortPriority(MobileCalendarDayColumn.accessibilitySortPriority(startMin: group.start))
    .accessibilityIdentifier("mobileCalendar.overlap.\(group.id)")
  }
}
