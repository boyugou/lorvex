import LorvexCore
import SwiftUI

/// Day cells leave slots for a single continuous event. The event owns
/// clicks and the menu. Drops still belong to the date under the pointer.
struct CalendarBandOverlay<Target: View>: View {
  let layout: CalendarAllDayBands
  let dayKeys: [String]
  let rowHeight: CGFloat
  let inset: CGFloat
  let select: (CalendarTimelineEvent) -> Void
  let edit: (CalendarTimelineEvent) -> Void
  let delete: (CalendarTimelineEvent) -> Void
  @ViewBuilder let target: (Int) -> Target
  @Environment(\.calendar) private var calendar

  var body: some View {
    if !layout.bands.isEmpty {
      GeometryReader { proxy in
        let width = proxy.size.width / CGFloat(dayKeys.count)
        ForEach(layout.bands) { band in
          let columns = band.span.columns
          eventButton(band)
            .frame(width: width * CGFloat(columns.count), height: rowHeight)
            .padding(.leading, width * CGFloat(columns.lowerBound))
            .padding(.top, CGFloat(band.row) * (rowHeight + LorvexDesign.Spacing.xxs))
        }
      }
    }
  }

  private func eventButton(_ band: CalendarAllDayBands.Band) -> some View {
    let event = band.span.event
    let columns = band.span.columns
    let dates = band.rangeLabel(timeZone: calendar.timeZone)
    let color = LorvexDesign.Palette.eventTint(event.color)
    let continues = event.startDate < dayKeys[columns.lowerBound]
    return Button {
      select(event)
    } label: {
      HStack(spacing: LorvexDesign.Spacing.xs) {
        if continues { continuation("chevron.backward") }
        Text(verbatim: event.title)
          .font(LorvexDesign.Typography.tertiaryText.weight(.medium))
          .lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .leading)
        if event.lastOccupiedDay > dayKeys[columns.upperBound - 1] { continuation("chevron.forward") }
      }
      .padding(.horizontal, LorvexDesign.Spacing.sm)
      .frame(height: rowHeight)
      .background(color.opacity(0.18), in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
      .background(.background, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
      .overlay(alignment: .leading) {
        if !continues { Capsule().fill(color).frame(width: 2) }
      }
      .padding(.horizontal, inset)
      .overlay {
        HStack(spacing: 0) {
          ForEach(columns, id: \.self) { index in target(index) }
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .calendarPointingHandCursor()
    .lorvexDeleteKey { delete(event) }
    .accessibilityLabel([calendarPillAccessibilityLabel(event), dates].joined(separator: ", "))
    .help([event.title, dates].joined(separator: " · "))
    .contextMenu {
      CalendarEventContextMenu(event: event, select: select, edit: edit, requestDelete: delete)
    }
  }

  private func continuation(_ symbol: String) -> some View {
    Image(systemName: symbol)
      .font(LorvexDesign.Typography.tertiaryText.weight(.semibold))
      .imageScale(.small)
      .foregroundStyle(.secondary)
      .accessibilityHidden(true)
  }
}
