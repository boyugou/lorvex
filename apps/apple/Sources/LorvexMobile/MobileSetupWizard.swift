import LorvexCore
import SwiftUI
import UserNotifications

/// First launch offers a task on Today, an existing iCloud plan, or the
/// workspace. Deferring sync in its setup opens the optional permissions guide.
///
/// iCloud sync is off until someone turns it on, so the sync page asks: Turn
/// On runs `turnOnCloudSync` (the same transition Settings runs) without
/// waiting for it, and Not Now leaves sync off.
///
/// Reads and writes `setupCompleted` directly to `UserDefaults.standard` using
/// the same key the macOS `AppSettingsStore` uses, so the flag is shared when
/// both targets target the same defaults suite.
public struct MobileSetupWizard: View {
  /// The wizard's pages, in order.
  private enum Step: Int, CaseIterable {
    case welcome, cloudSync, notifications, done
  }

  @State private var step: Step
  @State private var permissionsViewModel = PermissionsStatusViewModel()
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  /// The width of a feature row's symbol column, grown with the text so a
  /// larger symbol still lines the rows' text up.
  @ScaledMetric(relativeTo: .largeTitle) private var featureSymbolColumnWidth: CGFloat = 44
  private let preferences: MobileSetupPreferences
  /// Turns iCloud sync on. Returns at once; the transition runs on its own and
  /// reports its progress in Settings.
  private let turnOnCloudSync: () -> Void
  /// Called after the wizard finishes (Get Started) or is skipped, once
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
  /// page named by the `-lorvexSetupStep <welcome|cloudSync|notifications|done>`
  /// launch argument, so a screenshot can show any page without tapping
  /// through the ones before it.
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
    NavigationStack {
      content
        .navigationTitle(stepTitle)
        #if !os(macOS)
          .navigationBarTitleDisplayMode(.inline)
          .toolbarVisibility(step == .welcome ? .hidden : .visible, for: .navigationBar)
        #endif
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            if step != .done && step != .welcome {
              Button(
                String(localized: "setup.skip", defaultValue: "Skip", table: "Localizable", bundle: MobileL10n.bundle)
              ) { finish() }
            }
          }
        }
    }
    .presentationSizing(SetupPresentationSize(largeText: dynamicTypeSize.isAccessibilitySize))
    .mobileSystemContentMargins()
    .presentationDetents(step == .welcome && !dynamicTypeSize.isAccessibilitySize ? [.medium, .large] : [.large])
  }

  @ViewBuilder
  private var content: some View {
    switch step {
    case .welcome: mobileWelcome
    case .cloudSync: mobileCloudSync
    case .notifications: mobileNotifications
    case .done: mobileDone
    }
  }

  private var stepTitle: String {
    switch step {
    case .welcome:
      String(localized: "setup.step.welcome", defaultValue: "Welcome", table: "Localizable", bundle: MobileL10n.bundle)
    case .cloudSync:
      String(localized: "setup.step.sync", defaultValue: "iCloud Sync", table: "Localizable", bundle: MobileL10n.bundle)
    case .notifications:
      String(
        localized: "setup.step.notifications", defaultValue: "Notifications", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .done:
      String(localized: "setup.step.ready", defaultValue: "Ready", table: "Localizable", bundle: MobileL10n.bundle)
    }
  }

  // MARK: - Steps

  private var mobileWelcome: some View {
    ScrollView {
      LorvexTodayTaskForm(
        welcome: .init(
          context: LorvexProductMetadata.mobileAppDisplayName,
          sync: advance, skip: finish)
      ) { title in
        try await store.addTaskForToday(title)
        store.selectedTab = .today
        store.routePath = []
        finish()
      }
      .frame(maxWidth: 440)
      .padding(LorvexDesign.Spacing.xl)
      .frame(maxWidth: .infinity)
    }
  }

  private var mobileCloudSync: some View {
    setupPage(
      systemImage: "icloud",
      iconTint: .accentColor,
      title: Text(
        String(
          localized: "setup.sync.title", defaultValue: "Sync with iCloud", table: "Localizable",
          bundle: MobileL10n.bundle))
    ) {
      featureRow(
        systemImage: "laptopcomputer.and.iphone",
        title: String(
          localized: "setup.sync.devices.title", defaultValue: "The same on every device", table: "Localizable",
          bundle: MobileL10n.bundle),
        detail: String(
          localized: "setup.sync.devices.detail",
          defaultValue: "Your tasks, lists, and habits stay in step on iPhone, iPad, and Mac.", table: "Localizable",
          bundle: MobileL10n.bundle))
      featureRow(
        systemImage: "lock.icloud",
        title: String(
          localized: "setup.sync.private.title", defaultValue: "Private to you", table: "Localizable",
          bundle: MobileL10n.bundle),
        detail: String(
          localized: "setup.sync.private.detail",
          defaultValue: "Stored encrypted in your own iCloud account. Lorvex has no server of its own.",
          table: "Localizable", bundle: MobileL10n.bundle))
      featureRow(
        systemImage: "switch.2",
        title: String(
          localized: "setup.sync.off.title", defaultValue: "Off whenever you like", table: "Localizable",
          bundle: MobileL10n.bundle),
        detail: String(
          localized: "setup.sync.off.detail",
          defaultValue: "Turn syncing off anytime in Settings. Your data stays on this device.", table: "Localizable",
          bundle: MobileL10n.bundle))
    }
    .setupFooter {
      actionStack {
        primaryButton(
          String(
            localized: "setup.sync.turn_on", defaultValue: "Turn On iCloud Sync", table: "Localizable",
            bundle: MobileL10n.bundle)
        ) {
          turnOnCloudSync()
          finish()
        }
        .accessibilityIdentifier("setup.sync.turnOn")
      } secondary: {
        secondaryButton(notNowLabel, action: advance)
          .accessibilityIdentifier("setup.sync.notNow")
      }
    }
  }

  /// The notifications page. Asking here, during onboarding, settles the
  /// decision, so the first reminder re-plan (`MobileStore.rescheduleReminders`)
  /// finds it made instead of raising the system's one-time prompt from a
  /// background refresh. Allow Notifications raises that prompt and moves on
  /// once it is answered. The system asks only once, so when the decision was
  /// made before the page opened, the page states it under the explanation
  /// and offers Continue (and, when notifications are off, Open Settings).
  private var mobileNotifications: some View {
    setupPage(
      systemImage: "bell.badge",
      iconTint: .accentColor,
      title: Text(
        String(
          localized: "setup.notifications.title", defaultValue: "Get Task Reminders", table: "Localizable",
          bundle: MobileL10n.bundle))
    ) {
      featureRow(
        systemImage: "clock",
        title: String(
          localized: "setup.notifications.due.title", defaultValue: "Reminders on time", table: "Localizable",
          bundle: MobileL10n.bundle),
        detail: String(
          localized: "setup.notifications.due.detail",
          defaultValue: "Lorvex notifies you when a task’s reminder is due.", table: "Localizable",
          bundle: MobileL10n.bundle))
      featureRow(
        systemImage: "hand.tap",
        title: String(
          localized: "setup.notifications.act.title", defaultValue: "Act from the notification", table: "Localizable",
          bundle: MobileL10n.bundle),
        detail: String(
          localized: "setup.notifications.act.detail",
          defaultValue:
            "Complete the task, snooze it for an hour, or defer it to tomorrow right from the notification.",
          table: "Localizable", bundle: MobileL10n.bundle))
      featureRow(
        systemImage: "gearshape",
        title: String(
          localized: "setup.notifications.change.title", defaultValue: "Yours to change", table: "Localizable",
          bundle: MobileL10n.bundle),
        detail: String(
          localized: "setup.notifications.change.detail", defaultValue: "You can change this anytime in Settings.",
          table: "Localizable", bundle: MobileL10n.bundle))
      notificationsAnswer
        .frame(maxWidth: .infinity)
    }
    .task { await permissionsViewModel.refresh() }
    .setupFooter {
      notificationsActions
    }
  }

  @ViewBuilder
  private var notificationsAnswer: some View {
    switch permissionsViewModel.notificationsStatus {
    case .authorized, .provisional:
      Label(
        String(
          localized: "setup.notifications.on", defaultValue: "Notifications are on.", table: "Localizable",
          bundle: MobileL10n.bundle),
        systemImage: "checkmark.circle.fill"
      )
      .font(LorvexDesign.Typography.secondaryText.weight(.medium))
      .foregroundStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.success))
    case .denied:
      Label(
        String(
          localized: "setup.notifications.off", defaultValue: "Notifications are off for Lorvex.", table: "Localizable",
          bundle: MobileL10n.bundle),
        systemImage: "bell.slash"
      )
      .font(LorvexDesign.Typography.secondaryText.weight(.medium))
      .foregroundStyle(.secondary)
    case .notDetermined, .unknown:
      EmptyView()
    }
  }

  @ViewBuilder
  private var notificationsActions: some View {
    switch permissionsViewModel.notificationsStatus {
    case .notDetermined, .unknown:
      actionStack {
        primaryButton(
          String(
            localized: "setup.notifications.allow", defaultValue: "Allow Notifications", table: "Localizable",
            bundle: MobileL10n.bundle)
        ) {
          Task { await requestNotifications() }
        }
        .accessibilityIdentifier("setup.notifications.allow")
      } secondary: {
        secondaryButton(notNowLabel, action: advance)
          .accessibilityIdentifier("setup.notifications.notNow")
      }
    case .authorized, .provisional:
      actionStack { continueButton }
    case .denied:
      actionStack {
        continueButton
      } secondary: {
        secondaryButton(
          String(
            localized: "permissions.open_settings", defaultValue: "Open Settings", table: "Localizable",
            bundle: MobileL10n.bundle)
        ) {
          openURL(LorvexNotificationSettingsURL.settingsURL)
        }
      }
    }
  }

  private var mobileDone: some View {
    setupPage(
      systemImage: "checkmark.seal.fill",
      iconTint: LorvexDesign.Palette.success,
      title: Text(
        String(
          localized: "setup.done.title", defaultValue: "You’re ready.", table: "Localizable", bundle: MobileL10n.bundle)
      )
    ) {
      featureRow(
        systemImage: "plus.circle",
        title: String(
          localized: "setup.done.capture.title", defaultValue: "Capture it yourself", table: "Localizable",
          bundle: MobileL10n.bundle),
        detail: String(
          localized: "setup.done.capture.detail", defaultValue: "Tap ＋ on any tab to add a task.", table: "Localizable",
          bundle: MobileL10n.bundle))
      featureRow(
        systemImage: "sparkles",
        title: String(
          localized: "setup.done.assistant.title", defaultValue: "Or let your assistant add it", table: "Localizable",
          bundle: MobileL10n.bundle),
        detail: String(
          localized: "setup.done.assistant.detail",
          defaultValue:
            "Connect Claude or another assistant in Lorvex’s settings on your Mac, and it adds tasks and plans your day with you.",
          table: "Localizable", bundle: MobileL10n.bundle))
    }
    .setupFooter {
      actionStack {
        primaryButton(
          String(
            localized: "setup.get_started", defaultValue: "Get Started", table: "Localizable", bundle: MobileL10n.bundle
          )
        ) {
          preferences.complete()
          onComplete()
          dismiss()
        }
      }
    }
  }

  // MARK: - Helpers

  private func advance() {
    lorvexAnimated(LorvexDesign.Motion.page) { step = Step(rawValue: step.rawValue + 1) ?? .done }
  }

  /// Raises the system's notification prompt, then moves on whatever the
  /// answer: either one is the decision the page asks for.
  private func requestNotifications() async {
    _ = try? await UNUserNotificationCenter.current()
      .requestAuthorization(options: [.alert, .sound, .badge])
    await permissionsViewModel.refresh()
    advance()
  }

  /// Both completing an action and explicitly skipping finish setup.
  private func finish() {
    preferences.complete()
    onComplete()
    dismiss()
  }

  /// A page of the wizard: a tinted icon badge and a title anchored at the
  /// top, and under them the page's points as ``featureRow(systemImage:title:detail:)``
  /// rows (the notifications page adds its answer after them). The badge and
  /// the title sit at one height on every page. The content scrolls, so large
  /// text never pushes a row off the screen; the page's `actionStack` lives in
  /// a `safeAreaBar`, so its buttons stay pinned at the bottom and a row that
  /// scrolls beneath them fades out instead of being cut at their edge.
  private func setupPage<Content: View>(
    systemImage: String,
    iconTint: Color,
    title: Text,
    @ViewBuilder content: () -> Content
  ) -> some View {
    ScrollView {
      VStack(spacing: 0) {
        ZStack {
          RoundedRectangle(cornerRadius: LorvexDesign.Radius.card, style: .continuous)
            .fill(iconTint.opacity(0.12))
          Image(systemName: systemImage)
            .resizable()
            .scaledToFit()
            .fontWeight(.semibold)
            .frame(width: 44, height: 44)
            .foregroundStyle(iconTint)
            .accessibilityHidden(true)
        }
        .frame(width: 96, height: 96)

        title
          .font(LorvexDesign.Typography.screenTitle)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.top, LorvexDesign.Spacing.l)

        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.l) {
          content()
        }
        .padding(.top, LorvexDesign.Spacing.xl)
      }
      .frame(maxWidth: 480)
      .padding(.horizontal, LorvexDesign.Spacing.xl)
      .padding(.top, LorvexDesign.Spacing.l)
      .padding(.bottom, LorvexDesign.Spacing.cardPadding)
      .frame(maxWidth: .infinity)
    }
    .scrollBounceBehavior(.basedOnSize)
  }

  /// One point a page makes: a tinted symbol beside a short title and a line
  /// that explains it, read by VoiceOver as one element. The symbol takes its
  /// size from a text style, so it grows with the text, as does its column.
  private func featureRow(systemImage: String, title: String, detail: String) -> some View {
    HStack(spacing: LorvexDesign.Spacing.m) {
      Image(systemName: systemImage)
        .font(LorvexDesign.Typography.screenTitle)
        .fontWeight(.regular)
        .foregroundStyle(.tint)
        .frame(width: featureSymbolColumnWidth)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
        Text(title)
          .font(LorvexDesign.Typography.primaryEmphasis)
        Text(detail)
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }
    .accessibilityElement(children: .combine)
  }

  /// The buttons pinned at the bottom of a page: the main action, and under
  /// it the quieter choice when the page offers one, large and inset from the
  /// screen edges. The second row keeps its height on a page without one, so
  /// the main action sits at the same place on every page.
  private func actionStack<Primary: View, Secondary: View>(
    @ViewBuilder primary: () -> Primary,
    @ViewBuilder secondary: () -> Secondary
  ) -> some View {
    VStack(spacing: LorvexDesign.Spacing.xs) {
      primary()
      secondaryButton(" ", action: {})
        .hidden()
        .accessibilityHidden(true)
        .overlay { secondary() }
    }
    .controlSize(.large)
    .padding(.horizontal)
    .padding(.vertical, LorvexDesign.Spacing.m)
  }

  /// A page's bottom buttons when it offers only its main action.
  private func actionStack<Primary: View>(@ViewBuilder primary: () -> Primary) -> some View {
    actionStack(primary: primary) { EmptyView() }
  }

  /// A page's main action: prominent, the full width of the page.
  private func primaryButton(_ label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(label).frame(maxWidth: .infinity)
    }
    .buttonStyle(.borderedProminent)
  }

  /// The quieter choice under a page's main action, such as declining it. A
  /// borderless button answers taps only inside its label's shape, so the label
  /// is a full-width row 44 points tall instead of the height of its words.
  private func secondaryButton(_ label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(label)
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
  }

  private var continueButton: some View {
    primaryButton(
      String(localized: "setup.continue", defaultValue: "Continue", table: "Localizable", bundle: MobileL10n.bundle),
      action: advance)
  }

  private var notNowLabel: String {
    String(localized: "setup.not_now", defaultValue: "Not Now", table: "Localizable", bundle: MobileL10n.bundle)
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

private extension View {
  @ViewBuilder
  func setupFooter<Footer: View>(@ViewBuilder content: () -> Footer) -> some View {
    if #available(iOS 26, macOS 26, *) {
      safeAreaBar(edge: .bottom, content: content)
    } else {
      safeAreaInset(edge: .bottom, content: content)
    }
  }
}
