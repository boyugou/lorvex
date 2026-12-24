import LorvexCore
import SwiftUI

/// Settings → Reset: erase this device's Lorvex data and return it to a
/// first-launch state. Sits at the bottom of Settings, where the system puts its
/// own erase actions, and states in the section footer that the iCloud copy is a
/// separate action so the choice is informed before the sheet even opens.
struct MobileStoreLocalDataResetSection: View {
  @Bindable var store: MobileStore
  @State private var showResetConfirmation = false
  @State private var resetInProgress = false
  @State private var resetErrorMessage: String?

  var body: some View {
    Section {
      if resetInProgress || store.isLocalDataResetRunning {
        MobileErasureProgress(
          message: String(
            localized: "settings.reset_device.progress", defaultValue: "Erasing local Lorvex data…",
            table: "Localizable", bundle: MobileL10n.bundle)
        )
        .accessibilityIdentifier("mobileSettings.resetDevice.progress")
      } else {
        Button(role: .destructive) {
          showResetConfirmation = true
        } label: {
          Label(
            String(
              localized: "settings.reset_device.title",
              defaultValue: "Erase Local Lorvex Data…",
              table: "Localizable", bundle: MobileL10n.bundle),
            systemImage: "arrow.counterclockwise.circle")
        }
        .mobileDestructiveRowStyle()
        .disabled(
          store.isSettingCloudSyncMode
            || store.isDataImportRunning || store.isCloudDataDeletionRunning
        )
        .accessibilityIdentifier("mobileSettings.resetDevice")
        // Attached to the button itself: on the enclosing Section the sheet did not
        // open on the row's first tap.
        .sheet(isPresented: $showResetConfirmation) {
          MobileDestructiveConfirmationSheet(
            systemImage: "internaldrive",
            title: String(
              localized: "settings.reset_device.confirm.title",
              defaultValue: "Erase local Lorvex data?", table: "Localizable",
              bundle: MobileL10n.bundle),
            message: String(
              localized: "settings.reset_device.confirm.message",
              defaultValue:
                "All Lorvex data and settings on this device will be permanently erased. Anything synced to iCloud stays there. Turn sync back on to download it again.",
              table: "Localizable", bundle: MobileL10n.bundle),
            confirmTitle: String(
              localized: "settings.reset_device.confirm.action", defaultValue: "Erase Local Data",
              table: "Localizable", bundle: MobileL10n.bundle),
            accessibilityIdentifierPrefix: "mobileSettings.resetDevice.confirm"
          ) {
            resetInProgress = true
            resetErrorMessage = nil
            Task {
              resetErrorMessage = await store.performLocalDataReset()
              resetInProgress = false
            }
          }
        }
      }

      if let resetErrorMessage {
        Text(resetErrorMessage)
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.error))
          .accessibilityIdentifier("mobileSettings.resetDevice.error")
      }
    } header: {
      Text(
        String(
          localized: "settings.section.reset_device", defaultValue: "Reset",
          table: "Localizable", bundle: MobileL10n.bundle))
    } footer: {
      Text(
        String(
          localized: "settings.reset_device.footer",
          defaultValue:
            "Erases all Lorvex data and settings on this device. It doesn’t touch iCloud — use Delete iCloud Data for that.",
          table: "Localizable", bundle: MobileL10n.bundle)
      )
      .accessibilityIdentifier("mobileSettings.resetDevice.footer")
    }
  }
}
