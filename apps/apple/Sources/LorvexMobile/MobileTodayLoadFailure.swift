import LorvexCore
import SwiftUI

/// Today when it could not be read and there is no earlier day to keep on
/// screen: the reason and a retry, in place of a day that would say nothing is
/// planned.
struct MobileTodayLoadFailure: View {
  let message: String
  let retry: () async -> Void

  var body: some View {
    List {
      Section {
        MobileEmptyState(
          icon: "exclamationmark.triangle", tint: LorvexDesign.Palette.warning,
          title: String(
            localized: "today.load_failed.title", defaultValue: "Couldn’t Load Today",
            table: "Localizable", bundle: MobileL10n.bundle),
          message: message)
        Button(
          String(
            localized: "common.try_again", defaultValue: "Try Again",
            table: "Localizable", bundle: MobileL10n.bundle)
        ) { Task { await retry() } }
        .accessibilityIdentifier("today.loadFailure.retry")
      }
    }
    // The page goes while the retry runs, and with it the task of its own refresh.
    .refreshable { await Task { await retry() }.value }
    .accessibilityIdentifier("today.loadFailure")
  }
}
