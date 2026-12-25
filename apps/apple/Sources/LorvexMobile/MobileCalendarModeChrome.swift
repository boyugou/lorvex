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

/// Every calendar mode keeps its arrows together, even on a long date.
/// The picker appears here only when the navigation bar holds the iPad tabs.
struct MobileCalendarHeaderRow<Accessory: View>: View {
  let title: String
  var compactTitle: String? = nil
  let selectedDay: Date
  let today: Date
  let choose: (Date) -> Void
  let paging: MobilePeriodPager
  var modePicker: MobileCalendarModePicker? = nil
  @ViewBuilder let accessory: () -> Accessory
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    CalendarBarLayout(largeText: typeSize > .xLarge) {
      MobileCalendarDateButton(
        title: title, compactTitle: compactTitle, selectedDay: selectedDay, today: today, choose: choose
      )
      .accessibilityIdentifier("mobileCalendar.header")
      modePicker?.fixedSize()
      HStack(spacing: LorvexDesign.Spacing.s) {
        paging
        accessory()
      }
      .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
      .fixedSize()
    }
    .padding(.horizontal, LorvexDesign.Spacing.m)
  }
}

/// Measure the controls once at their natural width. A narrow iPad column
/// can move the segmented control above the date without recreating it.
/// The decision never depends on the length of the current month's name.
private struct CalendarBarLayout: Layout {
  let largeText: Bool
  private let gap = LorvexDesign.Spacing.s

  private func frames(_ width: CGFloat?, _ views: Subviews) -> [CGRect] {
    let hasPicker = views.count == 3
    let picker = hasPicker ? views[1].sizeThatFits(.unspecified) : .zero
    let actions = views[views.count - 1].sizeThatFits(.unspecified)
    // Reserve at least the same space for the date as for the three arrow-group targets.
    let dateSpace: CGFloat = 3 * 44
    let controls = actions.width + (hasPicker ? picker.width + gap : 0)
    let available = width.flatMap { $0.isFinite ? $0 : nil } ?? (dateSpace + gap + controls)
    let ownRow = hasPicker && controls + (largeText ? 0 : dateSpace + gap) > available
    let y: CGFloat = ownRow ? max(44, picker.height) : 0
    let dateWidth = largeText ? available : max(0, available - (ownRow ? actions.width : controls) - gap)
    let date = views[0].sizeThatFits(.init(width: dateWidth, height: nil))
    var frames = [CGRect(x: 0, y: y + (largeText ? actions.height : 0), width: dateWidth, height: date.height)]
    if hasPicker {
      let x = ownRow ? (available - picker.width) / 2 : available - picker.width
      frames.append(
        CGRect(
          x: x, y: ownRow ? (y - picker.height) / 2 : (actions.height - picker.height) / 2, width: picker.width,
          height: picker.height))
      if !largeText && !ownRow { frames[1].origin.x -= actions.width + gap }
    }
    frames.append(CGRect(origin: CGPoint(x: largeText ? 0 : available - actions.width, y: y), size: actions))
    return frames
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let rects = frames(proposal.width, subviews)
    return CGSize(width: rects.map(\.maxX).max() ?? 0, height: rects.map(\.maxY).max() ?? 0)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for (view, rect) in zip(subviews, frames(bounds.width, subviews)) {
      view.place(at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY), proposal: .init(rect.size))
    }
  }
}

struct MobileCalendarMonthDisclosure: View {
  @Binding var showsFullMonth: Bool

  var body: some View {
    let expanded = showsFullMonth
    Button {
      lorvexAnimated(LorvexDesign.Motion.quick) { showsFullMonth.toggle() }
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
