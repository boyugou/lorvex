import LorvexCore
import SwiftUI

struct MobileStoreEditListSheet: View {
  let list: LorvexList
  @Bindable var store: MobileStore
  @Binding var isPresented: Bool
  /// Set when the save succeeds, so the sheet keeps its spinner and its
  /// disabled button while it slides away instead of offering a second save.
  @State private var saved = false

  var body: some View {
    NavigationStack {
      Form {
        Section {
          MobileListSheetHeader(store: store, idPrefix: "mobileEditList", submit: submit)
        }
      }
      .mobileSheetTitle(
        String(
          localized: "sheet.edit_list", defaultValue: "Edit List", table: "Localizable",
          bundle: MobileL10n.bundle)
      )
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          MobileDraftCancelButton(
            requiresConfirmation: { store.listDraft.requiresDiscardConfirmation },
            discard: { isPresented = false }
          )
          .disabled(store.isUpdatingList || saved)
          .accessibilityIdentifier("mobileEditList.cancel")
        }

        ToolbarItem(placement: .confirmationAction) {
          Button {
            submit()
          } label: {
            if store.isUpdatingList || saved {
              ProgressView().tint(.white)
            } else {
              Text(
                String(
                  localized: "common.save", defaultValue: "Save", table: "Localizable",
                  bundle: MobileL10n.bundle))
            }
          }
          .mobileProminentToolbarButtonStyle()
          .disabled(!store.canUpdateListDraft || saved)
          .accessibilityIdentifier("mobileEditList.confirm")
        }
      }
    }
    .interactiveDismissDisabled(store.listDraft.hasUnsavedChanges)
    // List editor detents: medium + large for quick naming or full descriptions.
    .mobileCompactEditorSheetPresentation()
  }

  private func submit() {
    guard !saved else { return }
    Task {
      let updated = await store.updateList(list)
      if updated {
        saved = true
        isPresented = false
      }
    }
  }
}
