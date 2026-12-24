import SwiftUI

struct MobileStoreCreateHabitSheet: View {
  @Bindable var store: MobileStore
  @Binding var isPresented: Bool
  /// Set when the save succeeds, so the sheet keeps its spinner and its
  /// disabled button while it slides away instead of offering a second save.
  @State private var saved = false

  var body: some View {
    NavigationStack {
      Form {
        Section {
          MobileHabitSheetHeader(store: store, idPrefix: "mobileCreateHabit", focusesNameOnAppear: true)
        }

        MobileHabitCadenceSection(draft: $store.habitDraft, idPrefix: "mobileCreateHabit")

        MobileHabitGoalSection(draft: $store.habitDraft, idPrefix: "mobileCreateHabit")

        MobileHabitMilestoneGoalField(
          text: $store.habitDraft.milestoneTargetText,
          frequencyType: store.habitDraft.frequencyType,
          idPrefix: "mobileCreateHabit")
      }
      .mobileSheetTitle(
        String(localized: "sheet.new_habit", defaultValue: "New Habit", table: "Localizable", bundle: MobileL10n.bundle)
      )
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          MobileDraftCancelButton(
            requiresConfirmation: { store.habitDraft.requiresDiscardConfirmation },
            discard: { isPresented = false }
          )
          .disabled(store.isCreatingHabit || saved)
          .accessibilityIdentifier("mobileCreateHabit.cancel")
        }

        ToolbarItem(placement: .confirmationAction) {
          Button {
            submit()
          } label: {
            if store.isCreatingHabit || saved {
              ProgressView().tint(.white)
            } else {
              Text(
                String(
                  localized: "common.create", defaultValue: "Create", table: "Localizable", bundle: MobileL10n.bundle))
            }
          }
          .mobileProminentToolbarButtonStyle()
          .disabled(!store.canCreateHabitDraft || saved)
          .accessibilityIdentifier("mobileCreateHabit.confirm")
        }
      }
    }
    .interactiveDismissDisabled(store.habitDraft.hasUnsavedChanges)
    // The habit form is a dense form, so it opens at full height.
    .mobileFullEditorSheetPresentation()
    .onAppear { store.beginCreateHabitDraft() }
  }

  private func submit() {
    guard !saved else { return }
    Task {
      let created = await store.createDraftHabit()
      if created {
        saved = true
        isPresented = false
      }
    }
  }
}
