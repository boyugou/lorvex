#if os(macOS) || os(iOS)
  import SwiftUI

  /// The page that brings back deleted items, for a place other than Settings.
  public struct LorvexDeletedItemRecovery: View {
    private let service: (any LorvexBackupItemRecovering)?
    private let didRecover: @MainActor () -> Void
    private let describeError: @MainActor (Error) async -> String
    @State private var backups: [LorvexDailyBackup]

    public init(
      core: any LorvexCoreServicing,
      didRecover: @escaping @MainActor () -> Void,
      describeError: @escaping @MainActor (Error) async -> String
    ) {
      self.service = core as? any LorvexBackupItemRecovering
      self.didRecover = didRecover
      self.describeError = describeError
      self._backups = State(
        initialValue: (try? (core as? any LorvexDailyBackupServicing)?.dailyBackups()) ?? [])
    }

    public static var title: String { RecoveryCopy.title }

    public var body: some View {
      if let service {
        LorvexDailyBackupRecoveryView(
          backups: backups, service: service, didRecover: didRecover, describeError: describeError)
      }
    }
  }
#endif
