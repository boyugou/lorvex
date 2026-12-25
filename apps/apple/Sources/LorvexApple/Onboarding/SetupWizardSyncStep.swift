import LorvexCore
import SwiftUI

/// The iCloud sync page. Sync is off until someone turns it on; Turn On does
/// what the Settings picker does (sync starts at once), and Not Now returns to
/// the welcome page with sync off. Its points answer what a person weighs before turning it on:
/// what it does, where the data lives, and whether the choice is final.
struct CloudSyncStep: View {
  let store: AppStore
  let settings: AppSettingsStore
  let onDecline: () -> Void
  let onSync: () -> Void

  var body: some View {
    VStack(spacing: LorvexDesign.Spacing.s) {
      LorvexScrollView {
        LorvexSyncIntroduction(
          minutes: store.nowMinutesInProductDay ?? 720,
          devices: String(
            localized: "setup.sync.devices.detail",
            defaultValue: "Your tasks, lists, and habits stay in step on your Mac, iPhone, and iPad.",
            table: "Localizable", bundle: LorvexL10n.bundle),
          turnOff: String(
            localized: "setup.sync.off.detail",
            defaultValue: "Turn syncing off anytime in Settings. Your data stays on this Mac.",
            table: "Localizable", bundle: LorvexL10n.bundle)
        )
        .frame(maxWidth: 420)
        .padding(.top, LorvexDesign.Spacing.l)
        .padding(.bottom, LorvexDesign.Spacing.s)
        .frame(maxWidth: .infinity)
      }

      HStack(spacing: LorvexDesign.Spacing.m) {
        Button(
          String(localized: "setup.not_now", defaultValue: "Not Now", table: "Localizable", bundle: LorvexL10n.bundle),
          action: onDecline
        )
        .buttonStyle(.borderless)
        .accessibilityIdentifier("setup.sync.notNow")
        Button(
          String(
            localized: "setup.sync.turn_on", defaultValue: "Turn On iCloud Sync", table: "Localizable",
            bundle: LorvexL10n.bundle)
        ) {
          store.turnOnCloudSync(settings: settings)
          onSync()
        }
        .buttonStyle(LorvexWorkButtonStyle())
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("setup.sync.turnOn")
      }
      .padding(.horizontal, LorvexDesign.Spacing.l)
      .padding(.bottom, LorvexDesign.Spacing.l)
    }
  }
}
