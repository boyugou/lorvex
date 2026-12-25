import LorvexCore
import SwiftUI

/// First launch offers a task on Today, an existing iCloud plan, or the
/// workspace. Everything else is offered where it is used: the system calendar
/// on the Calendar tab, notifications with the first reminder.
///
/// iCloud sync is off until someone turns it on, so the sync page asks: Turn
/// On runs `turnOnCloudSync` (the same transition Settings runs) without
/// waiting for it, and Not Now returns to the welcome page with sync off.
///
/// Reads and writes `setupCompleted` directly to `UserDefaults.standard` using
/// the same key the macOS `AppSettingsStore` uses, so the flag is shared when
/// both targets target the same defaults suite.
public struct MobileSetupWizard: View {
  /// The wizard's pages.
  private enum Step: CaseIterable {
    case welcome, cloudSync
  }

  @State private var draft = LorvexWelcomeDraft()
  @State private var step: Step
  /// The height of the welcome page's content, which its card fits.
  @State private var welcomeHeight: CGFloat = 380
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.dismiss) private var dismiss
  @Environment(\.verticalSizeClass) private var heightClass
  @State private var syncHeight: CGFloat = 720

  private var detents: Set<PresentationDetent> {
    if dynamicTypeSize.isAccessibilitySize || heightClass == .compact { return [.large] }
    return [.height(step == .welcome ? welcomeHeight : syncHeight), .large]
  }

  private let preferences: MobileSetupPreferences
  /// Turns iCloud sync on. Returns at once; the transition runs on its own and
  /// reports its progress in Settings.
  private let turnOnCloudSync: () -> Void
  /// Called after the wizard finishes or is skipped, once
  /// `setupCompleted` has been persisted. Lets the host store lift its own
  /// reminder-authorization hold (`MobileStore.isSetupCompleted`) and re-plan
  /// immediately instead of waiting for the next unrelated refresh.
  private let store: MobileStore
  private let onComplete: () -> Void

  public init(
    store: MobileStore,
    defaults: UserDefaults = .standard,
    turnOnCloudSync: @escaping () -> Void,
    onComplete: @escaping () -> Void = {}
  ) {
    self.store = store
    self.preferences = MobileSetupPreferences(defaults: defaults)
    self.turnOnCloudSync = turnOnCloudSync
    self.onComplete = onComplete
    _step = State(initialValue: Self.launchStep)
  }

  /// The page the wizard opens on: the welcome page, or in a DEBUG build the
  /// page named by the `-lorvexSetupStep <welcome|cloudSync>` launch
  /// argument, so a screenshot can show either page.
  private static var launchStep: Step {
    #if DEBUG
      let arguments = CommandLine.arguments
      if let index = arguments.firstIndex(of: "-lorvexSetupStep"),
        arguments.indices.contains(index + 1),
        let step = Step.allCases.first(where: { "\($0)" == arguments[index + 1] })
      {
        return step
      }
    #endif
    return .welcome
  }

  public var body: some View {
    Group {
      switch step {
      case .welcome: welcome
      case .cloudSync: cloudSync
      }
    }
    .presentationSizing(SetupPresentationSize(largeText: dynamicTypeSize.isAccessibilitySize))
    .mobileSystemContentMargins()
    .presentationDetents(detents)
    // The system's glass lets Today's rows show through behind the field.
    .presentationBackground(.thickMaterial)
  }

  private var welcome: some View {
    ScrollView {
      LorvexTodayTaskForm(
        welcome: .init(
          draft: $draft,
          discardTitle: String(
            localized: "capture.discard_title", defaultValue: "Discard unsaved changes?", table: "Localizable",
            bundle: MobileL10n.bundle),
          discard: String(
            localized: "capture.discard", defaultValue: "Discard", table: "Localizable", bundle: MobileL10n.bundle),
          context: LorvexProductMetadata.mobileAppDisplayName,
          sync: { show(.cloudSync) }, skip: finish)
      ) { title in
        try await store.addTaskForToday(title)
        store.selectedTab = .today
        store.routePath = []
        finish()
      }
      .frame(maxWidth: 440)
      .padding(LorvexDesign.Spacing.xl)
      .frame(maxWidth: .infinity)
      .onGeometryChange(for: CGFloat.self) {
        $0.size.height
      } action: {
        welcomeHeight = $0
      }
    }
    .scrollBounceBehavior(.basedOnSize)
  }

  /// Measure the explanation and its actions together. Even at the standard
  /// text size a translated paragraph can run under a pinned footer on a small phone.
  private var cloudSync: some View {
    ScrollView {
      VStack(spacing: 0) {
        LorvexSyncIntroduction(
          minutes: store.nowMinutesInProductDay ?? 720,
          devices: String(
            localized: "setup.sync.devices.detail",
            defaultValue: "Your tasks, lists, and habits stay in step on iPhone, iPad, and Mac.",
            table: "Localizable", bundle: MobileL10n.bundle),
          turnOff: String(
            localized: "setup.sync.off.detail",
            defaultValue: "Turn syncing off anytime in Settings. Your data stays on this device.",
            table: "Localizable", bundle: MobileL10n.bundle)
        )
        .frame(maxWidth: 440)
        .padding(.horizontal, LorvexDesign.Spacing.l)
        .padding(.top, LorvexDesign.Spacing.l)
        .padding(.bottom, LorvexDesign.Spacing.s)
        syncActions
      }
      .frame(maxWidth: .infinity)
      .onGeometryChange(for: CGFloat.self) {
        $0.size.height
      } action: {
        syncHeight = $0
      }
    }
    .scrollBounceBehavior(.basedOnSize)
  }

  private var syncActions: some View {
    VStack(spacing: LorvexDesign.Spacing.xs) {
      Button {
        turnOnCloudSync()
        didRequestSync()
      } label: {
        Text(
          String(
            localized: "setup.sync.turn_on", defaultValue: "Turn On iCloud Sync", table: "Localizable",
            bundle: MobileL10n.bundle)
        )
        .frame(maxWidth: .infinity, minHeight: LorvexDesign.setupTarget - 2 * LorvexDesign.Spacing.xs)
      }
      .buttonStyle(LorvexWorkButtonStyle())
      .accessibilityIdentifier("setup.sync.turnOn")
      // A borderless button answers taps only inside its label's shape.
      Button {
        show(.welcome)
      } label: {
        Text(
          String(localized: "setup.not_now", defaultValue: "Not Now", table: "Localizable", bundle: MobileL10n.bundle)
        )
        .frame(maxWidth: .infinity, minHeight: LorvexDesign.setupTarget)
        .contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
      .accessibilityIdentifier("setup.sync.notNow")
    }
    .multilineTextAlignment(.center)
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: 440)
    .padding(.horizontal, LorvexDesign.Spacing.l)
    .padding(.vertical, LorvexDesign.Spacing.m)
    .frame(maxWidth: .infinity)
  }

  private func didRequestSync() {
    switch draft.didRequestSync() {
    case .resumeDraft: show(.welcome)
    case .finish: finish()
    }
  }

  private func show(_ step: Step) {
    lorvexAnimated(LorvexDesign.Motion.page) { self.step = step }
  }

  /// Both completing an action and explicitly skipping finish setup.
  private func finish() {
    preferences.complete()
    onComplete()
    dismiss()
  }
}

/// A larger page gives the returning-plan action room at accessibility sizes.
/// Switching sizing proposals keeps the text field and its draft mounted.
private struct SetupPresentationSize: PresentationSizing {
  var largeText: Bool

  func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
    if largeText { return PagePresentationSizing.page.proposedSize(for: root, context: context) }
    return AutomaticPresentationSizing.automatic.proposedSize(for: root, context: context)
  }
}
