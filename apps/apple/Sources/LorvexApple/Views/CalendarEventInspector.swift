import LorvexCore
import SwiftUI

/// An event's detail panel: the main window's inspector, the trailing pane of
/// a Calendar window of its own, and the popover an event row opens in Review.
///
/// It is built like the task and habit inspectors from the shared inspector
/// kit: the title block led by the event's color, the row of actions, one card
/// of property rows, and the notes in a card of their own. The rows state
/// facts and never edit in place, since an event is edited in its sheet, where
/// a repeating one asks which occurrences a change is for. An event a system
/// calendar owns offers Open in Calendar where a Lorvex event offers Edit, has
/// no Delete, and marks its Calendar row with a lock.
///
/// Resolving the event by id (via the caller) keeps it live across timeline
/// refreshes.
struct CalendarEventInspector: View {
  /// What the panel offers beside the event's facts.
  enum Actions {
    /// Edit and Delete for a Lorvex-owned event, and the link to Apple
    /// Calendar for an imported one. The panel fills the height it is given.
    case manage(edit: () -> Void, requestDelete: () -> Void)
    /// One button that hands the displayed copy to the caller, which shows it
    /// in the Calendar workspace. The panel is as tall as its facts, up to a
    /// cap past which they scroll, so it suits a popover.
    case preview(openCalendar: (CalendarTimelineEvent) -> Void)
  }

  let event: CalendarTimelineEvent
  let actions: Actions
  let close: () -> Void
  /// Live origin fallback for a legacy observation without cached provenance.
  /// Defaults to no-op for previews/tests.
  var resolveSource: (CalendarTimelineEvent) async -> EventKitEventSource? = { _ in nil }
  /// Nil fills the width offered by a parent pane, such as Calendar's sidebar.
  var fixedWidth: CGFloat? = 320
  var selectCopy: (CalendarTimelineEvent) -> Void = { _ in }

  @State private var selectedCopyID = ""
  private var copies: [CalendarTimelineEvent] { event.displayCopies }
  private var displayedEvent: CalendarTimelineEvent {
    copies.first { $0.id == selectedCopyID } ?? event.displayCopies[0]
  }

  @State private var previewFactsHeight = Self.previewFactsHeightLimit
  @State private var resolvedSource: EventKitEventSource?
  @ScaledMetric(relativeTo: .callout) private var labelScale: CGFloat = 1

  private static let previewFactsHeightLimit: CGFloat = 340

  var body: some View {
    Group {
      switch actions {
      case .manage:
        InspectorScrollView {
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
            header
            actionRow
            facts
          }
        }
        // Another event starts at its title. The copies of one event share an
        // identity, whichever of them is shown.
        .id(copies.map(\.id).min())
        .background(.quaternary.opacity(0.035))
      case .preview:
        preview
      }
    }
    .frame(width: fixedWidth)
    .frame(maxWidth: fixedWidth == nil ? .infinity : nil)
    // An identifier on a container replaces its children's, so each container
    // here is an element of its own.
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("calendar.event.inspector")
    .onChange(of: event.id) { _, id in selectedCopyID = id }
    .task(id: displayedEvent.id) {
      resolvedSource = nil
      guard displayedEvent.origin == nil else { return }
      let source = await resolveSource(displayedEvent)
      guard !Task.isCancelled else { return }
      resolvedSource = source
    }
  }

  /// The popover's form: the title and the action stay put above the facts,
  /// which scroll once they outgrow the cap.
  private var preview: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
        header
        actionRow
      }
      .padding(LorvexDesign.Spacing.m)
      Divider()
      LorvexScrollView {
        facts
          .padding(LorvexDesign.Spacing.m)
          .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
            previewFactsHeight = height
          }
      }
      .frame(height: min(Self.previewFactsHeightLimit, previewFactsHeight))
      .scrollBounceBehavior(.basedOnSize)
    }
    .background(.windowBackground)
    .environment(\.inspectorPanelInPopover, true)
  }

  // MARK: - Title and actions

  private var header: some View {
    InspectorPanel(accessibilityIdentifier: "calendar.event.inspector.header.panel", chrome: .header) {
      HStack(alignment: .top, spacing: LorvexDesign.Spacing.s) {
        HStack(spacing: LorvexDesign.Spacing.s) {
          Capsule()
            .fill(LorvexDesign.Palette.eventTint(displayedEvent.color))
            .frame(width: 4)
            .accessibilityHidden(true)
          Text(userContent: displayedEvent.title)
            .font(LorvexDesign.Typography.detailTitle)
            .lineLimit(titleLineLimit)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("calendar.event.inspector.title")
        }
        .fixedSize(horizontal: false, vertical: true)
        InspectorCloseButton(accessibilityIdentifier: "calendar.event.inspector.close", action: close)
      }
      .accessibilityElement(children: .contain)
    }
  }

  /// The preview's title stays put above the scrolling facts, so a very long
  /// one is cut short to keep the popover's height. The inspector scrolls.
  private var titleLineLimit: Int? {
    if case .preview = actions { 3 } else { nil }
  }

  /// Join Meeting, what can be done with the event, and the overflow menu, as
  /// the task inspector lays out its verbs. Join Meeting takes a line of its
  /// own where the three do not fit side by side.
  private var actionRow: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: LorvexDesign.Spacing.s) {
        joinChip
        remainingActions
      }
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        joinChip
        HStack(spacing: LorvexDesign.Spacing.s) { remainingActions }
      }
    }
    // Each chip fills the row's height, which is the tallest chip's.
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("calendar.event.inspector.actions")
  }

  @ViewBuilder
  private var joinChip: some View {
    if let url = displayedEvent.conferenceURL {
      Link(destination: url) {
        InspectorActionChip(systemImage: "video", title: CalendarConferenceCopy.join, isPrimary: true)
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("calendar.event.joinMeeting")
    }
  }

  @ViewBuilder
  private var remainingActions: some View {
    switch actions {
    case .manage(let edit, _):
      if displayedEvent.editable {
        Button(action: edit) {
          InspectorActionChip(
            systemImage: "pencil",
            title: String(
              localized: "common.edit", defaultValue: "Edit", table: "Localizable", bundle: LorvexL10n.bundle))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("calendar.event.inspector.edit")
      } else if let calendarURL = displayedEvent.appleCalendarURL {
        Link(destination: calendarURL) {
          InspectorActionChip(systemImage: "arrow.up.forward.app", title: openInCalendarTitle)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("calendar.event.inspector.openInCalendar")
      }
    case .preview(let openCalendar):
      Button {
        openCalendar(displayedEvent)
      } label: {
        InspectorActionChip(
          systemImage: "calendar",
          title: String(
            localized: "review.event.show_in_calendar", defaultValue: "Show in Lorvex Calendar",
            table: "Localizable", bundle: LorvexL10n.bundle))
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("reviews.daily.event.openCalendar")
    }
    Spacer(minLength: 0)
    moreMenu
  }

  private var moreMenu: some View {
    let more = String(
      localized: "common.more", defaultValue: "More", table: "Localizable", bundle: LorvexL10n.bundle)
    return Menu {
      CalendarEventShareMenuItems(event: displayedEvent)
      if case .manage(_, let requestDelete) = actions, displayedEvent.editable {
        Divider()
        Button(role: .destructive, action: requestDelete) {
          Label(
            String(
              localized: "common.delete", defaultValue: "Delete", table: "Localizable",
              bundle: LorvexL10n.bundle), systemImage: "trash")
        }
        .accessibilityIdentifier("calendar.event.inspector.delete")
      }
    } label: {
      InspectorActionChip(systemImage: "ellipsis", title: nil)
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize(horizontal: true, vertical: false)
    .help(more)
    .accessibilityLabel(more)
    .accessibilityIdentifier("calendar.event.inspector.more")
  }

  // MARK: - Facts

  private var facts: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      if copies.count > 1 {
        InspectorPanel(accessibilityIdentifier: "calendar.event.inspector.copies.panel") {
          CalendarEventCopyPicker(
            copies: copies,
            selectedID: Binding(
              get: { displayedEvent.id },
              set: { id in
                selectedCopyID = id
                if let copy = copies.first(where: { $0.id == id }) { selectCopy(copy) }
              })
          )
          .accessibilityElement(children: .contain)
        }
      }
      properties
      if let notes = displayedEvent.notes, !notes.isEmpty {
        notesPanel(notes)
      }
    }
  }

  private var properties: some View {
    let event = displayedEvent
    let location = event.location.flatMap { $0.isEmpty ? nil : $0 }
    let attendees = event.attendees ?? []
    let link = event.openableURL.flatMap { url in event.url.map { (url: url, text: $0) } }
    let source = displaySource
    let labels = [
      whenTitle, location.map { _ in locationTitle }, event.hasRecurrenceRow ? recurrenceTitle : nil,
      attendees.isEmpty ? nil : attendeesTitle, link.map { _ in urlTitle }, source.map { _ in calendarTitle },
    ].compactMap { $0 }
    let labelWidth = InspectorPropertyMetrics.labelWidth(fitting: labels) * labelScale
    return InspectorPanel(
      accessibilityIdentifier: "calendar.event.inspector.properties", padding: LorvexDesign.Spacing.s
    ) {
      VStack(alignment: .leading, spacing: 0) {
        whenRow(labelWidth: labelWidth)
        if let location {
          InspectorFactRow(systemImage: "mappin.and.ellipse", label: locationTitle, labelWidth: labelWidth) {
            value(location)
          }
        }
        if event.hasRecurrenceRow {
          InspectorFactRow(systemImage: "repeat", label: recurrenceTitle, labelWidth: labelWidth) {
            value(Self.recurrenceLabel(for: event))
            if let zoneNote = event.recurrenceTimeZoneNote { note(zoneNote) }
          }
        }
        if !attendees.isEmpty {
          InspectorFactRow(systemImage: "person.2", label: attendeesTitle, labelWidth: labelWidth) {
            ForEach(attendees, id: \.email) { attendee in
              value(attendee.name ?? attendee.email)
            }
          }
        }
        if let link {
          InspectorFactRow(systemImage: "link", label: urlTitle, labelWidth: labelWidth) {
            // A meeting link runs to several lines of parameters; its ends say
            // where it leads, and the tooltip holds the rest.
            Link(destination: link.url) {
              Text(userContent: link.text)
                .font(LorvexDesign.Typography.primaryText)
                .foregroundStyle(.link)
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
            .help(link.text)
          }
        }
        if let source {
          InspectorFactRow(
            systemImage: event.editable ? "calendar.badge.checkmark" : "lock", label: calendarTitle,
            labelWidth: labelWidth
          ) {
            value(source.title)
            if let account = source.account, !account.isEmpty, account != source.title { note(account) }
          }
        }
      }
    }
  }

  /// The day and the clock times on a line each, in one style: a person opens
  /// an event for either.
  private func whenRow(labelWidth: CGFloat) -> some View {
    let when = displayedEvent.whenLines(
      allDay: String(
        localized: "calendar.event.all_day", defaultValue: "All day", table: "Localizable",
        bundle: LorvexL10n.bundle))
    return InspectorFactRow(systemImage: "calendar", label: whenTitle, labelWidth: labelWidth) {
      value(when.first)
      if let second = when.second { value(second) }
    }
  }

  private func notesPanel(_ notes: String) -> some View {
    InspectorPanel(accessibilityIdentifier: "calendar.event.inspector.notes.panel") {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        Label(notesTitle, systemImage: "note.text")
          .labelStyle(.inspectorPanelTitle)
          .font(LorvexDesign.Typography.primaryEmphasis)
          .accessibilityAddTraits(.isHeader)
        value(notes, linked: true)
      }
    }
  }

  /// The calendar identity to show: the live EventKit calendar (title + account)
  /// when resolved; otherwise a meaningful label rather than the cache's opaque
  /// `provider` / `canonical` source sentinels — "Lorvex" for owned events, a
  /// generic system-calendar label for an unresolved provider event.
  private var displaySource: (title: String, account: String?)? {
    if let origin = displayedEvent.origin {
      return (origin.calendarTitle, origin.accountTitle)
    }
    if let resolvedSource {
      return (resolvedSource.calendarTitle, resolvedSource.accountTitle)
    }
    if displayedEvent.editable {
      return (
        String(
          localized: "calendar.event.source.lorvex", defaultValue: "Lorvex",
          table: "Localizable",
          bundle: LorvexL10n.bundle), nil
      )
    }
    guard !displayedEvent.source.isEmpty else { return nil }
    return (
      String(
        localized: "calendar.event.source.system", defaultValue: "System Calendar",
        table: "Localizable",
        bundle: LorvexL10n.bundle), nil
    )
  }

  /// `text` as written. With `linked`, the web, mail, and phone links in it are
  /// links.
  private func value(_ text: String, linked: Bool = false) -> some View {
    (linked ? Text(userContent: LorvexLinkedText.attributed(text)) : Text(userContent: text))
      .font(LorvexDesign.Typography.primaryText)
      .foregroundStyle(.primary)
      .textSelection(.enabled)
      .fixedSize(horizontal: false, vertical: true)
  }

  /// A quieter line under a row's value: the account of a calendar, the time
  /// zone a repeat runs in.
  private func note(_ text: String) -> some View {
    Text(userContent: text)
      .font(LorvexDesign.Typography.secondaryText)
      .foregroundStyle(LorvexDesign.Palette.taskMetadata)
      .textSelection(.enabled)
      .fixedSize(horizontal: false, vertical: true)
  }

  /// How the event repeats, in the words the repeat editor uses ("Every 2
  /// weeks · Mon, Wed · 10 times"): the source's own summary for a mirrored
  /// event, else the stored rule's. A one-off change to a series occurrence
  /// carries no rule of its own and reads as a generic repeating event.
  static func recurrenceLabel(for event: CalendarTimelineEvent) -> String {
    event.recurrenceDescription(
      generic: String(
        localized: "calendar.event.repeats_generic", defaultValue: "Repeating event",
        table: "Localizable", bundle: LorvexL10n.bundle))
  }

  private var openInCalendarTitle: String {
    String(
      localized: "calendar.event.open_in_calendar", defaultValue: "Open in Calendar",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
  private var whenTitle: String {
    String(
      localized: "calendar.event.field.when", defaultValue: "When", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }
  private var locationTitle: String {
    String(
      localized: "calendar.section.location", defaultValue: "Location", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }
  private var recurrenceTitle: String {
    String(
      localized: "calendar.event.field.repeats", defaultValue: "Repeats", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }
  private var notesTitle: String {
    String(
      localized: "calendar.section.notes", defaultValue: "Notes", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }
  private var attendeesTitle: String {
    String(
      localized: "calendar.event.field.attendees", defaultValue: "Attendees", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }
  private var urlTitle: String {
    String(
      localized: "calendar.event.field.url", defaultValue: "URL", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }
  private var calendarTitle: String {
    String(
      localized: "calendar.event.field.calendar", defaultValue: "Calendar", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }
}

/// The same detail and calendar handoff from either review agenda.
struct ReviewCalendarEventPreview: View {
  let event: CalendarTimelineEvent
  let resolveSource: (CalendarTimelineEvent) async -> EventKitEventSource?
  let openCalendar: (CalendarTimelineEvent) -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    CalendarEventInspector(
      event: event,
      actions: .preview { copy in
        dismiss()
        openCalendar(copy)
      }, close: { dismiss() }, resolveSource: resolveSource, fixedWidth: 340
    )
    .onExitCommand { dismiss() }
  }
}
