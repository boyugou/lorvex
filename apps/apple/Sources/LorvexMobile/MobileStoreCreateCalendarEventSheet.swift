import LorvexCore
import SwiftUI

struct MobileStoreCreateCalendarEventSheet: View {
  @Bindable var store: MobileStore
  @Binding var isPresented: Bool
  /// The draft the sheet opened with, which its opener seeded with a day and
  /// time; the sheet refuses a swipe-down while the draft differs from it.
  @State private var openingDraft: MobileCalendarDraft
  /// Set when the save succeeds, so the sheet keeps its spinner and its
  /// disabled button while it slides away instead of offering a second save.
  @State private var saved = false

  @State private var taskMode = false
  @State private var selected: LorvexTask?
  @State private var slot: MobileCalendarTaskSlot
  @State private var notice: String?
  @State private var savingPlan = false

  init(store: MobileStore, isPresented: Binding<Bool>) {
    self.store = store
    _isPresented = isPresented
    _slot = State(initialValue: MobileCalendarTaskSlot(store.calendarDraft.timing))
    _openingDraft = State(initialValue: store.calendarDraft)
  }

  private var initial: MobileCalendarTaskSlot { MobileCalendarTaskSlot(store.calendarDraft.timing) }
  private var busy: Bool { savingPlan || saved || store.isMutatingCalendarEvent }
  private var canSwitch: Bool {
    let draft = store.calendarDraft
    return draft.trimmedTitle.isEmpty && draft.trimmedLocation.isEmpty && draft.trimmedNotes.isEmpty
  }
  private var canSave: Bool {
    if !taskMode { return store.canCreateCalendarDraft }
    return selected?.canPlanInCalendar(on: slot.day, timed: slot.time != nil) == true
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker(MobileTodayCalmCopy.scheduleTitle, selection: $taskMode) {
            Text(
              String(
                localized: "calendar.section.event", defaultValue: "Event",
                table: "Localizable", bundle: MobileL10n.bundle)
            ).tag(false)
            Text(MobileSuggestionCopy.task).tag(true)
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .disabled(!canSwitch)
          .accessibilityIdentifier("calendar.create.kind")
          .onChange(of: taskMode) {
            selected = nil
            slot = initial
            notice = nil
          }
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())

        if taskMode {
          MobileCalendarTaskPlan(
            store: store, initial: initial, slot: $slot,
            selected: $selected, notice: $notice)
        } else {
          MobileCalendarEventFields(
            draft: $store.calendarDraft, idPrefix: "mobileCreateCalendarEvent",
            submit: submit)
        }
      }
      .disabled(busy)
      .mobileSheetTitle(
        taskMode
          ? MobileTodayCalmCopy.scheduleTitle
          : String(
            localized: "sheet.new_event", defaultValue: "New Event", table: "Localizable",
            bundle: MobileL10n.bundle)
      )
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(
            String(
              localized: "common.cancel", defaultValue: "Cancel", table: "Localizable",
              bundle: MobileL10n.bundle)
          ) {
            isPresented = false
          }
          .disabled(busy)
          .accessibilityIdentifier("mobileCreateCalendarEvent.cancel")
        }

        ToolbarItem(placement: .confirmationAction) {
          Button {
            submit()
          } label: {
            if busy {
              ProgressView().tint(.white)
            } else if taskMode {
              Text(
                String(
                  localized: "today.plan", defaultValue: "Plan",
                  table: "Localizable", bundle: MobileL10n.bundle))
            } else {
              Text(
                String(
                  localized: "common.create", defaultValue: "Create", table: "Localizable",
                  bundle: MobileL10n.bundle))
            }
          }
          .mobileProminentToolbarButtonStyle()
          .disabled(!canSave || busy)
          .accessibilityIdentifier(taskMode ? "calendar.plan.confirm" : "mobileCreateCalendarEvent.confirm")
        }
      }
    }
    .interactiveDismissDisabled(busy || selected != nil || store.calendarDraft.hasUnsavedChanges(opening: openingDraft))
    // The event form is a dense form, so it opens at full height.
    .mobileFullEditorSheetPresentation()
    .onAppear { store.beginCalendarEditing() }
    .onDisappear { store.endCalendarEditing() }
  }

  private func submit() {
    guard !busy, canSave else { return }
    if taskMode {
      guard let task = selected else { return }
      savingPlan = true
      Task {
        let moved = await store.saveCalendarPlan(task, slot: slot) {
          saved = true
          isPresented = false
        }
        if !moved {
          savingPlan = false
          notice = ReviewTaskChange.unmovedNotice(titles: [task.title])
          selected = nil
          slot = initial
        }
      }
      return
    }
    Task {
      let created = await store.createDraftCalendarEvent()
      if created {
        saved = true
        isPresented = false
      }
    }
  }
}
