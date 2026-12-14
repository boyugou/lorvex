import LorvexCore
import SwiftUI

/// The calendar create + edit form, presented as one modal sheet for both so a
/// new event and an existing one are authored through the identical surface and
/// size. `.create` opens the New Event form; `.edit(event)` opens the same form
/// seeded with the event's draft, adding a Delete affordance and — for a
/// recurring series — the This / This-and-Following / All occurrence-scope
/// choosers on Save and Delete.
struct CalendarEventSheet: View {
  enum Mode: Identifiable, Equatable {
    case create
    case edit(CalendarTimelineEvent)

    var id: String {
      switch self {
      case .create: "calendar.event.sheet.create"
      case .edit(let event): "calendar.event.sheet.edit.\(event.id)"
      }
    }
  }

  @Bindable var store: AppStore
  let mode: Mode
  /// Dismiss the sheet (clears the workspace's active-sheet state).
  let dismiss: () -> Void

  /// True while a create / save / delete round-trip (core write + EventKit
  /// write-back + timeline refresh) runs. The EventKit leg can take seconds — or
  /// block on a first-run permission prompt — so this gates the action buttons
  /// against a second submission and shows a spinner.
  @State private var isSubmitting = false
  @State private var isShowingDeleteConfirmation = false
  @State private var isShowingDeleteScopeDialog = false
  @State private var isShowingSaveScopeDialog = false

  private var editingEvent: CalendarTimelineEvent? {
    if case .edit(let event) = mode { return event }
    return nil
  }

  private var idPrefix: String { editingEvent == nil ? "createCalendarEvent" : "editCalendarEvent" }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      header
        .padding(LorvexDesign.Spacing.l)
      Divider()
      LorvexScrollView {
        CalendarEventFormFields(store: store, idPrefix: idPrefix)
          .padding(LorvexDesign.Spacing.l)
      }
      Divider()
      actionBar
        .padding(LorvexDesign.Spacing.l)
    }
    .frame(minWidth: 500, idealWidth: 540, minHeight: 440, idealHeight: 580, maxHeight: 760)
    .accessibilityIdentifier("calendar.event.sheet")
    .confirmationDialog(
      String(
        localized: "calendar.edit_event.scope.title",
        defaultValue: "Save changes to this repeating event?",
        table: "Localizable",
        bundle: LorvexL10n.bundle),
      isPresented: $isShowingSaveScopeDialog,
      titleVisibility: .visible
    ) {
      if let event = editingEvent {
        if store.draftCalendarRecurrenceCanApplyToSingleOccurrence {
          Button(thisEventLabel) { runSave(scope: .thisEvent, event: event) }
        }
        Button(thisAndFollowingLabel) { runSave(scope: .thisAndFollowing, event: event) }
        // A new length in days applies from this occurrence on: an all-events
        // edit would write it onto the series' own first day.
        if store.draftCalendarTiming.keepsDaySpan(of: event) {
          Button(allEventsLabel) { runSave(scope: .allEvents, event: event) }
        }
      }
      Button(cancelLabel, role: .cancel) {}
    } message: {
      Text(saveScopeMessage)
    }
    .confirmationDialog(
      editingEvent.map {
        String(
          format: String(
            localized: "calendar.delete_event.confirm.title",
            defaultValue: "Delete event \u{201C}%@\u{201D}?",
            table: "Localizable",
            bundle: LorvexL10n.bundle),
          $0.title)
      } ?? "",
      isPresented: $isShowingDeleteConfirmation,
      titleVisibility: .visible
    ) {
      Button(
        String(
          localized: "common.delete", defaultValue: "Delete", table: "Localizable",
          bundle: LorvexL10n.bundle),
        role: .destructive
      ) {
        if let event = editingEvent { runDelete(scope: nil, event: event) }
      }
      Button(
        String(
          localized: "common.keep", defaultValue: "Keep", table: "Localizable",
          bundle: LorvexL10n.bundle), role: .cancel
      ) {}
    }
    .confirmationDialog(
      String(
        localized: "calendar.delete_event.scope.title",
        defaultValue: "Delete this repeating event?",
        table: "Localizable",
        bundle: LorvexL10n.bundle),
      isPresented: $isShowingDeleteScopeDialog,
      titleVisibility: .visible
    ) {
      if let event = editingEvent {
        Button(thisEventLabel) { runDelete(scope: .thisEvent, event: event) }
        Button(thisAndFollowingLabel) { runDelete(scope: .thisAndFollowing, event: event) }
        Button(
          String(
            localized: "calendar.recurring_scope.delete_all_events",
            defaultValue: "Delete All Events",
            table: "Localizable",
            bundle: LorvexL10n.bundle),
          role: .destructive
        ) { runDelete(scope: .allEvents, event: event) }
      }
      Button(cancelLabel, role: .cancel) {}
    } message: {
      Text(
        LocalizedStringResource(
          "calendar.delete_event.scope.message",
          defaultValue: "Choose which occurrences to delete.",
          table: "Localizable",
          bundle: LorvexL10n.bundle))
    }
  }

  private var header: some View {
    DraftSheetHeader(
      title: editingEvent == nil
        ? String(
          localized: "calendar.create_event.title", defaultValue: "New Event", table: "Localizable",
          bundle: LorvexL10n.bundle)
        : String(
          localized: "calendar.edit_event.title", defaultValue: "Edit Event", table: "Localizable",
          bundle: LorvexL10n.bundle),
      subtitle: editingEvent?.title
        ?? String(
          localized: "calendar.create_event.description",
          defaultValue: "Place a real appointment on the calendar timeline.",
          table: "Localizable",
          bundle: LorvexL10n.bundle),
      systemImage: editingEvent == nil ? "calendar.badge.plus" : "calendar.badge.clock")
  }

  private var actionBar: some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      Button(cancelLabel) { dismiss() }
        .keyboardShortcut(.cancelAction)
        .accessibilityLabel(cancelLabel)
        .accessibilityIdentifier("\(idPrefix).cancel")

      if let event = editingEvent, event.editable {
        // The sheet is the event's management surface, so deletion lives here;
        // recurring events choose an occurrence scope first.
        Button(role: .destructive) {
          if event.supportsScopedMutation {
            isShowingDeleteScopeDialog = true
          } else {
            isShowingDeleteConfirmation = true
          }
        } label: {
          Text(
            LocalizedStringResource(
              "common.delete", defaultValue: "Delete", table: "Localizable",
              bundle: LorvexL10n.bundle))
        }
        .buttonStyle(.bordered)
        .disabled(isSubmitting)
        .accessibilityLabel(
          String(
            localized: "calendar.delete_event.a11y", defaultValue: "Delete event",
            table: "Localizable",
            bundle: LorvexL10n.bundle)
        )
        .accessibilityIdentifier("editCalendarEvent.delete")
      }

      Spacer(minLength: LorvexDesign.Spacing.s)

      if isSubmitting {
        ProgressView().controlSize(.small)
      }

      Button(confirmTitle) { submit() }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
        .disabled(isConfirmDisabled)
        .help(confirmHelp)
        .accessibilityLabel(confirmAccessibilityLabel)
        .accessibilityIdentifier("\(idPrefix).confirm")
    }
    .controlSize(.small)
  }

  // MARK: Actions

  private func submit() {
    if let event = editingEvent {
      if event.supportsScopedMutation {
        isShowingSaveScopeDialog = true
      } else {
        runSave(scope: nil, event: event)
      }
    } else {
      isSubmitting = true
      Task {
        let saved = await store.finishesWithoutError { await store.createDraftCalendarEvent() }
        finish(succeeded: saved)
      }
    }
  }

  private func runSave(scope: CalendarEventEditScope?, event: CalendarTimelineEvent) {
    isSubmitting = true
    Task {
      let saved = await store.finishesWithoutError {
        if let scope {
          await store.saveScopedCalendarEvent(event, scope: scope)
        } else {
          await store.updateCalendarEvent(event)
        }
      }
      finish(succeeded: saved)
    }
  }

  private func runDelete(scope: CalendarEventEditScope?, event: CalendarTimelineEvent) {
    isSubmitting = true
    Task {
      let deleted = await store.finishesWithoutError {
        if let scope {
          await store.deleteScopedCalendarEvent(event, scope: scope)
        } else {
          await store.deleteCalendarEvent(event)
        }
      }
      if deleted { store.clearSelectedCalendarEvent() }
      finish(succeeded: deleted)
    }
  }

  /// Closes the sheet after a save or delete that succeeded. The sheet stays
  /// submitting, with its buttons disabled, while it slides away; a failure
  /// gives the buttons back.
  private func finish(succeeded: Bool) {
    if succeeded { dismiss() } else { isSubmitting = false }
  }

  // MARK: Enablement + labels

  private var isConfirmDisabled: Bool {
    isSubmitting
      || store.draftCalendarTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      || !store.draftCalendarTiming.isValid
  }

  private var confirmTitle: String {
    editingEvent == nil
      ? String(
        localized: "common.create", defaultValue: "Create", table: "Localizable",
        bundle: LorvexL10n.bundle)
      : String(
        localized: "common.save", defaultValue: "Save", table: "Localizable",
        bundle: LorvexL10n.bundle)
  }

  private var confirmAccessibilityLabel: String {
    editingEvent == nil
      ? String(
        localized: "calendar.create_event.a11y", defaultValue: "Create event", table: "Localizable",
        bundle: LorvexL10n.bundle)
      : String(
        localized: "calendar.save_event.a11y", defaultValue: "Save event", table: "Localizable",
        bundle: LorvexL10n.bundle)
  }

  private var confirmHelp: String {
    if store.draftCalendarTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return editingEvent == nil
        ? String(
          localized: "calendar.create_event.needs_title.help",
          defaultValue: "Add a title to create this event",
          table: "Localizable",
          bundle: LorvexL10n.bundle)
        : String(
          localized: "calendar.save_event.needs_title.help",
          defaultValue: "Add a title to save this event",
          table: "Localizable",
          bundle: LorvexL10n.bundle)
    }
    if !store.draftCalendarTiming.isValid {
      return String(
        localized: "calendar.event.end_after_start.help",
        defaultValue: "The end time can’t be before the start time",
        table: "Localizable",
        bundle: LorvexL10n.bundle)
    }
    return confirmAccessibilityLabel
  }

  /// The save dialog's message: the prompt, and under it a note on what All
  /// Events does to single-occurrence changes and cancelled days. The note shows
  /// only when All Events would reset a single-occurrence change that is loaded
  /// in the calendar timeline (``CalendarAllEventsNote``).
  private var saveScopeMessage: String {
    let prompt = String(
      localized: "calendar.edit_event.scope.message",
      defaultValue: "Choose which occurrences to update.",
      table: "Localizable",
      bundle: LorvexL10n.bundle)
    guard let event = editingEvent,
      CalendarAllEventsNote.isShown(
        editing: event, draft: store.draftCalendarTiming,
        recurrence: store.draftCalendarRecurrencePatch,
        loadedEvents: store.calendarTimeline?.events ?? [])
    else { return prompt }
    let note = String(
      localized: "calendar.edit_event.scope.all_events_note",
      defaultValue:
        "All Events also resets changes you made to single occurrences. Cancelled occurrences stay cancelled.",
      table: "Localizable",
      bundle: LorvexL10n.bundle)
    return "\(prompt)\n\n\(note)"
  }

  private var cancelLabel: String {
    String(
      localized: "common.cancel", defaultValue: "Cancel", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }
  private var thisEventLabel: String {
    String(
      localized: "calendar.recurring_scope.this_event", defaultValue: "This Event",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
  private var thisAndFollowingLabel: String {
    String(
      localized: "calendar.recurring_scope.this_and_following",
      defaultValue: "This and Following Events",
      table: "Localizable",
      bundle: LorvexL10n.bundle)
  }
  private var allEventsLabel: String {
    String(
      localized: "calendar.recurring_scope.all_events", defaultValue: "All Events",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }
}
