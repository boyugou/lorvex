import Foundation
import LorvexCore

extension MobileStore {
  /// Check after a refresh so a quarantine performed by a helper also
  /// surfaces in a window that was already open. After a failed refresh,
  /// the in-process notice is available without opening the database again.
  func surfaceDatabaseRecoveryNoticeIfNeeded(readingStoredNotice: Bool = true) async {
    guard databaseRecoveryMessage == nil else { return }
    let notice =
      if readingStoredNotice { await core.pendingDatabaseRecoveryNotice() }
      else { core.databaseRecoveryNotice }
    guard let notice, notice != presentedDatabaseRecoveryNotice,
      databaseRecoveryMessage == nil
    else { return }
    presentedDatabaseRecoveryNotice = notice
    let format = String(
      localized: "database.recovery.notice",
      defaultValue: """
        Lorvex couldn’t open your previous database (%1$@), so it was set aside \
        and a fresh one was created. Your earlier data is preserved.
        """, table: "Localizable", bundle: MobileL10n.bundle)
    let exportLocation = String(
      localized: "database.recovery.notice_export_location",
      defaultValue: "You can save a copy in Settings → Database Recovery.",
      table: "Localizable", bundle: MobileL10n.bundle)
    databaseRecoveryMessage = String(format: format, notice.reason) + "\n\n" + exportLocation
  }

  /// The user has read the quarantine notice: close it and stop the fresh
  /// database from raising it again.
  public func dismissDatabaseRecoveryNotice() {
    guard databaseRecoveryMessage != nil, let notice = presentedDatabaseRecoveryNotice else { return }
    databaseRecoveryMessage = nil
    let core = core
    Task { await core.acknowledgeDatabaseRecoveryNotice(notice) }
  }
}
