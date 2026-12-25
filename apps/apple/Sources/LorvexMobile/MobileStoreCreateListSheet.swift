import SwiftUI

struct MobileStoreCreateListSheet: View {
  @Bindable var store: MobileStore
  @Binding var isPresented: Bool
  var destination: MobileNewListDestination = .openList
  /// Set when the save succeeds, so the sheet keeps its spinner and its
  /// disabled button while it slides away instead of offering a second save.
  @State private var saved = false

  var body: some View {
    NavigationStack {
      Form {
        Section {
          MobileListSheetHeader(
            store: store, idPrefix: "mobileCreateList", focusesNameOnAppear: true, submit: submit)
        }
      }
      .mobileSheetTitle(
        String(
          localized: "sheet.new_list", defaultValue: "New List", table: "Localizable",
          bundle: MobileL10n.bundle)
      )
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          MobileDraftCancelButton(
            requiresConfirmation: { store.listDraft.requiresDiscardConfirmation },
            discard: { isPresented = false }
          )
          .disabled(store.isCreatingList || saved)
          .accessibilityIdentifier("mobileCreateList.cancel")
        }
        ToolbarItem(placement: .confirmationAction) {
          Button {
            submit()
          } label: {
            if store.isCreatingList || saved {
              ProgressView().tint(.white)
            } else {
              Text(
                String(
                  localized: "common.create", defaultValue: "Create", table: "Localizable",
                  bundle: MobileL10n.bundle))
            }
          }
          .mobileProminentToolbarButtonStyle()
          .keyboardShortcut(.return, modifiers: .command)
          .disabled(!store.canCreateListDraft || saved)
          .accessibilityIdentifier("mobileCreateList.confirm")
        }
      }
    }
    .interactiveDismissDisabled(store.isCreatingList || store.listDraft.hasUnsavedChanges)
    // List editor detents: medium + large for quick naming or full descriptions.
    .mobileCompactEditorSheetPresentation()
    .onAppear { store.beginCreateListDraft() }
  }

  private func submit() {
    guard !saved else { return }
    Task {
      let created = await store.createDraftList(destination: destination)
      if created {
        saved = true
        isPresented = false
      }
    }
  }
}
