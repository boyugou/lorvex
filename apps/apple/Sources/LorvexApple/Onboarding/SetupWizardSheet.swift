import LorvexCore
import SwiftUI

/// The pages of the first-run sheet.
enum SetupWizardStep: CaseIterable, Sendable {
  case welcome, cloudSync
}

/// The first-run sheet: a first task, an assistant, an existing iCloud plan, or
/// straight into the app. Everything else is offered where it is used: the
/// system calendar on the Calendar page, notifications with the first reminder.
///
/// Hosted via `.sheet(isPresented:)` bound to `!settings.setupCompleted`.
struct SetupWizardSheet: View {
  let store: AppStore
  let settings: AppSettingsStore
  let onDismiss: () -> Void

  @Environment(\.openSettings) private var openSettings
  @State private var draft = LorvexWelcomeDraft()
  @State private var step: SetupWizardStep

  /// The DEBUG preview tour opens it on each `step`.
  init(
    store: AppStore,
    settings: AppSettingsStore,
    step: SetupWizardStep = .welcome,
    onDismiss: @escaping () -> Void
  ) {
    self.store = store
    self.settings = settings
    self.onDismiss = onDismiss
    _step = State(initialValue: step)
  }

  var body: some View {
    page
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .transition(.opacity)
      .frame(width: 540, height: step == .welcome ? 340 : 480)
  }

  @ViewBuilder
  private var page: some View {
    switch step {
    case .welcome:
      LorvexScrollView {
        LorvexTodayTaskForm(
          welcome: .init(
            draft: $draft,
            discardTitle: String(
              localized: "memory.composer.discard_title", defaultValue: "Discard unsaved changes?",
              table: "Localizable", bundle: LorvexL10n.bundle),
            discard: String(
              localized: "memory.composer.discard", defaultValue: "Discard", table: "Localizable",
              bundle: LorvexL10n.bundle),
            context: TodayCalmCopy.dateLine(logicalDay: store.logicalTodayDateString),
            assistant: (Self.connectAssistantTitle, connectAssistant), sync: { show(.cloudSync) }, skip: finish)
        ) { title in
          try await store.addTaskForToday(title)
          store.selection = .today
          finish()
        }
        .padding(LorvexDesign.Spacing.xl)
        .frame(maxWidth: 484)
      }
    case .cloudSync:
      CloudSyncStep(store: store, settings: settings, onDecline: { show(.welcome) }, onSync: didRequestSync)
    }
  }

  static var connectAssistantTitle: String {
    String(
      localized: "setup.done.connect_assistant", defaultValue: "Connect an Assistant…",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }

  private func connectAssistant() {
    store.requestedSettingsCategory = .mcpHost
    finish()
    openSettings()
  }

  private func finish() {
    settings.setupCompleted = true
    onDismiss()
  }

  private func didRequestSync() {
    switch draft.didRequestSync() {
    case .resumeDraft: show(.welcome)
    case .finish: finish()
    }
  }

  private func show(_ step: SetupWizardStep) {
    lorvexAnimated(LorvexDesign.Motion.page) { self.step = step }
  }
}
