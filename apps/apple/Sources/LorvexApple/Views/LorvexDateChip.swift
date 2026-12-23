import LorvexCore
import SwiftUI

/// A date control with the texture of a peer task manager, replacing the
/// stock compact `DatePicker` (stepper field + dated popup): the value reads
/// as a calendar chip, and clicking it opens a popover with quick actions
/// (Today / Tomorrow / Next Week), a custom ``LorvexMiniMonth`` grid, an
/// optional time row, and — when a value is set and the field is clearable — a
/// Clear action. `nil` renders the placeholder as a ghost chip, so set/unset
/// needs no separate checkbox.
struct LorvexDateChip: View {
  @Environment(\.timeZone) private var timeZone

  /// Current value; `nil` renders the placeholder chip.
  let date: Date?
  /// Chip label while no date is set, e.g. "Set Date".
  let placeholder: String
  /// Overrides the chip's text while keeping the day-picker popover. Used by the
  /// week navigator to display a range (e.g. "Jun 14 – Jun 20") on the same chip
  /// that picks a single day — picking any day jumps to the week containing it.
  var displayTextOverride: String? = nil
  /// Detail fields use a capsule. The period navigator chooses between the
  /// range button and the icon for the available toolbar width.
  var style: Style = .chip
  /// Include the time-of-day field in the popover's picker (reminders).
  var includesTime = false
  /// Earliest selectable instant (reminders refuse the past).
  var minDate: Date? = nil
  /// A journal offers past periods relative to its logical today.
  var history: ReviewDateHistory? = nil
  /// What the date is ("Start date"), when the chip sits beside another chip
  /// and VoiceOver needs the name before the date; nil reads the date alone.
  var accessibilityName: String? = nil
  /// Nil hides the Clear action (the field is required once set).
  var onClear: (() -> Void)? = nil
  let onSet: (Date) -> Void

  @State private var isPresented = false

  enum Style {
    case chip
    case toolbarRange
    case toolbarCompact
  }

  var body: some View {
    Group {
      switch style {
      case .chip:
        chipButton.buttonStyle(.plain)
      case .toolbarCompact:
        Button {
          isPresented = true
        } label: {
          Image(systemName: "calendar")
        }
        .buttonStyle(WorkspaceToolbarButtonStyle())
        .help(chipTitle)
      case .toolbarRange:
        Button {
          isPresented = true
        } label: {
          HStack(spacing: LorvexDesign.Spacing.xs) {
            Text(chipTitle)
              .font(LorvexDesign.Typography.primaryEmphasis)
              .foregroundStyle(.primary)
              .lineLimit(1)
              .truncationMode(.middle)
            Image(systemName: "chevron.down")
              .font(LorvexDesign.Typography.tertiaryText)
              .imageScale(.small)
              .fixedSize()
              .accessibilityHidden(true)
          }
        }
        .buttonStyle(WorkspaceToolbarButtonStyle())
        .help(chipTitle)
      }
    }
    .accessibilityLabel(accessibilityName ?? chipTitle)
    .accessibilityValue(accessibilityName == nil ? "" : chipTitle)
    .accessibilityAddTraits(.isButton)
    .accessibilityIdentifier("lorvex.dateChip")
    .popover(isPresented: $isPresented, arrowEdge: .bottom) {
      LorvexDateChipPopover(
        date: date,
        includesTime: includesTime,
        minDate: minDate,
        history: history,
        onClear: onClear.map { clear in
          {
            clear()
            isPresented = false
          }
        },
        onSet: { value in
          onSet(value)
          // Picking a calendar day is a complete answer; a time edit usually
          // continues (date first, then the clock), so keep that one open.
          if !includesTime { isPresented = false }
        }
      )
      .environment(\.timeZone, timeZone)
    }
  }

  private var chipButton: some View {
    Button {
      isPresented = true
    } label: {
      HStack(spacing: LorvexDesign.Spacing.xs) {
        Image(systemName: includesTime ? "bell" : "calendar")
          .symbolRenderingMode(.hierarchical)
          .foregroundStyle(date == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
          .accessibilityHidden(true)
        Text(chipTitle)
          .font(LorvexDesign.Typography.primaryText)
          .lineLimit(1)
          .foregroundStyle(date == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
      }
      .padding(.horizontal, LorvexDesign.Spacing.s)
      .padding(.vertical, LorvexDesign.Spacing.xs)
      .background(.quaternary.opacity(date == nil ? 0.35 : 0.55), in: Capsule())
      .contentShape(Capsule())
    }
  }

  private var chipTitle: String {
    if let displayTextOverride { return displayTextOverride }
    guard let date else { return placeholder }
    return includesTime
      ? LorvexDateFormatters.dayAndClockTime(date, timeZone: timeZone)
      : LorvexDateFormatters.string(date, dateStyle: .medium, timeZone: timeZone)
  }
}

struct LorvexDateChipPopover: View {
  @Environment(\.locale) private var locale
  @Environment(\.timeZone) private var timeZone

  let date: Date?
  let includesTime: Bool
  let minDate: Date?
  let history: ReviewDateHistory?
  var referenceDay: Date? = nil
  let onClear: (() -> Void)?
  let onSet: (Date) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      if let history {
        ViewThatFits(in: .horizontal) {
          HStack { historyButtons(history) }
          VStack(alignment: .leading) { historyButtons(history) }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
      } else {
        HStack(spacing: LorvexDesign.Spacing.xs) {
          quickAction(
            String(
              localized: "date_chip.today", defaultValue: "Today", table: "Localizable", bundle: LorvexL10n.bundle),
            dayOffset: 0)
          quickAction(
            String(
              localized: "date_chip.tomorrow", defaultValue: "Tomorrow", table: "Localizable", bundle: LorvexL10n.bundle
            ),
            dayOffset: 1)
          quickAction(
            String(
              localized: "date_chip.next_week", defaultValue: "Next Week", table: "Localizable",
              bundle: LorvexL10n.bundle),
            dayOffset: 7)
        }
      }

      LorvexMiniMonth(
        selectedDay: date ?? defaultSelection,
        minDate: minDate,
        history: history, referenceDay: referenceDay
      ) { day in
        onSet(combine(day: day))
      }

      if includesTime {
        Divider()
        HStack {
          Label(
            String(localized: "date_chip.time", defaultValue: "Time", table: "Localizable", bundle: LorvexL10n.bundle),
            systemImage: "clock"
          )
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
          Spacer()
          LorvexTimeChip(
            date: date ?? defaultSelection,
            onSet: { onSet(max($0, minDate ?? .distantPast)) }
          )
          .environment(\.timeZone, timeZone)
        }
        .accessibilityIdentifier("lorvex.dateChip.time")
      }

      if let onClear, date != nil {
        Divider()
        Button(role: .destructive, action: onClear) {
          Label(
            String(
              localized: "date_chip.clear", defaultValue: "Clear Date", table: "Localizable", bundle: LorvexL10n.bundle),
            systemImage: "xmark.circle"
          )
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .accessibilityIdentifier("lorvex.dateChip.clear")
      }
    }
    .padding(LorvexDesign.Spacing.m)
    .frame(width: 268)
  }

  @ViewBuilder
  private func historyButtons(_ history: ReviewDateHistory) -> some View {
    Button(ReviewDateHistory.currentLabel) { onSet(history.through) }
    if let previous = history.previousDate {
      Button(history.previousLabel(locale: locale)) { onSet(previous) }
    }
  }

  private var defaultSelection: Date {
    if let minDate, minDate > Date() { return minDate }
    return referenceDay ?? Date()
  }

  /// Fold a chosen calendar day into the value to commit: a date-only field
  /// takes the day verbatim; a timed field keeps the existing (or default)
  /// time-of-day and clamps to `minDate`.
  private func combine(day: Date) -> Date {
    let calendar = LorvexDateFormatters.gregorianCalendar(timeZone: timeZone)
    guard includesTime else { return day }
    let reference = date ?? defaultSelection
    let time = calendar.dateComponents([.hour, .minute], from: reference)
    let combined =
      calendar.date(
        bySettingHour: time.hour ?? 9, minute: time.minute ?? 0, second: 0, of: day) ?? day
    return max(combined, minDate ?? .distantPast)
  }

  private func quickAction(_ title: String, dayOffset: Int) -> some View {
    Button(title) {
      let calendar = LorvexDateFormatters.gregorianCalendar(timeZone: timeZone)
      let day =
        calendar.date(
          byAdding: .day, value: dayOffset, to: calendar.startOfDay(for: referenceDay ?? Date())) ?? Date()
      onSet(combine(day: day))
    }
    .buttonStyle(.bordered)
    .controlSize(.small)
  }
}

/// A compact, custom month grid in the spirit of Apple Calendar's mini-month —
/// quiet weekday header, muted out-of-month days, today as an accent numeral,
/// the selected day as a filled accent disc. Replaces the stock graphical
/// `DatePicker`, which reads as a generic system control in a calendar context.
/// Like that picker, it lays out days in the user's own calendar
/// (``LorvexDateFormatters/displayCalendar(timeZone:locale:)``).
struct LorvexMiniMonth: View {
  @Environment(AppStore.self) private var journalStore: AppStore?
  @Environment(\.timeZone) private var timeZone

  let selectedDay: Date
  let minDate: Date?
  let history: ReviewDateHistory?
  private let referenceDay: Date?
  private var historyThrough: Date? { history?.through }
  private let rangeStart: Date?
  let onPick: (Date) -> Void

  @State private var visibleMonth: Date
  @State private var recordedDays: Set<Date> = []

  private struct JournalRead: Equatable {
    let dates: ClosedRange<Date>
    let history: ReviewDateHistory
    let revision: UInt64
    let savedDayWithContent: String?
  }

  init(
    selectedDay: Date, minDate: Date?, history: ReviewDateHistory?, referenceDay: Date? = nil,
    onPick: @escaping (Date) -> Void
  ) {
    self.referenceDay = referenceDay
    self.selectedDay = selectedDay
    self.minDate = minDate
    self.history = history
    rangeStart = history?.weekStart(endingOn: selectedDay)
    self.onPick = onPick
    _visibleMonth = State(initialValue: Self.startOfMonth(selectedDay))
  }

  private static let cellSize: CGFloat = 34

  private var calendar: Calendar {
    LorvexDateFormatters.displayCalendar(timeZone: timeZone)
  }

  var body: some View {
    let days = monthDays()
    let read = journalRead(for: days)
    VStack(spacing: LorvexDesign.Spacing.xs) {
      header
      weekdayHeader
      grid(days)
      if history != nil {
        HStack(spacing: LorvexDesign.Spacing.xs) {
          Circle().fill(Color.accentColor).frame(width: 4, height: 4)
          Text(ReviewCalmCopy.reflection).font(LorvexDesign.Typography.tertiaryText)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, LorvexDesign.Spacing.s)
      }
    }
    .accessibilityIdentifier("lorvex.miniMonth")
    .task(id: read) {
      guard let read, let journalStore else { return }
      do {
        let marked = try await read.history.recordedDays(in: read.dates, from: journalStore.core)
        if !Task.isCancelled { recordedDays = marked }
      } catch {
        if !Task.isCancelled { recordedDays = [] }
      }
    }
    .onAppear {
      let productMonth = Self.startOfMonth(selectedDay, calendar: calendar)
      if visibleMonth != productMonth { visibleMonth = productMonth }
    }
    // `visibleMonth` seeds from `selectedDay` once at init, but the bound day can
    // change externally (a different date picked elsewhere, or a programmatic set)
    // while this grid is on screen. Without this resync the grid would keep showing
    // the month it opened on, hiding the newly-selected day. Only jump when the
    // month actually differs so in-month reselection and manual browsing are kept.
    .onChange(of: selectedDay) { _, newDay in
      let newMonth = Self.startOfMonth(newDay, calendar: calendar)
      if visibleMonth != newMonth { visibleMonth = newMonth }
    }
  }

  private var header: some View {
    HStack(spacing: 0) {
      Text(monthTitle)
        .font(LorvexDesign.Typography.primaryEmphasis)
        .foregroundStyle(.primary)
      Spacer(minLength: LorvexDesign.Spacing.s)
      monthButton(
        systemImage: "chevron.backward", delta: -1,
        label: String(
          localized: "mini_month.previous", defaultValue: "Previous month",
          table: "Localizable",
          bundle: LorvexL10n.bundle))
      monthButton(
        systemImage: "circle.fill", delta: nil,
        label: String(
          localized: "mini_month.this_month", defaultValue: "Current month",
          table: "Localizable",
          bundle: LorvexL10n.bundle)
      )
      .font(LorvexDesign.Typography.tertiaryText)
      monthButton(
        systemImage: "chevron.forward", delta: 1,
        label: String(
          localized: "mini_month.next", defaultValue: "Next month",
          table: "Localizable",
          bundle: LorvexL10n.bundle))
    }
  }

  private func monthButton(systemImage: String, delta: Int?, label: String) -> some View {
    Button {
      if let delta {
        visibleMonth = calendar.date(byAdding: .month, value: delta, to: visibleMonth) ?? visibleMonth
      } else {
        visibleMonth = Self.startOfMonth(historyThrough ?? referenceDay ?? Date(), calendar: calendar)
      }
    } label: {
      Image(systemName: systemImage)
        .foregroundStyle(.secondary)
        .frame(width: 22, height: 22)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(
      delta == 1
        && historyThrough.map {
          calendar.compare(visibleMonth, to: $0, toGranularity: .month) != .orderedAscending
        } == true
    )
    .help(label)
    .accessibilityLabel(label)
  }

  private var weekdayHeader: some View {
    HStack(spacing: 0) {
      ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
        Text(symbol)
          .font(LorvexDesign.Typography.tertiaryText.weight(.semibold))
          .foregroundStyle(.secondary)
          .frame(width: Self.cellSize, height: 18)
      }
    }
  }

  private func journalRead(for days: [Date]) -> JournalRead? {
    guard let history, let journalStore, let first = days.first, let last = days.last else { return nil }
    let entry = journalStore.dailyReview
    return JournalRead(
      dates: first...last, history: history, revision: journalStore.reviewReadGeneration,
      savedDayWithContent: entry.flatMap { $0.hasJournalContent ? $0.date : nil })
  }

  private func grid(_ days: [Date]) -> some View {
    LazyVGrid(
      columns: Array(repeating: GridItem(.fixed(Self.cellSize), spacing: 0), count: 7),
      spacing: LorvexDesign.Spacing.xxs
    ) {
      ForEach(days, id: \.self) { day in
        dayCell(day)
      }
    }
  }

  @ViewBuilder
  private func dayCell(_ day: Date) -> some View {
    let inMonth = calendar.isDate(day, equalTo: visibleMonth, toGranularity: .month)
    let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
    let hasEntry = recordedDays.contains(day)
    let isToday = calendar.isDate(day, inSameDayAs: historyThrough ?? referenceDay ?? Date())
    let disabled =
      minDate.map { calendar.compare(day, to: $0, toGranularity: .day) == .orderedAscending } == true
      || historyThrough.map { calendar.compare(day, to: $0, toGranularity: .day) == .orderedDescending } == true
    Button {
      onPick(calendar.startOfDay(for: day))
    } label: {
      Text(LorvexDateFormatters.dayNumber(day, timeZone: timeZone))
        .font(LorvexDesign.Typography.secondaryText.weight(isSelected || isToday ? .semibold : .regular))
        .monospacedDigit()
        .foregroundStyle(dayForeground(inMonth: inMonth, isSelected: isSelected, isToday: isToday, disabled: disabled))
        .frame(width: Self.cellSize, height: 30)
        .background {
          if let rangeStart, (rangeStart...selectedDay).contains(day) {
            let begins =
              calendar.isDate(day, inSameDayAs: rangeStart)
              || calendar.component(.weekday, from: day) == calendar.firstWeekday
            let ends = isSelected || calendar.component(.weekday, from: day) == (calendar.firstWeekday + 5) % 7 + 1
            UnevenRoundedRectangle(
              topLeadingRadius: begins ? 14 : 0, bottomLeadingRadius: begins ? 14 : 0,
              bottomTrailingRadius: ends ? 14 : 0, topTrailingRadius: ends ? 14 : 0
            )
            .fill(Color.accentColor.opacity(0.15))
            .frame(height: 28)
          }
          if isSelected {
            Circle().fill(Color.accentColor).frame(width: 28, height: 28)
          } else if isToday {
            Circle().fill(Color.accentColor.opacity(0.12)).frame(width: 28, height: 28)
          }
        }
        .overlay(alignment: .bottom) {
          if hasEntry {
            Circle().fill(isSelected ? Color.white : Color.accentColor)
              .frame(width: 4, height: 4)
              .padding(.bottom, LorvexDesign.Spacing.xs)
              .accessibilityHidden(true)
          }
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(disabled)
    .accessibilityValue(hasEntry ? ReviewCalmCopy.reflection : "")
    .accessibilityLabel(accessibilityLabel(for: day))
    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
  }

  private func dayForeground(
    inMonth: Bool, isSelected: Bool, isToday: Bool, disabled: Bool
  ) -> AnyShapeStyle {
    if isSelected { return AnyShapeStyle(.white) }
    if disabled { return AnyShapeStyle(.tertiary) }
    if isToday { return AnyShapeStyle(Color.accentColor) }
    return inMonth ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary)
  }

  /// 42 days (6 weeks) starting on the locale's first weekday on/before the 1st,
  /// so the grid always has a stable shape regardless of month length.
  private func monthDays() -> [Date] {
    guard
      let firstOfMonth = calendar.date(
        from: calendar.dateComponents([.year, .month], from: visibleMonth))
    else { return [] }
    let weekdayOfFirst = calendar.component(.weekday, from: firstOfMonth)
    let lead = (weekdayOfFirst - calendar.firstWeekday + 7) % 7
    guard let start = calendar.date(byAdding: .day, value: -lead, to: firstOfMonth) else { return [] }
    return (0..<42).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
  }

  private var weekdaySymbols: [String] {
    let symbols = calendar.veryShortWeekdaySymbols
    let offset = calendar.firstWeekday - 1
    return Array(symbols[offset...] + symbols[..<offset])
  }

  private static func startOfMonth(_ date: Date, calendar: Calendar = .current) -> Date {
    return calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
  }

  private var monthTitle: String {
    LorvexDateFormatters.string(visibleMonth, template: "yMMMM", timeZone: timeZone, position: .leading)
  }

  private func accessibilityLabel(for day: Date) -> String {
    LorvexDateFormatters.string(day, dateStyle: .full, timeZone: timeZone)
  }
}
