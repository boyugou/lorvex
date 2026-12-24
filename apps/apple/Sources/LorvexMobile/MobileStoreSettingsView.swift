import LorvexCloudSync
import LorvexCore
import LorvexDomain
import SwiftUI
import UserNotifications

/// Keep the day's controls directly editable. Permissions, data tools and
/// diagnostic history each open independently, regardless of log volume.
@MainActor
public struct MobileStoreSettingsView: View {
  @Bindable var store: MobileStore
  @State private var notificationStatus: UNAuthorizationStatus?
  @State private var calendarAccess: CalendarAiAccessMode?
  @State private var exportCategories = Set(LorvexDataExportCategory.allCases)
  @Environment(\.scenePhase) private var scenePhase

  public init(store: MobileStore) {
    self.store = store
  }

  public var body: some View {
    List {
      MobileSettingsAppearanceSection()
      Section {
        link(.sync, value: store.settingsSyncSummary)
        link(
          .calendar,
          value: store.eventKitEnabled
            ? calendarAccess?.mobileSettingsTitle : CalendarAiAccessMode.off.mobileSettingsTitle)
        link(.notifications, value: notificationSummary)
      }
      MobileSettingsLanguageSection(store: store)
      MobileStoreSettingsWorkingHoursSection(store: store)
      Section {
        link(.export)
        link(.restore)
        if store.core is any LorvexDailyBackupServicing {
          link(.backups)
        }
        #if canImport(UIKit)
          if let service = store.core as? any LorvexDatabaseRecoveryExportServicing {
            NavigationLink {
              MobileDatabaseRecoveryView(service: service)
            } label: {
              Label(MobileDatabaseRecoveryView.title, systemImage: "externaldrive.badge.exclamationmark")
            }
            .accessibilityIdentifier("mobileSettings.databaseRecovery")
          }
        #endif
      }
      Section {
        link(.activity)
        link(.diagnostics)
      }
      MobileSettingsAboutSection()
      MobileStoreLocalDataResetSection(store: store)
    }
    .accessibilityIdentifier("mobileSettings.root")
    .navigationTitle(
      String(
        localized: "destination.settings", defaultValue: "Settings", table: "Localizable",
        bundle: MobileL10n.bundle)
    )
    .task {
      await store.refreshSyncStatus()
      await store.refreshCloudKitAccountAvailability()
    }
    .task(id: store.eventKitEnabled) {
      calendarAccess = await store.calendarAccessModeFromSettings()
    }
    .task(id: scenePhase) {
      if scenePhase == .active { notificationStatus = await store.notificationAuthorizationStatusProvider() }
    }
    #if DEBUG
      .navigationDestination(item: $preview) { page in detail(page) }
      .task {
        guard !openedPreview else { return }
        openedPreview = true
        if MobileStore.debugScrollSettingsToDiagnostics {
          preview = .diagnostics
        } else if MobileStore.debugScrollSettingsToDataExport {
          preview = .export
        } else if MobileStore.debugScrollSettingsToDailyBackups {
          preview = .backups
        } else if MobileStore.debugOpenDailyBackups {
          for _ in 0..<20 {
            debugDailyBackups =
              (try? (store.core as? any LorvexDailyBackupServicing)?.dailyBackups()) ?? []
            if !debugDailyBackups.isEmpty { break }
            try? await Task.sleep(for: .milliseconds(250))
          }
          debugShowsDailyBackups = true
        }
      }
      #if !os(macOS)
        .navigationDestination(isPresented: $debugShowsDailyBackups) {
          LorvexDailyBackupsList(backups: debugDailyBackups)
        }
      #endif
    #endif
  }

  private var notificationSummary: String? {
    switch notificationStatus {
    case .notDetermined:
      String(
        localized: "settings.permissions.status.not_set", defaultValue: "Not Set", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .denied:
      String(
        localized: "settings.sync.backend.disabled", defaultValue: "Off", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .authorized, .provisional, .ephemeral:
      String(
        localized: "permissions.status.allowed", defaultValue: "Allowed", table: "Localizable",
        bundle: MobileL10n.bundle)
    default: nil
    }
  }

  private func link(_ page: MobileSettingsTopic, value: String? = nil) -> some View {
    NavigationLink {
      detail(page)
    } label: {
      LabeledContent {
        if let value { Text(value) }
      } label: {
        Label(page.title, systemImage: page.symbol)
      }
    }
    .accessibilityIdentifier("mobileSettings.open.\(page.rawValue)")
  }

  private func detail(_ page: MobileSettingsTopic) -> some View {
    List {
      switch page {
      case .sync: MobileStoreSettingsCloudSyncSection(store: store)
      case .calendar: MobileStoreSettingsCalendarSection(store: store)
      case .notifications: MobileStoreSettingsNotificationsSection(store: store)
      case .export: MobileStoreDataExportSection(store: store, selectedCategories: $exportCategories)
      case .restore: MobileStoreDataImportSection(store: store)
      case .activity: MobileStoreSettingsChangelogRetentionSection(store: store)
      case .diagnostics: MobileStoreDiagnosticsSection(store: store)
      case .backups:
        LorvexDailyBackupsSection(
          core: store.core,
          isDisabled: store.isDataImportRunning || store.isLocalDataResetRunning || store.isCloudDataDeletionRunning,
          idPrefix: "mobileSettings.dailyBackups",
          backUpNow: { await store.runDailyBackupIfDue() },
          didRecover: { Task { await store.refresh() } },
          describeError: {
            await store.userFacingBannerMessage(for: $0, source: "ios.ui.daily_backups_failed")
          })
      }
    }
    .navigationTitle(page.title)
    .accessibilityIdentifier("mobileSettings.page.\(page.rawValue)")
    .task {
      switch page {
      case .diagnostics:
        await store.loadRuntimeDiagnostics()
      case .sync:
        await store.refreshSyncStatus()
        await store.refreshCloudKitAccountAvailability()
      default: break
      }
    }
  }

  #if DEBUG
    @State private var openedPreview = false
    @State private var preview: MobileSettingsTopic?
    @State private var debugShowsDailyBackups = false
    @State private var debugDailyBackups: [LorvexDailyBackup] = []
  #endif
}

private enum MobileSettingsTopic: String {
  case sync, calendar, notifications, export, restore, backups, activity, diagnostics

  var symbol: String {
    switch self {
    case .sync: "icloud"
    case .calendar: "calendar"
    case .notifications: "bell"
    case .export: "square.and.arrow.up"
    case .restore: "square.and.arrow.down"
    case .backups: "clock.arrow.circlepath"
    case .activity: "hourglass"
    case .diagnostics: "waveform.path.ecg"
    }
  }

  @MainActor var title: String {
    switch self {
    case .sync:
      String(
        localized: "settings.section.cloud_sync", defaultValue: "Cloud Sync", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .calendar:
      String(
        localized: "settings.calendar.device_title", defaultValue: "Device Calendars", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .notifications:
      String(
        localized: "permissions.notifications", defaultValue: "Notifications", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .export:
      String(
        localized: "settings.section.data_export", defaultValue: "Data Export", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .restore:
      String(
        localized: "settings.section.data_import", defaultValue: "Data Import", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .backups:
      LorvexDailyBackupsSection.title
    case .activity:
      String(
        localized: "settings.activity.retention.title", defaultValue: "Activity Log Retention", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .diagnostics:
      String(
        localized: "diagnostics.section", defaultValue: "Diagnostics", table: "Localizable", bundle: MobileL10n.bundle)
    }
  }
}
