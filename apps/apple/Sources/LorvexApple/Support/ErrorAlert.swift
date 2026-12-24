import SwiftUI

extension View {
  /// Presents `AppStore.errorMessage` as a modal error alert on the window that
  /// mounts it. Like ``lorvexRecurringCancelDialog(_:)``, a SwiftUI `alert`
  /// only presents on its host window, so every scene root that drives a store
  /// must mount this: the main/workspace store for shared windows, and each
  /// per-window store for detached task/list windows. Without it, a failed
  /// mutation in a detached window sets `errorMessage` with no visible
  /// feedback.
  func lorvexErrorAlert(_ store: AppStore) -> some View {
    modifier(LorvexErrorAlertModifier(store: store, isSheet: false))
  }

  /// Presents `AppStore.errorMessage` on the sheet that mounts it. A window
  /// cannot show its own alert before its sheet closes, so a sheet that stays
  /// open after a failed save has to say why itself. The window leaves the
  /// error to the sheet until then.
  func lorvexSheetErrorAlert(_ store: AppStore) -> some View {
    modifier(LorvexErrorAlertModifier(store: store, isSheet: true))
  }
}

private struct LorvexErrorAlertModifier: ViewModifier {
  @Bindable var store: AppStore
  let isSheet: Bool

  private var isPresented: Binding<Bool> {
    Binding(
      get: { store.errorMessage != nil && (isSheet || store.sheetsShowingErrors == 0) },
      set: { if !$0 { store.errorMessage = nil } }
    )
  }

  func body(content: Content) -> some View {
    content.alert(
      String(localized: "common.error", defaultValue: "Error", table: "Localizable", bundle: LorvexL10n.bundle),
      isPresented: isPresented
    ) {
      Button(String(localized: "common.ok", defaultValue: "OK", table: "Localizable", bundle: LorvexL10n.bundle)) {
        store.errorMessage = nil
      }
    } message: {
      Text(store.errorMessage ?? "")
    }
    .onAppear { if isSheet { store.sheetsShowingErrors += 1 } }
    .onDisappear { if isSheet { store.sheetsShowingErrors -= 1 } }
  }
}
