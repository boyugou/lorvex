import Foundation

/// What the notice about a set-aside database says and does when this device
/// kept a daily backup from before: the wording and the read both apps share.
/// The import is each app's own confirmed restore: with sync on it fetches the
/// other devices' records first, and it leaves alone every record the fresh
/// database already holds by then.
public enum DatabaseRecoveryOffer {
  /// The backup to offer, or nil when there is none or it cannot be found.
  public static func backup(
    before notice: DatabaseRecoveryNotice, in core: any LorvexCoreServicing
  ) async -> LorvexDailyBackup? {
    try? await (core as? any LorvexDailyBackupServicing)?.backup(before: notice)
  }

  /// The sentence after the notice, naming the backup's day.
  public static func message(for backup: LorvexDailyBackup, locale: Locale = .current) -> String {
    String(
      format: String(
        localized: "database.recovery.restore_offer",
        defaultValue:
          "Lorvex can restore its backup from %@. Changes made after that are not in it.",
        table: "Localizable", bundle: CoreL10n.bundle,
        comment: "After the notice that an unreadable database was set aside. The argument is a date."),
      LorvexDailyBackupDay.label(backup.day, .long, locale))
  }

  public static var restoreTitle: String {
    String(
      localized: "database.recovery.restore", defaultValue: "Restore Backup",
      table: "Localizable", bundle: CoreL10n.bundle,
      comment: "Button that restores the daily backup named above it.")
  }

  /// What a restore left out, or nil when everything came back.
  public static func problem(in summary: LorvexImportSummary) -> String? {
    guard summary.rejection != nil || !summary.issues.isEmpty else { return nil }
    return ImportSummaryLine.lines(
      for: summary, maxVisibleIssueLines: ImportSummaryView.maxVisibleIssueLines
    )
    .map(\.text).joined(separator: "\n")
  }
}
