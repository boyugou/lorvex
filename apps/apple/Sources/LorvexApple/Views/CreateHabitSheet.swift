import LorvexCore
import SwiftUI

/// New Habit: the habit's icon, name, and encouragement on top, then its
/// rhythm and reminders as form sections (``CreationSheetLayout``). It edits
/// its own ``HabitDraft``.
struct CreateHabitSheet: View {
  @Bindable var store: AppStore
  let draft: HabitDraft
  @Binding var isPresented: Bool

  var body: some View {
    CreationSheetLayout(
      title: String(
        localized: "habits.sheet.create.title", defaultValue: "New Habit", table: "Localizable",
        bundle: LorvexL10n.bundle),
      height: 540
    ) {
      HabitSheetHeader(draft: draft, idPrefix: "createHabit")
    } sections: {
      HabitFormSections(draft: draft, idPrefix: "createHabit")
      HabitDraftReminderField(draft: draft)
    } footer: {
      DraftSheetFooter(
        idPrefix: "createHabit",
        confirmTitle: String(
          localized: "common.create", defaultValue: "Create", table: "Localizable", bundle: LorvexL10n.bundle),
        confirmAccessibilityLabel: String(
          localized: "habits.sheet.create.a11y", defaultValue: "Create habit",
          table: "Localizable",
          bundle: LorvexL10n.bundle),
        isConfirmDisabled: draft.trimmedName.isEmpty || draft.targetCountBlocksConfirm
          || draft.saveState.isSubmitted,
        holdsWriting: draft.holdsWriting,
        cancel: { isPresented = false },
        confirm: {
          Task {
            if await store.createHabit(from: draft) { isPresented = false }
          }
        }
      )
    }
    // A sheet whose draft is saving or saved takes no more input, so it stays
    // as it was while it slides away.
    .disabled(draft.saveState.isSubmitted)
    .interactiveDismissDisabled(draft.saveState.isSubmitted)
    .lorvexSheetErrorAlert(store)
  }
}
