import LorvexCore
import SwiftUI

extension EnvironmentValues {
  /// The store whose errors the open sheets show, or nil outside the app's shell. A sheet has the
  /// environment of the place it is attached at, so the shell sets this below its last sheet.
  @Entry var mobileErrorStore: MobileStore?
}

extension View {
  /// Shows ``MobileStore/errorMessage`` in an alert on the app's shell, and lets every sheet above
  /// it do so in its place (``mobileSheetErrorAlert()``).
  func mobileErrorAlert(_ store: MobileStore) -> some View {
    modifier(MobileErrorAlert(store: store, sheet: nil))
  }

  /// Shows the store's error on the sheet that mounts it. The page under a sheet closes the sheet to
  /// present an alert of its own, and what was written there is gone. ``mobileSheetTitle(_:)`` mounts
  /// it already.
  func mobileSheetErrorAlert() -> some View {
    modifier(MobileSheetErrorAlert())
  }
}

private struct MobileSheetErrorAlert: ViewModifier {
  @Environment(\.mobileErrorStore) private var store
  @State private var id = UUID()

  func body(content: Content) -> some View {
    if let store {
      content
        .modifier(MobileErrorAlert(store: store, sheet: id))
        .onAppear { store.sheetsShowingErrors.append(id) }
        .onDisappear { store.sheetsShowingErrors.removeAll { $0 == id } }
    } else {
      content
    }
  }
}

private struct MobileErrorAlert: ViewModifier {
  let store: MobileStore
  /// The sheet the alert belongs to, or nil for the shell.
  let sheet: UUID?

  func body(content: Content) -> some View {
    content.alert(
      String(
        localized: "error.title", defaultValue: "Something went wrong", table: "Localizable",
        bundle: MobileL10n.bundle),
      isPresented: Binding(
        get: { store.errorMessage != nil && store.sheetsShowingErrors.last == sheet },
        set: { if !$0 { store.errorMessage = nil } })
    ) {
      Button(
        String(
          localized: "common.ok", defaultValue: "OK", table: "Localizable",
          bundle: MobileL10n.bundle), role: .cancel
      ) { store.errorMessage = nil }
    } message: {
      if let message = store.errorMessage {
        Text(message)
      }
    }
  }
}
