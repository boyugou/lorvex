import LorvexCore
import SwiftUI

/// New List: the list's icon, name, and description in the sheet's header,
/// above Cancel / Create (``CreationSheetLayout``). It edits its own
/// ``ListDraft``.
struct CreateListSheet: View {
  @Bindable var store: AppStore
  let draft: ListDraft
  @Binding var isPresented: Bool

  var body: some View {
    CreationSheetLayout(
      title: String(
        localized: "lists.sheet.create.title", defaultValue: "New List", table: "Localizable", bundle: LorvexL10n.bundle
      )
    ) {
      ListSheetHeader(draft: draft, idPrefix: "createList")
    } footer: {
      DraftSheetFooter(
        idPrefix: "createList",
        confirmTitle: String(
          localized: "lists.sheet.create.confirm", defaultValue: "Create", table: "Localizable",
          bundle: LorvexL10n.bundle),
        confirmAccessibilityLabel: String(
          localized: "lists.create.a11y", defaultValue: "Create List", table: "Localizable", bundle: LorvexL10n.bundle),
        isConfirmDisabled: draft.saveState.isSubmitted || draft.trimmedName.isEmpty,
        holdsWriting: draft.holdsWriting,
        cancel: { isPresented = false }
      ) {
        Task { await createAndOpenList() }
      }
    }
    // A sheet whose draft is saving or saved takes no more input, so it stays
    // as it was while it slides away.
    .disabled(draft.saveState.isSubmitted)
    .interactiveDismissDisabled(draft.saveState.isSubmitted)
    .lorvexSheetErrorAlert(store)
  }

  func createAndOpenList() async {
    guard isPresented, let listID = await store.createList(from: draft), isPresented else { return }
    isPresented = false
    store.openTaskListScope(listID)
  }
}
