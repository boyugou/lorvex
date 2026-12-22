import LorvexCore
import SwiftUI

/// The calm field panels shared by the create and edit calendar-event sheets.
struct CalendarEventFormFields: View {
  let store: AppStore
  @Bindable var draft: CalendarEventDraft
  let idPrefix: String
  /// Claimed when the sheet appears so the user can type immediately.
  @FocusState private var titleFocused: Bool
  /// The user's writable EventKit calendars, for the calendar picker. Empty
  /// (row hidden) until loaded, or when calendar integration is off — then the
  /// event lands in the dedicated Lorvex calendar with no choice to offer.
  @State private var writableCalendars: [EventKitCalendarDescriptor] = []

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      DraftSheetPanel(accessibilityIdentifier: "\(idPrefix).eventFields") {
        DraftSheetField(
          title: String(
            localized: "calendar.field.title", defaultValue: "Title", table: "Localizable", bundle: LorvexL10n.bundle),
          systemImage: "text.cursor"
        ) {
          TextField(
            String(
              localized: "calendar.field.title", defaultValue: "Title", table: "Localizable", bundle: LorvexL10n.bundle),
            text: $draft.title
          )
          .font(LorvexDesign.Typography.primaryText)
          .textFieldStyle(.plain)
          .focused($titleFocused)
          .accessibilityLabel(
            String(
              localized: "calendar.event_title.a11y",
              defaultValue: "Event title",
              table: "Localizable",
              bundle: LorvexL10n.bundle
            )
          )
          .accessibilityIdentifier("\(idPrefix).title")
        }

        DraftSheetControlRow(
          title: String(
            localized: "calendar.field.all_day", defaultValue: "All Day", table: "Localizable",
            bundle: LorvexL10n.bundle),
          systemImage: "sun.max"
        ) {
          Toggle("", isOn: $draft.timing.allDay)
            .labelsHidden()
            .accessibilityLabel(
              String(
                localized: "calendar.field.all_day",
                defaultValue: "All Day",
                table: "Localizable",
                bundle: LorvexL10n.bundle
              )
            )
            .accessibilityIdentifier("\(idPrefix).allDay")
        }

        // Start and End each carry a day and, for a timed event, a clock time,
        // so an event can run overnight or across several days. Moving the
        // start keeps the event's length; an end time earlier than the start
        // runs the event into the next day (`CalendarEventTiming`).
        DraftSheetControlRow(
          title: String(
            localized: "calendar.field.start", defaultValue: "Start", table: "Localizable", bundle: LorvexL10n.bundle),
          systemImage: "clock"
        ) {
          HStack(spacing: LorvexDesign.Spacing.xs) {
            LorvexDateChip(
              date: draft.timing.start,
              placeholder: startDateName,
              accessibilityName: startDateName,
              onSet: { draft.timing.setStartDay($0) }
            )
            .accessibilityIdentifier("\(idPrefix).startDate")
            if !draft.timing.allDay {
              LorvexTimeChip(
                date: draft.timing.start,
                accessibilityIdentifier: "\(idPrefix).startTime",
                accessibilityName: String(
                  localized: "calendar.start_time.a11y", defaultValue: "Start time",
                  table: "Localizable", bundle: LorvexL10n.bundle),
                onSet: { draft.timing.setStartTime($0) }
              )
            }
          }
        }

        DraftSheetControlRow(
          title: String(
            localized: "calendar.field.end", defaultValue: "End", table: "Localizable", bundle: LorvexL10n.bundle),
          systemImage: "timer"
        ) {
          if draft.timing.allDay || draft.timing.hasEndTime {
            HStack(spacing: LorvexDesign.Spacing.xs) {
              LorvexDateChip(
                date: draft.timing.end,
                placeholder: endDateName,
                minDate: draft.timing.calendar.startOfDay(
                  for: draft.timing.start),
                accessibilityName: endDateName,
                onSet: { draft.timing.setEndDay($0) }
              )
              .accessibilityIdentifier("\(idPrefix).endDate")
              if !draft.timing.allDay {
                LorvexTimeChip(
                  date: draft.timing.end,
                  accessibilityIdentifier: "\(idPrefix).endTime",
                  accessibilityName: String(
                    localized: "calendar.end_time.a11y", defaultValue: "End time",
                    table: "Localizable", bundle: LorvexL10n.bundle),
                  onSet: { draft.timing.setEndTime($0) }
                )
                Button {
                  lorvexAnimated { draft.timing.removeEndTime() }
                } label: {
                  Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(CalendarEventEditorCopy.removeEndTime)
                .accessibilityLabel(CalendarEventEditorCopy.removeEndTime)
                .accessibilityIdentifier("\(idPrefix).removeEndTime")
              }
            }
          } else {
            Button(CalendarEventEditorCopy.addEndTime) {
              lorvexAnimated { draft.timing.addEndTime() }
            }
            .buttonStyle(.link)
            .accessibilityIdentifier("\(idPrefix).addEndTime")
          }
        }

        if !draft.timing.isValid {
          Label(
            String(
              localized: "calendar.event.end_after_start.help",
              defaultValue: "The end time can’t be before the start time",
              table: "Localizable", bundle: LorvexL10n.bundle),
            systemImage: "exclamationmark.triangle"
          )
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.warning))
          .padding(.horizontal, LorvexDesign.Spacing.s)
          .accessibilityIdentifier("\(idPrefix).timesInvalid")
        }

        if !draft.timing.allDay {
          DraftSheetControlRow(
            title: String(
              localized: "settings.time_zone", defaultValue: "Time Zone",
              table: "Localizable", bundle: LorvexL10n.bundle),
            systemImage: "globe"
          ) {
            VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
              Text(draft.timing.timeZoneSummary)
                .accessibilityIdentifier("\(idPrefix).timeZone")
              if let note = draft.timing.clockOffsetNote {
                Text(note)
                  .fixedSize(horizontal: false, vertical: true)
                  .accessibilityIdentifier("\(idPrefix).clockOffsets")
              }
            }
            .font(LorvexDesign.Typography.secondaryText)
            .foregroundStyle(.secondary)
          }
        }

        DraftSheetField(
          title: String(
            localized: "calendar.field.location", defaultValue: "Location", table: "Localizable",
            bundle: LorvexL10n.bundle),
          systemImage: "mappin.and.ellipse"
        ) {
          TextField(
            String(
              localized: "calendar.field.location", defaultValue: "Location", table: "Localizable",
              bundle: LorvexL10n.bundle),
            text: $draft.location
          )
          .font(LorvexDesign.Typography.primaryText)
          .textFieldStyle(.plain)
          .accessibilityLabel(
            String(
              localized: "calendar.event_location.a11y",
              defaultValue: "Event location",
              table: "Localizable",
              bundle: LorvexL10n.bundle
            )
          )
          .accessibilityIdentifier("\(idPrefix).location")
        }

        if !writableCalendars.isEmpty {
          calendarPickerRow
        }

        LorvexColorField(color: $draft.color, idPrefix: idPrefix)

        CalendarEventRepeatField(
          recurrence: $draft.recurrence,
          isOpaque: draft.recurrenceIsOpaque,
          referenceTiming: draft.recurrenceTiming,
          displayTimeZone: draft.timing.calendar.timeZone,
          idPrefix: idPrefix)
      }

      DraftSheetPanel(accessibilityIdentifier: "\(idPrefix).notesFields") {
        DraftSheetField(
          title: String(
            localized: "calendar.section.notes", defaultValue: "Notes", table: "Localizable", bundle: LorvexL10n.bundle),
          systemImage: "note.text"
        ) {
          LorvexPlainTextEditor(
            text: $draft.notes,
            documentID: idPrefix,
            placeholder: String(
              localized: "calendar.section.notes", defaultValue: "Notes", table: "Localizable",
              bundle: LorvexL10n.bundle),
            minHeight: 80,
            fontSize: 14
          )
          .accessibilityLabel(
            String(
              localized: "calendar.event_notes.a11y",
              defaultValue: "Event notes",
              table: "Localizable",
              bundle: LorvexL10n.bundle
            )
          )
          .accessibilityIdentifier("\(idPrefix).notes")
        }
      }
    }
    .environment(\.timeZone, draft.timing.calendar.timeZone)
    .task {
      titleFocused = false
      await Task.yield()
      titleFocused = true
    }
    .task {
      writableCalendars = (try? await store.loadWritableEventKitCalendars()) ?? []
    }
  }

  private var startDateName: String {
    String(
      localized: "calendar.start_date.a11y", defaultValue: "Start date", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }

  private var endDateName: String {
    String(
      localized: "calendar.end_date.a11y", defaultValue: "End date", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }

  /// The writable-calendar chooser: a native menu picker whose default option is
  /// the dedicated Lorvex calendar (the `nil` selection), followed by each of the
  /// user's writable calendars with its color dot. Only shown when at least one
  /// writable calendar exists.
  private var calendarPickerRow: some View {
    let defaultTitle = String(
      localized: "calendar.picker.lorvex_default", defaultValue: "Lorvex",
      table: "Localizable", bundle: LorvexL10n.bundle)
    let selectedID = draft.targetCalendarID
    let selected = writableCalendars.first { $0.id == selectedID }
    let unavailableTitle = String(
      localized: "task_detail.dependencies.unavailable", defaultValue: "Unavailable",
      table: "Localizable", bundle: LorvexL10n.bundle)
    return DraftSheetMenuRow(
      title: String(
        localized: "calendar.event.field.calendar", defaultValue: "Calendar", table: "Localizable",
        bundle: LorvexL10n.bundle),
      systemImage: "calendar",
      value: selected.map { writableCalendars.displayTitle(of: $0) }
        ?? (selectedID == nil ? defaultTitle : unavailableTitle),
      dot: selectedID == nil
        ? LorvexDesign.Palette.accent : selected.flatMap { Color(lorvexHex: $0.colorHex) } ?? .secondary
    ) {
      calendarOption(id: nil, title: defaultTitle, dot: LorvexDesign.Palette.accent)
      EventKitCalendarMenuGroups(calendars: writableCalendars) { calendar in
        calendarOption(
          id: calendar.id, title: calendar.title, dot: Color(lorvexHex: calendar.colorHex) ?? .secondary)
      }
    }
    .accessibilityLabel(
      String(
        localized: "calendar.event_calendar.a11y", defaultValue: "Event calendar",
        table: "Localizable", bundle: LorvexL10n.bundle)
    )
    .accessibilityIdentifier("\(idPrefix).calendar")
  }

  private func calendarOption(id: String?, title: String, dot: Color) -> some View {
    Toggle(
      isOn: Binding(
        get: { draft.targetCalendarID == id },
        set: { _ in draft.targetCalendarID = id }
      )
    ) {
      Label {
        Text(userContent: title)
      } icon: {
        Image(systemName: "circle.fill").foregroundStyle(dot)
      }
    }
  }
}
