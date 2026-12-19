import CloudKit
import Foundation
import LorvexCore

public enum CloudSyncErrorMessage {
  /// The original error is retained by the caller in local diagnostics.
  public static func message(for error: any Error, fallback: String) -> String {
    if let cloudError = error as? CKError,
      cloudError.code == .networkUnavailable || cloudError.code == .networkFailure
    {
      return UserFacingError.Copy.cloudConnection
    }
    let nsError = error as NSError
    guard !nsError.domain.contains(".") else { return fallback }
    return "\(fallback) (\(nsError.domain) \(nsError.code))"
  }
}
