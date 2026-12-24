import LorvexCloudSync
import LorvexCore
import SwiftUI

public struct LorvexMobileStoreRootView: View {
  @Bindable var store: MobileStore
  /// Persisted app appearance (System/Light/Dark), shared with the Settings
  /// picker via `AppAppearance.preferenceKey`. Drives `preferredColorScheme`.
  @AppStorage(AppAppearance.preferenceKey) private var appearanceRaw = AppAppearance.system.rawValue
  private let setupPreferences: MobileSetupPreferences
  @State private var showSetupWizard = false
  @State private var captureSheetVisible = false
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  public init(
    store: MobileStore,
    setupPreferences: MobileSetupPreferences = MobileSetupPreferences()
  ) {
    self.store = store
    self.setupPreferences = setupPreferences
  }

  public var body: some View {
    tabBarBody
      // A crossing staged by a habit completion floats a celebratory badge above
      // the whole shell, wherever the completion was logged (Today, the Habits
      // workspace, a habit's detail).
      .lorvexMobileMilestoneCelebration(store.milestoneCelebration) {
        lorvexAnimated(LorvexDesign.Motion.standard) { store.milestoneCelebration = nil }
      }
      .lorvexMobileActionBanners(
        receipt: captureSheetVisible ? nil : store.captureReceipt, day: { store.logicalTodayString },
        open: store.openCaptureReceipt,
        dismissReceipt: { receipt in
          if store.captureReceipt?.id == receipt.id { store.captureReceipt = nil }
        },
        undoOffer: store.undoOffer,
        undo: { Task { await store.performUndoOffer() } },
        dismissUndo: { store.dismissUndoOffer() }
      )
      .disabled(store.isLocalDataResetRunning)
      .preferredColorScheme(AppAppearance(rawValue: appearanceRaw)?.colorScheme ?? nil)
      .lorvexClockLocale()
      // Task rows count their due days in the synced product zone.
      .environment(\.lorvexProductTimeZone, store.logicalTimeZone)
      // Surface mutation failures (capture/complete/calendar/etc.) — the store
      // sets `errorMessage` but without this the failure was invisible.
      .alert(
        String(
          localized: "error.title", defaultValue: "Something went wrong", table: "Localizable",
          bundle: MobileL10n.bundle),
        isPresented: Binding(
          get: { store.errorMessage != nil },
          set: { if !$0 { store.errorMessage = nil } }
        )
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
      // A one-time notice that a corrupt/incompatible database was set aside on
      // open and a fresh one created — so the user isn't left silently staring at
      // an empty app wondering where their data went.
      .alert(
        String(
          localized: "database.recovery.title", defaultValue: "Previous data set aside",
          table: "Localizable", bundle: MobileL10n.bundle),
        isPresented: Binding(
          get: { store.databaseRecoveryMessage != nil },
          set: { if !$0 { store.dismissDatabaseRecoveryNotice() } }
        )
      ) {
        if store.databaseRecoveryBackup != nil {
          Button(DatabaseRecoveryOffer.restoreTitle) {
            Task { await store.restoreDatabaseRecoveryBackup() }
          }
        }
        Button(
          store.databaseRecoveryBackup == nil
            ? String(
              localized: "common.ok", defaultValue: "OK", table: "Localizable",
              bundle: MobileL10n.bundle)
            : String(
              localized: "setup.not_now", defaultValue: "Not Now", table: "Localizable",
              bundle: MobileL10n.bundle), role: .cancel
        ) {
          store.dismissDatabaseRecoveryNotice()
        }
      } message: {
        if let message = store.databaseRecoveryMessage {
          Text(message)
        }
      }
      .task {
        // Start the app-lifetime CloudKit observers (push refresh + account
        // change) once. The store outlives this view, so they keep running.
        store.startLifetimeObserversIfNeeded()
        #if os(iOS)
          MobileCaretFollower.shared.start()
        #endif
        // A launch the system makes in the background (a push, a background task)
        // builds this view too. Its database work is refused while the process is
        // suspended, and the scene turning active refreshes once the user is here.
        if store.snapshot.today == .empty, !DatabaseSuspension.isSuspended {
          await store.refresh()
        }
        // Once the first page has settled.
        try? await Task.sleep(for: .seconds(3))
        if !Task.isCancelled, !DatabaseSuspension.isSuspended { await store.updateSystemSearch() }
      }
      .task {
        if !setupPreferences.setupCompleted {
          showSetupWizard = true
        }
      }
      .onChange(of: store.isSetupCompleted) { _, completed in
        if !completed { showSetupWizard = true }
      }
      .sheet(isPresented: $showSetupWizard) {
        MobileSetupWizard(
          store: store,
          defaults: setupPreferences.defaults,
          turnOnCloudSync: {
            // The request is made before the task starts, as the Settings
            // toggle makes it, so a cloud-data deletion that lands first
            // supersedes it.
            let request = store.makeCloudSyncModeRequest(.live)
            Task { await store.setCloudSyncModeFromSettings(request) }
          },
          onComplete: {
            // `store.isSetupCompleted` gates the background reminder re-plan's
            // authorization request (see `MobileStore.rescheduleReminders`);
            // flip it and re-plan immediately so any reminder withheld during
            // onboarding arms right away instead of waiting for the next
            // unrelated refresh.
            store.isSetupCompleted = true
            Task { await store.rescheduleReminders() }
          }
        )
        .interactiveDismissDisabled(true)
      }
      .sheet(
        isPresented: $store.isPresentingCapture,
        onDismiss: {
          captureSheetVisible = false
          store.closingCaptureDraft = nil
        }
      ) {
        MobileStoreCaptureSheet(store: store, showsAsCard: horizontalSizeClass == .regular)
          .onAppear { captureSheetVisible = true }
      }
  }

  /// The tab bar's selection: one of the store's tabs, or the round + that
  /// opens capture. Choosing + raises the capture sheet and leaves the current
  /// tab selected, because capture is an action, not a place.
  private var tabBarSelection: Binding<MobileTabBarItem> {
    Binding(
      get: { .tab(store.selectedTab) },
      set: { item in
        switch item {
        case .tab(let tab): store.selectedTab = tab
        case .capture: store.openCaptureFromCurrentScope()
        }
      })
  }

  /// iPhone and iPad navigation: Today, Calendar, Tasks, and Review in the bar,
  /// and the round + beside it on every tab. The bar holds only the tabs it
  /// shows: Habits and Memory open as workspaces on the Tasks stack, Settings
  /// on Today's, so a link that names one pushes it rather than selecting a
  /// tab the bar does not draw.
  private var tabBarBody: some View {
    TabView(selection: tabBarSelection) {
      tab(.today) {
        NavigationStack(path: $store.routePath) {
          MobileStoreTodayView(store: store)
            // The page opens with its own date and sentence, so the bar keeps
            // "Today" only as the back-button name and draws no title.
            .navigationTitle(MobileTab.today.title)
            #if os(iOS)
              .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
              ToolbarItem(placement: .principal) { Text(verbatim: "").accessibilityHidden(true) }
            }
            .navigationDestination(for: MobileRoute.self) { route in
              MobileStoreRouteView(route: route, store: store)
            }
        }
      }

      tab(.calendar) {
        // Bound (like Tasks) so tapping a scheduled task pushes its
        // detail onto the Calendar stack in place — see
        // `MobileStore.calendarRoutePath`.
        // No readable-width cap here: the day grid and its agenda pane use the
        // whole window, and the calendar already draws an inline title. The
        // week agenda caps itself.
        NavigationStack(path: $store.calendarRoutePath) {
          MobileStoreCalendarView(store: store)
            .navigationDestination(for: MobileRoute.self) { route in
              MobileStoreRouteView(route: route, store: store)
            }
        }
      }

      tab(.tasks) {
        // The Tasks home owns the stack's MobileRoute + MobileTasksScope
        // destinations; the scoped task list it pushes does not re-declare them.
        NavigationStack(path: $store.tasksRoutePath) {
          MobileStoreTasksHomeView(store: store)
            .mobileReadableWidth()
        }
      }

      tab(.review) {
        NavigationStack(path: $store.reviewRoutePath) {
          MobileStoreReviewView(store: store)
            .mobileReadableWidth()
            .navigationDestination(for: MobileRoute.self) { route in
              MobileStoreRouteView(route: route, store: store)
            }
        }
      }

      Tab(value: MobileTabBarItem.capture, role: Self.captureRole) {
        Color.clear
      } label: {
        Label(
          String(
            localized: "today.capture", defaultValue: "Capture", table: "Localizable",
            bundle: MobileL10n.bundle), systemImage: "plus")
      }
      .accessibilityIdentifier("tabBar.capture")
    }
    #if os(iOS)
      .mobileCaptureTabTap { store.openCaptureFromCurrentScope() }
    #endif
  }

  /// The role that sets Capture apart from the tabs as a button of its own:
  /// iOS 26 does so for the search role, iOS 27 for the prominent one. A tap on
  /// the search one is answered in `mobileCaptureTabTap`.
  private static var captureRole: TabRole {
    if #available(iOS 27, macOS 27, *) { .prominent } else { .search }
  }

  private func tab<Content: View>(
    _ tab: MobileTab,
    @ViewBuilder content: @escaping () -> Content
  ) -> some TabContent<MobileTabBarItem> {
    Tab(tab.title, systemImage: tab.systemImage, value: MobileTabBarItem.tab(tab)) {
      content()
    }
  }
}

/// A tab bar item on iPhone: a store tab, or the round + that opens capture.
enum MobileTabBarItem: Hashable {
  case tab(MobileTab)
  case capture
}
