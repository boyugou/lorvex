import LorvexCore
import SwiftUI

struct MobileStoreEditHabitSheet: View {
  let habit: LorvexHabit
  @Bindable var store: MobileStore
  @Binding var isPresented: Bool
  /// Set when the save succeeds, so the sheet keeps its spinner and its
  /// disabled button while it slides away instead of offering a second save.
  @State private var saved = false

  var body: some View {
    NavigationStack {
      Form {
        Section {
          MobileHabitSheetHeader(store: store, idPrefix: "mobileEditHabit")
        }

        MobileHabitCadenceSection(draft: $store.habitDraft, idPrefix: "mobileEditHabit")

        MobileHabitGoalSection(draft: $store.habitDraft, idPrefix: "mobileEditHabit")

        MobileHabitMilestoneGoalField(
          text: $store.habitDraft.milestoneTargetText,
          frequencyType: store.habitDraft.frequencyType,
          idPrefix: "mobileEditHabit")
      }
      .mobileSheetTitle(
        String(
          localized: "sheet.edit_habit", defaultValue: "Edit Habit", table: "Localizable", bundle: MobileL10n.bundle)
      )
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          MobileDraftCancelButton(
            requiresConfirmation: { store.habitDraft.requiresDiscardConfirmation },
            discard: { isPresented = false }
          )
          .disabled(store.isUpdatingHabit || saved)
          .accessibilityIdentifier("mobileEditHabit.cancel")
        }

        ToolbarItem(placement: .confirmationAction) {
          Button {
            submit()
          } label: {
            if store.isUpdatingHabit || saved {
              ProgressView().tint(.white)
            } else {
              Text(
                String(localized: "common.save", defaultValue: "Save", table: "Localizable", bundle: MobileL10n.bundle))
            }
          }
          .mobileProminentToolbarButtonStyle()
          .disabled(!store.canUpdateHabitDraft || saved)
          .accessibilityIdentifier("mobileEditHabit.confirm")
        }
      }
    }
    .interactiveDismissDisabled(store.habitDraft.hasUnsavedChanges)
    // The habit form is a dense form, so it opens at full height.
    .mobileFullEditorSheetPresentation()
  }

  private func submit() {
    guard !saved else { return }
    Task {
      let updated = await store.updateHabit(habit)
      if updated {
        saved = true
        isPresented = false
      }
    }
  }
}
