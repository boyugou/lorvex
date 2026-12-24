import LorvexCore
import SwiftUI

/// Edit List: the list's icon, name, and description in the sheet's header,
/// above Cancel / Save (``CreationSheetLayout``). It edits its own
/// ``ListDraft``, made from the list when the sheet was requested.
struct EditListSheet: View {
  @Bindable var store: AppStore
  let draft: ListDraft
  @Binding var isPresented: Bool

  var body: some View {
    CreationSheetLayout(
      title: String(
        localized: "lists.sheet.edit.title", defaultValue: "Edit List", table: "Localizable", bundle: LorvexL10n.bundle)
    ) {
      ListSheetHeader(draft: draft, idPrefix: "editList")
    } footer: {
      DraftSheetFooter(
        idPrefix: "editList",
        confirmTitle: String(
          localized: "common.save", defaultValue: "Save", table: "Localizable", bundle: LorvexL10n.bundle),
        confirmAccessibilityLabel: String(
          localized: "lists.sheet.edit.save_a11y", defaultValue: "Save list", table: "Localizable",
          bundle: LorvexL10n.bundle),
        isConfirmDisabled: draft.saveState.isSubmitted || draft.trimmedName.isEmpty,
        holdsWriting: draft.holdsWriting,
        cancel: { isPresented = false }
      ) {
        Task {
          if await store.updateList(from: draft) { isPresented = false }
        }
      }
    }
    // A sheet whose draft is saving or saved takes no more input, so it stays
    // as it was while it slides away.
    .disabled(draft.saveState.isSubmitted)
    .lorvexSheetErrorAlert(store)
  }
}
