import LorvexCore
import SwiftUI

/// The Day / Week / Month switch.
struct MobileCalendarModePicker: View {
  let mode: MobileCalendarPresentationMode
  /// The days Day mode shows at the current width, which name its segment
  /// ("Day", "3 Days").
  let gridDayCount: Int
  let switchMode: (MobileCalendarPresentationMode) -> Void

  var body: some View {
    MobileCalendarModeControl(mode: mode, gridDayCount: gridDayCount, switchMode: switchMode).equatable()
  }
}

/// The control is drawn again only for another mode or another day count. An update of a segmented
/// control during a touch puts the selection back and the tap is lost, and the calendar around it
/// updates while it scrolls and loads.
private struct MobileCalendarModeControl: View, Equatable {
  let mode: MobileCalendarPresentationMode
  let gridDayCount: Int
  let switchMode: (MobileCalendarPresentationMode) -> Void

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.mode == rhs.mode && lhs.gridDayCount == rhs.gridDayCount
  }

  var body: some View {
    Picker(
      String(
        localized: "calendar.view_picker", defaultValue: "View", table: "Localizable",
        bundle: MobileL10n.bundle),
      selection: Binding(get: { mode }, set: { switchMode($0) })
    ) {
      ForEach(MobileCalendarPresentationMode.allCases) { mode in
        Text(mode.title(gridDayCount: gridDayCount)).tag(mode)
      }
    }
    .pickerStyle(.segmented)
    // A segmented control in the toolbar keeps the titles it was created
    // with, so it is rebuilt whenever the grid's day count renames a segment.
    .id(gridDayCount)
    .mobilePeriodWidth(MobileCalendarPresentationMode.allCases.count, maximum: 300)
    .accessibilityIdentifier("mobileCalendar.presentationToggle")
  }
}

/// The calendar's navigation-bar items, the same in every mode. On a phone the
/// mode picker takes the bar's center, standing in for the inline title the tab
/// bar already gives, and New Event the leading edge, which leaves the center
/// room for three segments in every language. An iPad's bar holds the tabs in
/// its center and would drop the picker to a row of its own, so there it stands
/// in the grid's header row instead.
struct MobileCalendarToolbar: ToolbarContent {
  let modePicker: MobileCalendarModePicker
  let isCompactWidth: Bool
  let createEvent: () -> Void

  var body: some ToolbarContent {
    if isCompactWidth {
      ToolbarItem(placement: .principal) { modePicker }
    }
    #if os(iOS)
      if isCompactWidth {
        ToolbarItem(placement: .topBarLeading) { newEventButton }
      } else {
        ToolbarItem(placement: .primaryAction) { newEventButton }
      }
    #else
      ToolbarItem(placement: .primaryAction) { newEventButton }
    #endif
  }

  /// The tab bar's plus captures a task; New Event carries the calendar glyph
  /// so the two creation buttons never read as the same action.
  private var newEventButton: some View {
    Button(action: createEvent) {
      Label(
        String(
          localized: "calendar.new_event", defaultValue: "New Event", table: "Localizable",
          bundle: MobileL10n.bundle), systemImage: "calendar.badge.plus")
    }
    .lorvexToolbarHoverEffect()
    .accessibilityIdentifier("mobileCalendar.toolbarCreate")
  }
}

/// The row over a calendar grid: what the grid shows (a month, or a week's
/// range), then Today. Today keeps its slot while it has nothing to do, only
/// hidden, so nothing shifts when the user pages away and the button appears.
/// The slot is inside the row, where it reads as the space beside the title.
struct MobileCalendarHeaderRow: View {
  let title: String
  let selectedDay: Date
  let today: Date
  let choose: (Date) -> Void
  /// Whether Today has nothing to do: today is in view, and in Month mode
  /// also chosen.
  let isOnToday: Bool
  let goToToday: () -> Void
  var showsFullMonth: Binding<Bool>? = nil
  /// The mode picker, where the bar has no room for it.
  var modePicker: MobileCalendarModePicker? = nil
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let todayTitle = String(
      localized: "calendar.today", defaultValue: "Today", table: "Localizable",
      bundle: MobileL10n.bundle)
    HStack(spacing: LorvexDesign.Spacing.xs) {
      MobileCalendarDateButton(title: title, selectedDay: selectedDay, today: today, choose: choose)
        .accessibilityIdentifier("mobileCalendar.header")
      Spacer(minLength: 0)
      Group {
        if typeSize.isAccessibilitySize {
          Button(action: goToToday) {
            Image(systemName: "calendar.badge.clock")
              .frame(minWidth: 44, minHeight: 44)
          }
          .accessibilityLabel(todayTitle)
        } else {
          Button(action: goToToday) {
            Text(todayTitle)
              .font(LorvexDesign.Typography.primaryEmphasis)
              .padding(.horizontal, LorvexDesign.Spacing.m)
              .frame(minHeight: 44)
              .background {
                Capsule().fill(LorvexDesign.Palette.insetFill)
                  .padding(.vertical, LorvexDesign.Spacing.xs)
              }
              .contentShape(Rectangle())
          }
          .buttonStyle(.borderless)
        }
      }
      .opacity(isOnToday ? 0 : 1)
      .disabled(isOnToday)
      .accessibilityHidden(isOnToday)
      .accessibilityIdentifier("mobileCalendar.today")
      modePicker?.fixedSize().padding(.leading, LorvexDesign.Spacing.xs)
      if let showsFullMonth {
        let expanded = showsFullMonth.wrappedValue
        Button {
          lorvexAnimated(LorvexDesign.Motion.quick) { showsFullMonth.wrappedValue.toggle() }
        } label: {
          Image(systemName: expanded ? "chevron.up" : "chevron.down")
            .font(LorvexDesign.Typography.primaryEmphasis)
            .frame(width: 44, height: 44)
            .background { Circle().fill(LorvexDesign.Palette.insetFill).padding(LorvexDesign.Spacing.xs) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(expanded ? Self.fold : Self.expand)
        .accessibilityValue((expanded ? MobileCalendarPresentationMode.month : .week).title(gridDayCount: 1))
        .accessibilityIdentifier("mobileCalendar.month.disclosure")
      }
    }
    .padding(.horizontal, LorvexDesign.Spacing.m)
    .padding(.top, LorvexDesign.Spacing.xs)
    .reduceMotionAnimation(LorvexDesign.Motion.quick, value: isOnToday)
  }

  private static var fold: String {
    String(
      localized: "calendar.month.fold", defaultValue: "Show one week", table: "Localizable", bundle: MobileL10n.bundle)
  }

  private static var expand: String {
    String(
      localized: "calendar.month.expand", defaultValue: "Show full month", table: "Localizable",
      bundle: MobileL10n.bundle)
  }
}
