import LorvexCore
import SwiftUI

/// The entries behind +N. Keep the date visible when a busy day needs scrolling.
struct CalendarAllDayOverflow: View {
  let date: String
  let events: [CalendarTimelineEvent]
  let tasks: [LorvexTask]
  let selectEvent: (CalendarTimelineEvent) -> Void
  let openTask: (LorvexTask) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.sm) {
      HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
        Text(
          LocalizedStringResource(
            "calendar.all_day.overflow.title", defaultValue: "All-day", table: "Localizable",
            bundle: LorvexL10n.bundle)
        )
        .font(LorvexDesign.Typography.primaryEmphasis)
        .layoutPriority(1)
        Spacer(minLength: 0)
        Text(date)
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.trailing)
      }
      .padding(.horizontal, LorvexDesign.Spacing.sm)
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isHeader)
      Divider()
      LorvexScrollView { rows }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 300)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(LorvexDesign.Spacing.s)
    .padding(.top, LorvexDesign.Spacing.xs)
    .frame(width: 300, alignment: .leading)
  }

  private var rows: some View {
    LazyVStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
      ForEach(events) { event in
        row(event.title, symbol: "calendar", color: LorvexDesign.Palette.eventTint(event.color)) {
          selectEvent(event)
        }
        .accessibilityLabel(calendarPillAccessibilityLabel(event))
      }
      ForEach(tasks) { task in
        let done = task.status == .completed
        row(
          task.title, symbol: done ? "checkmark.circle.fill" : "checklist", color: .secondary,
          done: done
        ) {
          openTask(task)
        }
        .accessibilityLabel(calendarAllDayTaskAccessibilityLabel(task.title))
        .accessibilityValue(
          done
            ? String(
              localized: "today.list.done", defaultValue: "Done", table: "Localizable",
              bundle: LorvexL10n.bundle) : "")
      }
    }
  }

  private func row(
    _ title: String, symbol: String, color: Color, done: Bool = false, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
        Image(systemName: symbol)
          .foregroundStyle(color)
          .frame(width: 16)
          .accessibilityHidden(true)
        Text(title)
          .font(LorvexDesign.Typography.primaryText)
          .strikethrough(done)
          .foregroundStyle(done ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
          .multilineTextAlignment(.leading)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(LorvexDesign.Spacing.sm)
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .calendarPointingHandCursor()
  }
}

/// A count opens a list. Keep the day-wide hit area, but reserve filled
/// rectangles for things actually occupying time on the calendar.
struct CalendarOverflowLabel: View {
  let count: Int
  @State private var hovered = false

  var body: some View {
    let number = Text(verbatim: "+" + count.formatted(.number.locale(LorvexClockFormat.displayLocale)))
    ViewThatFits(in: .horizontal) {
      HStack(spacing: LorvexDesign.Spacing.xxs) {
        number
        Image(systemName: "chevron.down").imageScale(.small).accessibilityHidden(true)
      }.fixedSize()
      number.lineLimit(1)
    }
    .font(LorvexDesign.Typography.tertiaryText.weight(.semibold))
    .foregroundStyle(hovered ? LorvexDesign.Palette.accent : LorvexDesign.Palette.taskMetadata)
    .padding(.horizontal, LorvexDesign.Spacing.xs)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      hovered ? LorvexDesign.Palette.hoverFill : .clear, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s)
    )
    .contentShape(Rectangle())
    .onHover { hovered = $0 }
  }
}
