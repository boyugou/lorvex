import SwiftUI

extension View {
  /// Every question and message `store` can raise: which part of a repeating task to cancel,
  /// whether to delete for good, the day to hide a task until, and why something failed. SwiftUI
  /// presents them only on the window that mounts them, so the root of every window that acts on a
  /// store mounts all of them. Without them a menu command asks nothing and does nothing, and a
  /// failed save says nothing.
  func lorvexStoreDialogs(_ store: AppStore) -> some View {
    lorvexRecurringCancelDialog(store)
      .lorvexPermanentDeleteDialog(store)
      .lorvexSnoozeDaySheet(store)
      .lorvexErrorAlert(store)
  }
}
