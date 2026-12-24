import Foundation
import LorvexCore

extension MobileStore {
  /// Check after a refresh so a quarantine performed by a helper also
  /// surfaces in a window that was already open. After a failed refresh,
  /// the in-process notice is available without opening the database again.
  func surfaceDatabaseRecoveryNoticeIfNeeded(readingStoredNotice: Bool = true) async {
    guard databaseRecoveryMessage == nil else { return }
    let notice =
      if readingStoredNotice { await core.pendingDatabaseRecoveryNotice() } else { core.databaseRecoveryNotice }
    guard let notice, notice != presentedDatabaseRecoveryNotice,
      databaseRecoveryMessage == nil
    else { return }
    presentedDatabaseRecoveryNotice = notice
    databaseRecoveryBackup = await DatabaseRecoveryOffer.backup(before: notice, in: core)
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
    databaseRecoveryMessage = [
      String(format: format, notice.reason),
      databaseRecoveryBackup.map { DatabaseRecoveryOffer.message(for: $0) } ?? exportLocation,
    ].joined(separator: "\n\n")
  }

  /// Whether the notice is on screen. Its alert closes with every button, Restore Backup too, so
  /// closing it does not count as having read it: the other buttons say that themselves.
  var showsDatabaseRecoveryNotice: Bool {
    get { databaseRecoveryMessage != nil }
    set { if !newValue { databaseRecoveryMessage = nil } }
  }

  /// Restores the backup the notice offered into the fresh database. The
  /// notice counts as read once the backup is in: after a failure it is there
  /// again at the next launch.
  func restoreDatabaseRecoveryBackup() async {
    guard let notice = presentedDatabaseRecoveryNotice, let backup = databaseRecoveryBackup else { return }
    databaseRecoveryMessage = nil
    do {
      let data = try LorvexImportLimits.readBoundedFile(at: backup.url)
      let (plan, decoded) = try LorvexDataImporter.plan(from: data)
      let summary = try await applyDataImport(plan: plan, decoded: decoded)
      errorMessage = DatabaseRecoveryOffer.problem(in: summary)
      if summary.rejection == nil { await core.acknowledgeDatabaseRecoveryNotice(notice) }
    } catch {
      errorMessage = error.localizedDescription
    }
  }

  /// The user has read the quarantine notice: close it and stop the fresh
  /// database from raising it again.
  public func dismissDatabaseRecoveryNotice() {
    guard let notice = presentedDatabaseRecoveryNotice else { return }
    databaseRecoveryMessage = nil
    let core = core
    Task { await core.acknowledgeDatabaseRecoveryNotice(notice) }
  }
}
