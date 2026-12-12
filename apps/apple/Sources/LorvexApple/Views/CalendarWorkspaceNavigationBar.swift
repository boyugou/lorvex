import LorvexCore
import SwiftUI

/// Names the workspace and carries the period when the toolbar is icon-only.
struct CalendarWorkspaceHeader: View {
  var periodTitle = ""

  var body: some View {
    WorkspacePlanHeaderChrome {
      WorkspaceHeaderIdentity(
        title: String(localized: SidebarSelection.calendar.macOSLocalizedTitle),
        subtitle: periodTitle,
        icon: "calendar",
        accessibilityIdentifier: "calendar.nav.identity"
      )
    }
  }
}

/// Period navigation leads the toolbar, followed by the centered
/// Day/Week/Month picker and the trailing planning and event actions.
struct CalendarWorkspaceToolbar: ToolbarContent {
  @Binding var anchorDate: Date
  @Binding var mode: CalendarPresentationMode
  @Binding var showsPlanRail: Bool
  let rangeTitle: String
  let isViewingCurrent: Bool
  let step: (Int) -> Void
  let jumpToCurrent: () -> Void
  let createEvent: () -> Void
  var toolbarLayout: WorkspaceToolbarLayout? = nil
  var showsModePicker = true

  var body: some ToolbarContent {
    ToolbarItem(id: "calendar.periodNavigation", placement: .navigation) {
      WorkspacePeriodNavigation(
        availableWidth: toolbarLayout?.navigationWidth,
        previousTitle: previousLabel,
        nextTitle: nextLabel,
        currentTitle: mode.currentPeriodTitle,
        identifierPrefix: "calendar.nav",
        currentIdentifier: "calendar.nav.today",
        isViewingCurrent: isViewingCurrent,
        step: step,
        jumpToCurrent: jumpToCurrent
      ) { style in
        LorvexDateChip(
          date: anchorDate,
          placeholder: String(localized: "calendar.field.date", defaultValue: "Date", table: "Localizable", bundle: LorvexL10n.bundle),
          displayTextOverride: rangeTitle,
          style: style,
          onSet: { anchorDate = $0 }
        )
      }
    }

    if showsModePicker {
      ToolbarItem(id: "calendar.viewmode", placement: .principal) {
        WorkspaceCenteredToolbarContent(layout: toolbarLayout) { CalendarModePicker(mode: $mode) }
      }
    }

    ToolbarItem(id: "calendar.planRail.toggle", placement: .primaryAction) {
      Toggle(isOn: $showsPlanRail) {
        Label(CalendarPlanRailCopy.title, systemImage: "sidebar.trailing")
      }
      .toggleStyle(.button)
      .help(CalendarViewCommands.planRailTitle(isShown: showsPlanRail))
      .accessibilityIdentifier("calendar.planRail.toggle")
    }

    ToolbarItem(id: "calendar.create", placement: .primaryAction) {
      Button(action: createEvent) {
        Label(
          String(localized: "calendar.create_event", defaultValue: "Create Event", table: "Localizable", bundle: LorvexL10n.bundle),
          systemImage: "plus")
      }
      .help(String(localized: "calendar.create_event", defaultValue: "Create Event", table: "Localizable", bundle: LorvexL10n.bundle))
      .accessibilityIdentifier("calendar.create")
    }
  }

  private var previousLabel: String {
    switch mode {
    case .day:
      String(localized: "calendar.nav.previous_day", defaultValue: "Previous day", table: "Localizable", bundle: LorvexL10n.bundle)
    case .week:
      String(localized: "calendar.nav.previous_week", defaultValue: "Previous week", table: "Localizable", bundle: LorvexL10n.bundle)
    case .month:
      String(localized: "calendar.nav.previous_month", defaultValue: "Previous month", table: "Localizable", bundle: LorvexL10n.bundle)
    }
  }

  private var nextLabel: String {
    switch mode {
    case .day:
      String(localized: "calendar.nav.next_day", defaultValue: "Next day", table: "Localizable", bundle: LorvexL10n.bundle)
    case .week:
      String(localized: "calendar.nav.next_week", defaultValue: "Next week", table: "Localizable", bundle: LorvexL10n.bundle)
    case .month:
      String(localized: "calendar.nav.next_month", defaultValue: "Next month", table: "Localizable", bundle: LorvexL10n.bundle)
    }
  }

}

/// Day/Week/Month view-mode toggle.
struct CalendarModePicker: View {
  @Binding var mode: CalendarPresentationMode

  @Environment(\.layoutDirection) private var layoutDirection
  @FocusState private var hasKeyboardFocus: Bool

  var body: some View {
    HStack(spacing: LorvexDesign.Spacing.xxs) {
      ForEach(CalendarPresentationMode.allCases, id: \.self) { option in
        Button {
          mode = option
          hasKeyboardFocus = true
        } label: {
          Text(option.title)
            .font(LorvexDesign.Typography.secondaryText)
            .lineLimit(1)
        }
        .buttonStyle(CalendarToolbarButtonStyle(selected: option == mode))
        .focusable(false)
      }
    }
    .fixedSize()
    .focusable()
    .focused($hasKeyboardFocus)
    .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
      guard press.modifiers.intersection([.command, .control, .option, .shift]).isEmpty else { return .ignored }
      let modes = CalendarPresentationMode.allCases
      guard let index = modes.firstIndex(of: mode) else { return .ignored }
      let forward = (press.key == .rightArrow) == (layoutDirection == .leftToRight)
      let next = index + (forward ? 1 : -1)
      if modes.indices.contains(next) {
        mode = modes[next]
      }
      return .handled
    }
    .accessibilityRepresentation {
      Picker(CalendarPresentationMode.pickerLabel, selection: $mode) {
        ForEach(CalendarPresentationMode.allCases, id: \.self) { option in
          Text(option.title).tag(option)
        }
      }
      .pickerStyle(.segmented)
    }
    .accessibilityIdentifier("calendar.viewmode")
  }
}

/// Calendar controls share a hit target and show their background on interaction.
struct CalendarToolbarButtonStyle: ButtonStyle {
  var selected = false

  func makeBody(configuration: Configuration) -> some View {
    Surface(configuration: configuration, selected: selected)
  }

  private struct Surface: View {
    let configuration: ButtonStyle.Configuration
    let selected: Bool
    @State private var hovering = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
      configuration.label
        .fontWeight(selected ? .semibold : .medium)
        .foregroundStyle(selected || hovering ? Color.primary : Color.secondary)
        .opacity(isEnabled ? 1 : 0.5)
        .padding(.horizontal, LorvexDesign.Spacing.s)
        .frame(minHeight: 26)
        .background {
          Capsule().fill(selected ? Color.accentColor.opacity(0.18) : .clear)
          Capsule().fill(.primary.opacity(configuration.isPressed ? 0.12 : hovering ? 0.06 : 0))
        }
        .overlay {
          if selected && contrast == .increased {
            Capsule().strokeBorder(.primary)
          }
        }
        .contentShape(Capsule())
        .onHover { hovering = $0 }
    }
  }
}
