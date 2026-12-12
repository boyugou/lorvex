import LorvexCore
import SwiftUI

/// The Reviews surface's in-content header: the workspace identity only. The
/// date navigation and the Daily/Weekly scope toggle ride in the window toolbar
/// (`ReviewsWorkspaceToolbar`), and the viewed date lives in that toolbar's
/// chip, so the identity carries no subtitle.
struct ReviewsWorkspaceHeader: View {
  var body: some View {
    WorkspacePlanHeaderChrome {
      WorkspaceHeaderIdentity(
        title: String(localized: SidebarSelection.reviews.macOSLocalizedTitle),
        subtitle: "",
        icon: SidebarSelection.reviews.systemImage,
        accessibilityIdentifier: "reviews.header.identity"
      )
    }
  }
}

/// The values the Reviews toolbar renders, read from the store once per render
/// by the owning view so the toolbar content itself holds plain data.
struct ReviewsNavigationState: Equatable {
  /// The day the chip's month popover opens on: the selected day in Daily
  /// scope, the viewed week's anchor day (its final day) in Weekly scope.
  let chipDate: Date?
  let history: ReviewDateHistory?
  /// The viewed week's `"YYYY-MM-DD - YYYY-MM-DD"` window rendered as a
  /// localized day range ("Jun 18 – 24"), with its years when the week is not
  /// within the current year.
  let weekRangeTitle: String
  /// Whether forward navigation has reached today, including a pending step.
  let isViewingCurrent: Bool

  @MainActor
  init(store: AppStore, mode: ReviewMode) {
    let key = mode == .daily
      ? store.selectedReviewDate
      : (store.weeklyReviewAnchor ?? store.logicalTodayDateString)
    chipDate = LorvexDateFormatters.ymdUTC.date(from: key)
    history = LorvexDateFormatters.ymdUTC.date(from: store.logicalTodayDateString).map {
      ReviewDateHistory(through: $0, mode: mode)
    }
    weekRangeTitle = ReviewsWeekRangeFormatter.format(
      store.weeklyReview?.windowTitle ?? "",
      now: LorvexDateFormatters.ymd.date(from: store.logicalTodayDateString) ?? Date())
    let navigationDate = mode == .daily ? store.dailyNavigationDate : store.weeklyNavigationDate
    isViewingCurrent = navigationDate == store.logicalTodayDateString
  }
}

/// Journal dates are floating Gregorian days. A weekly entry covers the
/// trailing seven days ending on the chosen day, including across months.
struct ReviewDateHistory: Equatable {
  let through: Date
  let mode: ReviewMode
  var currentLabel: String { mode.currentPeriodLabel }
  var previousDate: Date? {
    LorvexDateFormatters.gregorianCalendar(timeZone: .gmt).date(byAdding: lookback, to: through)
  }

  private var lookback: DateComponents {
    mode == .daily ? DateComponents(day: -1) : DateComponents(weekOfMonth: -1)
  }

  func weekStart(endingOn date: Date) -> Date? {
    guard mode == .weekly else { return nil }
    return LorvexDateFormatters.gregorianCalendar(timeZone: .gmt).date(byAdding: .day, value: -6, to: date)
  }

  /// Read just the displayed dates, including the adjoining months' cells.
  func recordedDays(in range: ClosedRange<Date>, from core: any LorvexReviewServicing) async throws -> Set<Date> {
    let end = min(range.upperBound, through)
    guard range.lowerBound <= end else { return [] }
    let format = LorvexDateFormatters.ymdUTC
    let entries = try await core.getReviewHistory(from: format.string(from: range.lowerBound),
      to: format.string(from: end), limit: 42)
    return Set(entries.lazy.filter(\.hasJournalContent).compactMap { format.date(from: $0.date) })
  }

  func previousLabel(locale: Locale) -> String {
    let formatter = RelativeDateTimeFormatter()
    formatter.dateTimeStyle = .named
    formatter.formattingContext = .beginningOfSentence
    formatter.locale = locale
    return formatter.localizedString(from: lookback)
  }
}

/// Review shares the Calendar's period navigator. A day picked in Weekly
/// mode selects the review week ending on that day.
struct ReviewsWorkspaceToolbar: ToolbarContent {
  let store: AppStore
  let state: ReviewsNavigationState
  @Binding var mode: ReviewMode
  /// ⌘ with the arrow key that matches each chevron steps the period,
  /// mirrored in a right-to-left layout
  /// (``View/lorvexStepShortcut(_:isEnabled:)``), unless the daily editor
  /// holds keyboard focus.
  var dayStepShortcutsEnabled = true
  var toolbarLayout: WorkspaceToolbarLayout? = nil
  var showsModePicker = true

  var body: some ToolbarContent {
    ToolbarItem(id: "reviews.periodNavigation", placement: .navigation) {
      WorkspacePeriodNavigation(
        availableWidth: toolbarLayout?.navigationWidth,
        previousTitle: previousLabel,
        nextTitle: nextLabel,
        currentTitle: mode.currentPeriodLabel,
        identifierPrefix: "reviews.nav",
        currentIdentifier: "reviews.nav.current",
        isViewingCurrent: state.isViewingCurrent,
        canStepForward: !state.isViewingCurrent,
        shortcutsEnabled: dayStepShortcutsEnabled,
        step: { delta in Task { await step(delta) } },
        jumpToCurrent: { Task { await jumpToCurrent() } }
      ) { style in
        LorvexDateChip(
          date: state.chipDate,
          placeholder: String(localized: "calendar.field.date", defaultValue: "Date", table: "Localizable", bundle: LorvexL10n.bundle),
          displayTextOverride: mode == .weekly ? state.weekRangeTitle : nil,
          style: style,
          history: state.history,
          onSet: { picked in
            let day = LorvexDateFormatters.ymdUTC.string(from: picked)
            Task {
              switch mode {
              case .daily: await store.selectReviewDay(day)
              case .weekly: await store.selectReviewWeek(of: day)
              }
            }
          }
        )
        .environment(store)
        .environment(\.timeZone, .gmt)
      }
    }

    if showsModePicker {
      ToolbarItem(placement: .principal) {
        WorkspaceCenteredToolbarContent(layout: toolbarLayout) { ReviewModePicker(mode: $mode) }
      }
    }
  }

  private func step(_ delta: Int) async {
    switch mode {
    case .daily: await store.stepReviewDay(by: delta)
    case .weekly: await store.stepWeeklyReview(byWeeks: delta)
    }
  }

  private func jumpToCurrent() async {
    switch mode {
    case .daily: await store.selectReviewDay(store.logicalTodayDateString)
    case .weekly: await store.jumpWeeklyReviewToCurrentWeek()
    }
  }

  private var previousLabel: String {
    mode == .daily
      ? String(localized: "calendar.nav.previous_day", defaultValue: "Previous day", table: "Localizable", bundle: LorvexL10n.bundle)
      : String(localized: "calendar.nav.previous_week", defaultValue: "Previous week", table: "Localizable", bundle: LorvexL10n.bundle)
  }

  private var nextLabel: String {
    mode == .daily
      ? String(localized: "calendar.nav.next_day", defaultValue: "Next day", table: "Localizable", bundle: LorvexL10n.bundle)
      : String(localized: "calendar.nav.next_week", defaultValue: "Next week", table: "Localizable", bundle: LorvexL10n.bundle)
  }
}

extension ReviewMode {
  var currentPeriodLabel: String {
    self == .daily
      ? String(localized: "calendar.nav.today", defaultValue: "Today", table: "Localizable", bundle: LorvexL10n.bundle)
      : String(localized: "calendar.nav.this_week", defaultValue: "This Week", table: "Localizable", bundle: LorvexL10n.bundle)
  }
}

/// The Daily/Weekly scope toggle — the same `ReviewMode` switch that drives
/// the workspace's two columns.
struct ReviewModePicker: View {
  @Binding var mode: ReviewMode

  var body: some View {
    WorkspaceModeControl(selection: $mode, options: ReviewMode.allCases,
      label: String(localized: "reviews.mode.picker", defaultValue: "Review",
                    table: "Localizable", bundle: LorvexL10n.bundle)) { option in
      switch option {
      case .daily:
        String(localized: "reviews.mode.daily", defaultValue: "Daily", table: "Localizable", bundle: LorvexL10n.bundle)
      case .weekly:
        String(localized: "reviews.mode.weekly", defaultValue: "Weekly", table: "Localizable", bundle: LorvexL10n.bundle)
      }
    }
    .accessibilityIdentifier("reviews.mode.picker")
  }
}

/// Renders the core's `"YYYY-MM-DD - YYYY-MM-DD"` weekly window as a localized
/// day range ("Jun 18 – 24"), with its years once the window reaches outside
/// `now`'s year (``LorvexDateFormatters/dayRange(from:to:now:calendar:locale:)``),
/// falling back to the raw title when it can't be parsed.
enum ReviewsWeekRangeFormatter {
  static func format(_ windowTitle: String, now: Date) -> String {
    let parts = windowTitle.components(separatedBy: " - ")
    guard parts.count == 2,
      let start = LorvexDateFormatters.ymd.date(from: parts[0]),
      let end = LorvexDateFormatters.ymd.date(from: parts[1])
    else { return windowTitle }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .autoupdatingCurrent
    return LorvexDateFormatters.dayRange(from: start, to: end, now: now, calendar: calendar)
  }
}
