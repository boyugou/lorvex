import LorvexCore
import SwiftUI

/// The page's title is the period it shows, so the toolbar repeats no date.
struct CalendarWorkspaceHeader: View {
  let store: AppStore
  let title: String
  let day: CalendarGridDay?
  let toolbar: CalendarWorkspaceToolbar

  var body: some View {
    WorkspacePlanHeaderChrome {
      HStack(spacing: LorvexDesign.Spacing.s) {
        if let day, !day.isEmpty {
          let summary = store.calendarLoad([day]).days.first.flatMap(CalendarWeekDayLoadCaption.init)?.sentence
          let identity = WorkspaceHeaderIdentity(
            title: title, subtitle: summary ?? "", icon: "calendar", accessibilityIdentifier: "calendar.nav.identity"
          ) {
            Image(systemName: "chevron.down")
              .font(LorvexDesign.Typography.secondaryText.weight(.semibold))
              .foregroundStyle(.secondary)
              .accessibilityHidden(true)
          }
          CalendarAgendaHeader(
            day: day, date: title, selectEvent: { store.toggleEventInspector($0) },
            openTask: { store.selectTaskFromList($0.id) }, label: identity
          )
          .id(day.dayKey)
        } else {
          WorkspaceHeaderIdentity(
            title: title, subtitle: "", icon: "calendar", accessibilityIdentifier: "calendar.nav.identity")
        }
        if toolbar.navigationInHeader {
          Spacer(minLength: 0)
          toolbar.periodControls
        }
      }
    }
  }
}

/// Period navigation leads the toolbar, followed by the centered
/// Day/Week/Month picker and the trailing planning and event actions.
struct CalendarWorkspaceToolbar: ToolbarContent {
  @Binding var anchorDate: Date
  @Binding var mode: CalendarPresentationMode
  @Binding var showsPlanRail: Bool
  let periodTitle: String
  let isViewingCurrent: Bool
  let step: (Int) -> Void
  let jumpToCurrent: () -> Void
  let createEvent: () -> Void
  var toolbarLayout: WorkspaceToolbarLayout? = nil
  var showsModePicker = true
  var planBelow = false

  var navigationInHeader: Bool {
    WorkspacePeriodNavigationMetrics.needsHeader(available: toolbarLayout?.navigationWidth)
  }

  var periodControls: some View {
    WorkspacePeriodNavigation(
      availableWidth: toolbarLayout?.navigationWidth,
      previousTitle: previousLabel,
      nextTitle: nextLabel,
      currentTitle: mode.currentPeriodTitle,
      identifierPrefix: "calendar.nav",
      currentIdentifier: "calendar.nav.today",
      isViewingCurrent: isViewingCurrent,
      showsDate: false,
      step: step,
      jumpToCurrent: jumpToCurrent
    ) { style in
      LorvexDateChip(
        date: anchorDate,
        placeholder: String(
          localized: "calendar.field.date", defaultValue: "Date", table: "Localizable", bundle: LorvexL10n.bundle),
        displayTextOverride: periodTitle,
        style: style,
        onSet: { anchorDate = $0 }
      )
    }
  }

  var body: some ToolbarContent {
    if !navigationInHeader {
      ToolbarItem(id: "calendar.periodNavigation", placement: .navigation) { periodControls }
        .workspaceControlBackground()
    }

    if showsModePicker {
      ToolbarItem(id: "calendar.viewmode", placement: .principal) {
        WorkspaceCenteredToolbarContent(layout: toolbarLayout) { CalendarModePicker(mode: $mode) }
      }
      .workspaceControlBackground()
    }

    ToolbarItem(id: "calendar.planRail.toggle", placement: .primaryAction) {
      Toggle(isOn: $showsPlanRail) {
        if planBelow {
          Label(CalendarPlanRailCopy.title, systemImage: "rectangle.bottomthird.inset.filled")
        } else {
          Label(CalendarPlanRailCopy.title, systemImage: "sidebar.trailing")
        }
      }
      .toggleStyle(.button)
      .help(CalendarViewCommands.planRailTitle(isShown: showsPlanRail))
      .accessibilityIdentifier("calendar.planRail.toggle")
    }

    ToolbarItem(id: "calendar.create", placement: .primaryAction) {
      Button(action: createEvent) {
        Label(
          String(
            localized: "calendar.create_event", defaultValue: "Create Event", table: "Localizable",
            bundle: LorvexL10n.bundle),
          systemImage: "plus")
      }
      .help(
        String(
          localized: "calendar.create_event", defaultValue: "Create Event", table: "Localizable",
          bundle: LorvexL10n.bundle)
      )
      .accessibilityIdentifier("calendar.create")
    }
  }

  private var previousLabel: String {
    switch mode {
    case .day:
      String(
        localized: "calendar.nav.previous_day", defaultValue: "Previous day", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .week:
      String(
        localized: "calendar.nav.previous_week", defaultValue: "Previous week", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .month:
      String(
        localized: "calendar.nav.previous_month", defaultValue: "Previous month", table: "Localizable",
        bundle: LorvexL10n.bundle)
    }
  }

  private var nextLabel: String {
    switch mode {
    case .day:
      String(
        localized: "calendar.nav.next_day", defaultValue: "Next day", table: "Localizable", bundle: LorvexL10n.bundle)
    case .week:
      String(
        localized: "calendar.nav.next_week", defaultValue: "Next week", table: "Localizable", bundle: LorvexL10n.bundle)
    case .month:
      String(
        localized: "calendar.nav.next_month", defaultValue: "Next month", table: "Localizable",
        bundle: LorvexL10n.bundle)
    }
  }

}

/// Day/Week/Month view-mode toggle.
struct CalendarModePicker: View {
  @Binding var mode: CalendarPresentationMode

  var body: some View {
    WorkspaceModeControl(
      selection: $mode, options: CalendarPresentationMode.allCases,
      label: CalendarPresentationMode.pickerLabel, title: { $0.title }
    )
    .accessibilityIdentifier("calendar.viewmode")
  }
}
