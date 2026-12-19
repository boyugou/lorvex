#if DEBUG
  import Foundation
  import LorvexCore

  extension LorvexAppleBootstrap {
    /// The full app store, but over a seeded in-memory core, or under
    /// `-uiPreviewEmptyStore` an empty one: the app as someone sees it before
    /// they have added anything. `AppStore(core:)` defaults every other
    /// dependency to a no-op — no CloudKit coordinator, no EventKit, no-op
    /// schedulers/publishers — which is exactly what the snapshot dump uses;
    /// here the scene body renders the live windows instead of exiting. The
    /// sample content is written in the language the interface runs in, so a
    /// tour launched with `-AppleLanguages (zh-Hans)` captures Chinese tasks.
    @MainActor
    static func makeUIPreviewStore() -> AppStore {
      if LorvexUIPreview.usesEmptyStore {
        return AppStore(
          core: LorvexPreviewCoreFactory.makeUIPreviewEmptyBlocking(), defaults: LorvexUIPreview.previewDefaults)
      }
      let core = LorvexPreviewCoreFactory.makeUIPreviewSeededBlocking(
        todaySchedule: true,
        plannedDay: CommandLine.arguments.contains("-uiPreviewPlannedDay"),
        untimed: CommandLine.arguments.contains("-uiPreviewUntimed"),
        dayState: LorvexPreviewDayState.requested,
        stress: LorvexStressSeed.isRequested,
        text: LorvexSampleText(language: .running))
      return AppStore(core: core, defaults: LorvexUIPreview.previewDefaults)
    }

    /// Ephemeral settings for `--ui-preview`: ``LorvexUIPreview/previewDefaults``
    /// wiped on each launch, so the preview never reads or writes the user's
    /// real settings, with onboarding pre-completed so the setup wizard doesn't
    /// block the workspace under capture.
    @MainActor
    static func makeUIPreviewSettings() -> AppSettingsStore {
      let suite = LorvexUIPreview.previewDefaultsSuiteName
      let defaults = LorvexUIPreview.previewDefaults
      defaults.removePersistentDomain(forName: suite)
      let settings = AppSettingsStore(defaults: defaults)
      settings.setupCompleted = true
      if let appearance = LorvexUIPreview.forcedAppearance {
        settings.appearance = appearance
      }
      return settings
    }
  }
#endif
