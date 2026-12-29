#if os(macOS)
  import SwiftUI

  private enum LorvexMonthPickerMetrics {
    static let cellSize: CGFloat = 32
    static let weeks = 6
  }

  /// A calendar page uses the same civil day for layout, labels, selection and bounds.
  /// History and journal keys travel at UTC midnight. Task drafts use local midnight.
  struct MonthPage {
    let calendar: Calendar
    let start: Date
    let bounds: ClosedRange<Date>?

    init(containing day: Date, calendar: Calendar, bounds: ClosedRange<Date>?) {
      self.calendar = calendar
      start = calendar.dateInterval(of: .month, for: day)?.start ?? calendar.startOfDay(for: day)
      self.bounds = bounds
    }

    func allows(_ day: Date) -> Bool {
      bounds?.contains(day) ?? true
    }

    func adjacent(_ delta: Int) -> Date? {
      guard let first = calendar.date(byAdding: .month, value: delta, to: start) else { return nil }
      if let bounds,
        (calendar.compare(first, to: bounds.lowerBound, toGranularity: .month) == .orderedAscending
          || first > bounds.upperBound)
      {
        return nil
      }
      return first
    }

    func days(inWeek week: Int) -> [Date] {
      let lead = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
      return (0..<7).compactMap { column in
        calendar.date(byAdding: .day, value: week * 7 + column - lead, to: start)
      }
    }
  }

  /// The value of a required date. The host decides where to reveal its calendar.
  public struct LorvexDayButton: View {
    let date: Date
    let timeZone: TimeZone
    let action: () -> Void
    @Environment(\.locale) private var locale
    @State private var hovering = false

    public init(date: Date, timeZone: TimeZone, action: @escaping () -> Void) {
      self.date = date
      self.timeZone = timeZone
      self.action = action
    }

    public var body: some View {
      Button(action: action) {
        HStack(spacing: LorvexDesign.Spacing.sm) {
          Image(systemName: "calendar").foregroundStyle(.secondary)
          Text(verbatim: LorvexDateFormatters.string(date, dateStyle: .medium, timeZone: timeZone, locale: locale))
            .font(LorvexDesign.Typography.primaryEmphasis)
            .monospacedDigit()
          Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(.secondary)
        }
        .padding(.horizontal, LorvexDesign.Spacing.s)
        .frame(minHeight: 28)
        .background(hovering ? LorvexDesign.Palette.hoverFill : .clear, in: Capsule())
        .contentShape(Capsule())
      }
      .buttonStyle(.plain)
      .onHover { hovering = $0 }
      .accessibilityLabel(LorvexDateFormatters.string(date, dateStyle: .full, timeZone: timeZone, locale: locale))
    }
  }

  public struct LorvexMonthPicker: View {
    let selection: Date?
    let today: Date
    let bounds: ClosedRange<Date>?
    let timeZone: TimeZone
    let onPick: (Date) -> Void
    @Environment(\.locale) private var locale
    @State private var month: Date?

    public init(
      selection: Date?, today: Date, timeZone: TimeZone, bounds: ClosedRange<Date>? = nil,
      onPick: @escaping (Date) -> Void
    ) {
      self.selection = selection
      self.today = today
      self.timeZone = timeZone
      self.bounds = bounds
      self.onPick = onPick
    }

    private var calendar: Calendar { LorvexDateFormatters.displayCalendar(timeZone: timeZone, locale: locale) }

    public var body: some View {
      let calendar = self.calendar
      let page = MonthPage(containing: month ?? selection ?? today, calendar: calendar, bounds: bounds)
      VStack(spacing: LorvexDesign.Spacing.xs) {
        header(page)
        Grid(horizontalSpacing: 2, verticalSpacing: 2) {
          GridRow {
            ForEach(weekdayInitials.indices, id: \.self) { index in
              Text(weekdayInitials[index])
                .font(LorvexDesign.Typography.tertiaryText)
                .foregroundStyle(.secondary)
                .frame(width: LorvexMonthPickerMetrics.cellSize)
                .accessibilityHidden(true)
            }
          }
          ForEach(0..<LorvexMonthPickerMetrics.weeks, id: \.self) { week in
            GridRow {
              ForEach(page.days(inWeek: week), id: \.self) { day in
                MonthDayCell(
                  day: day, timeZone: timeZone,
                  isSelected: selection.map { calendar.isDate($0, inSameDayAs: day) } ?? false,
                  isToday: calendar.isDate(day, inSameDayAs: today),
                  isInMonth: calendar.isDate(day, equalTo: page.start, toGranularity: .month)
                ) { onPick(day) }
                .disabled(!page.allows(day))
              }
            }
          }
        }
      }
      .onChange(of: selection) { month = nil }
    }

    private func header(_ page: MonthPage) -> some View {
      HStack(spacing: 0) {
        Text(
          verbatim: LorvexDateFormatters.string(
            page.start, template: "yMMMM", timeZone: timeZone, locale: locale, position: .leading)
        )
        .font(LorvexDesign.Typography.primaryEmphasis)
        .padding(.leading, LorvexDesign.Spacing.xs)
        .accessibilityAddTraits(.isHeader)
        Spacer(minLength: LorvexDesign.Spacing.s)
        LorvexIconButton(
          systemImage: "chevron.backward",
          label: String(
            localized: "task_detail.picker.previous_month_a11y", defaultValue: "Previous Month",
            table: "Localizable", bundle: CoreL10n.bundle),
          accessibilityIdentifier: "task.detail.calendar.previous"
        ) { month = page.adjacent(-1) }
        .disabled(page.adjacent(-1) == nil)
        LorvexIconButton(
          systemImage: "chevron.forward",
          label: String(
            localized: "task_detail.picker.following_month_a11y", defaultValue: "Following Month",
            table: "Localizable", bundle: CoreL10n.bundle),
          accessibilityIdentifier: "task.detail.calendar.next"
        ) { month = page.adjacent(1) }
        .disabled(page.adjacent(1) == nil)
      }
    }

    /// The very short weekday names, starting from the calendar's first weekday.
    private var weekdayInitials: [String] {
      let symbols = calendar.veryShortStandaloneWeekdaySymbols
      let first = calendar.firstWeekday - 1
      return Array(symbols[first...] + symbols[..<first])
    }

  }

  /// One day of ``LorvexMonthPicker``: its number in a circle that fills
  /// with the accent when chosen and faintly under the pointer.
  private struct MonthDayCell: View {
    let day: Date
    let timeZone: TimeZone
    @Environment(\.locale) private var locale
    @Environment(\.isEnabled) private var enabled
    let isSelected: Bool
    let isToday: Bool
    let isInMonth: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
      Button(action: action) {
        // The bare day number: `.dateTime.day()` reads "1日" in Chinese, which a
        // month grid never shows.
        Text(verbatim: LorvexDateFormatters.dayNumber(day, timeZone: timeZone, locale: locale))
          .font(
            LorvexDesign.Typography.secondaryText.monospacedDigit()
              .weight(isSelected || isToday ? .semibold : .regular)
          )
          .foregroundStyle(numberStyle)
          .frame(width: LorvexMonthPickerMetrics.cellSize, height: LorvexMonthPickerMetrics.cellSize)
          .background(Circle().fill(fillStyle))
          .contentShape(Circle())
      }
      .buttonStyle(.plain)
      .onHover { isHovering = $0 }
      .accessibilityLabel(LorvexDateFormatters.string(day, dateStyle: .full, timeZone: timeZone, locale: locale))
      .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var numberStyle: AnyShapeStyle {
      if !enabled { return AnyShapeStyle(.tertiary) }
      if isSelected { return AnyShapeStyle(.white) }
      if isToday { return AnyShapeStyle(LorvexDesign.Palette.accent) }
      return isInMonth ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary)
    }

    private var fillStyle: AnyShapeStyle {
      if isSelected { return AnyShapeStyle(LorvexDesign.Palette.accent) }
      return AnyShapeStyle(.quaternary.opacity(enabled && isHovering ? 1 : 0))
    }
  }
#endif
