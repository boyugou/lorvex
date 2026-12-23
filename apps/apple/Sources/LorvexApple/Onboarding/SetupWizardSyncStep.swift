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
    SetupWizardPage(
      systemImage: "icloud",
      title: LocalizedStringResource(
        "setup.sync.title", defaultValue: "Sync with iCloud", table: "Localizable", bundle: LorvexL10n.bundle)
    ) {
      SetupWizardFeatureList {
        SetupWizardFeatureRow(
          systemImage: "laptopcomputer.and.iphone",
          title: LocalizedStringResource(
            "setup.sync.devices.title", defaultValue: "The same on every device", table: "Localizable",
            bundle: LorvexL10n.bundle),
          detail: LocalizedStringResource(
            "setup.sync.devices.detail",
            defaultValue: "Your tasks, lists, and habits stay in step on your Mac, iPhone, and iPad.",
            table: "Localizable", bundle: LorvexL10n.bundle))
        SetupWizardFeatureRow(
          systemImage: "lock.icloud",
          title: LocalizedStringResource(
            "setup.sync.private.title", defaultValue: "Private to you", table: "Localizable", bundle: LorvexL10n.bundle),
          detail: LocalizedStringResource(
            "setup.sync.private.detail",
            defaultValue: "Stored encrypted in your own iCloud account. Lorvex has no server of its own.",
            table: "Localizable", bundle: LorvexL10n.bundle))
        SetupWizardFeatureRow(
          systemImage: "switch.2",
          title: LocalizedStringResource(
            "setup.sync.off.title", defaultValue: "Off whenever you like", table: "Localizable",
            bundle: LorvexL10n.bundle),
          detail: LocalizedStringResource(
            "setup.sync.off.detail", defaultValue: "Turn syncing off anytime in Settings. Your data stays on this Mac.",
            table: "Localizable", bundle: LorvexL10n.bundle))
      }
    } actions: {
      Button(
        String(localized: "setup.not_now", defaultValue: "Not Now", table: "Localizable", bundle: LorvexL10n.bundle),
        action: onDecline
      )
      .accessibilityIdentifier("setup.sync.notNow")
      SetupWizardPrimaryButton(
        String(
          localized: "setup.sync.turn_on", defaultValue: "Turn On iCloud Sync", table: "Localizable",
          bundle: LorvexL10n.bundle)
      ) {
        store.turnOnCloudSync(settings: settings)
        onSync()
      }
      .accessibilityIdentifier("setup.sync.turnOn")
    }
  }
}
