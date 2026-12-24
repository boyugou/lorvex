import Foundation
import LorvexCloudSync
import LorvexCore
import OSLog

private let userFacingErrorLog = Logger(
  subsystem: "com.lorvex.mobile", category: "user-facing-error")

extension MobileStore {
  /// The copy for the host-supplied error categories: the shared LorvexCore
  /// wording, which the Mac app, the iPhone and iPad app, and Siri and
  /// Shortcuts all present.
  var userFacingErrorCopy: UserFacingError.Copy { .standard }

  /// Present `error` in the root "Something went wrong" alert, mapped through
  /// ``UserFacingError`` so a raw UUID, SQL string, or internal invariant never
  /// reaches the user. Validation messages that are already user-appropriate
  /// pass through; not-found and generic failures show localized copy, and
  /// their raw technical detail is routed to `error_logs` for diagnosis.
  func presentUserFacingError(_ error: Error) async {
    errorMessage = userFacingMessage(for: error)
    await recordActionFailure(error)
  }

  /// Logs the failure of an action without an alert, for a control that says itself that it failed.
  func recordActionFailure(_ error: Error) async {
    guard !(error is TaskRecurrenceEditorError) else { return }
    let classification = UserFacingError.classify(error)
    guard classification.category != .validation else { return }
    await recordFailure(classification, source: "ios.ui.action_failed", message: "A user action failed.")
  }

  /// The message ``presentUserFacingError(_:)`` shows for `error`, for a
  /// surface that shows the failure of its own action, such as the suggestion
  /// review sheet, so it never shows another action's message instead.
  func userFacingMessage(for error: Error) -> String {
    if let recurrenceError = error as? TaskRecurrenceEditorError {
      return localizedRecurrenceEditorMessage(recurrenceError)
    }
    return UserFacingError.message(for: UserFacingError.classify(error), copy: userFacingErrorCopy)
  }

  /// Present a failure of the local refresh, which runs without the user
  /// asking (on foreground, after a sync, on a push), in the root alert. The
  /// first occurrence of a message is shown; the same message again is only
  /// logged until a refresh succeeds and clears the latch, so a persistent
  /// failure does not raise the alert on every refresh. A different message is
  /// shown, since it is a new fact. Every occurrence reaches `error_logs`.
  func presentRefreshFailure(_ error: Error) async {
    let classification = UserFacingError.classify(error)
    let message = UserFacingError.message(for: classification, copy: userFacingErrorCopy)
    if message != surfacedRefreshFailureMessage {
      surfacedRefreshFailureMessage = message
      errorMessage = message
    }
    guard classification.category != .validation else { return }
    await recordFailure(classification, source: "ios.refresh_failed", message: "A refresh failed.")
  }

  /// Clear the refresh-failure latch after a successful refresh, dismissing
  /// the alert only when it still shows that refresh failure, so an action's
  /// own error stays up until the user acknowledges it.
  func clearRefreshFailure() {
    if surfacedRefreshFailureMessage != nil, errorMessage == surfacedRefreshFailureMessage {
      errorMessage = nil
    }
    surfacedRefreshFailureMessage = nil
  }

  /// Records a failure's technical detail in the unified log and in
  /// `error_logs`. A storage failure, or one `error_logs` refuses, also goes to
  /// the fallback file: when the store is what fails, `error_logs` cannot be
  /// trusted to hold the row that explains it (its insert is best-effort and
  /// drops a failed write silently).
  func recordFailure(
    _ classification: UserFacingError.Classification, source: String, message: String
  ) async {
    logTechnicalDetail(classification, source: source)
    var recorded = true
    do {
      try await core.appendDiagnosticLog(
        source: source, level: "error", message: message,
        details: classification.technicalDetail)
    } catch {
      recorded = false
    }
    var isStorageFailure = false
    if case .unrecoverable = classification.category { isStorageFailure = true }
    if !recorded || isStorageFailure {
      diagnosticFallback.append(
        source: source, message: message, details: classification.technicalDetail)
    }
  }

  /// Mirrors the `error_logs` routing into the unified log, so a failure whose
  /// root cause is the store itself — which makes `error_logs` unreachable — is
  /// still diagnosable from the device log. The raw detail is public in debug
  /// builds only; release builds keep it private.
  private func logTechnicalDetail(_ classification: UserFacingError.Classification, source: String) {
    let category = String(describing: classification.category)
    #if DEBUG
      userFacingErrorLog.error(
        "\(source, privacy: .public) failed [\(category, privacy: .public)]: \(classification.technicalDetail, privacy: .public)"
      )
    #else
      userFacingErrorLog.error(
        "\(source, privacy: .public) failed [\(category, privacy: .public)]: \(classification.technicalDetail, privacy: .private)"
      )
    #endif
  }

  private func localizedRecurrenceEditorMessage(_ error: TaskRecurrenceEditorError) -> String {
    switch error {
    case .invalidInterval:
      String(
        localized: "recurrence.editor.error.invalid_interval",
        defaultValue: "The recurrence interval must be a whole number from 1 through 10,000.",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .concurrentChange:
      String(
        localized: "recurrence.editor.error.concurrent_change",
        defaultValue:
          "This recurrence changed on another device while you were editing. Review the latest rule and try again.",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
  }

  /// Classify `error` for an *inline* banner (not the root alert): route the raw
  /// technical detail to `error_logs` (mirroring ``presentUserFacingError(_:)``)
  /// and return the user-safe message. Surfaces that own their own inline failure
  /// field (the EventKit settings banner, the notification-action toast) call
  /// this so a raw UUID / SQL / invariant never reaches the user while the
  /// diagnostic detail is still captured. `source` tags the diagnostic origin.
  func userFacingBannerMessage(for error: Error, source: String) async -> String {
    await userFacingBannerMessage(for: UserFacingError.classify(error), source: source)
  }

  /// Present a failure classified elsewhere — a notification action the app
  /// delegate classified while its typed error was in hand — the same way
  /// ``userFacingBannerMessage(for:source:)`` presents an error: return the
  /// user-safe message and route the technical detail of anything but a
  /// validation failure to `error_logs`.
  func userFacingBannerMessage(
    for classification: UserFacingError.Classification, source: String
  ) async -> String {
    if classification.category != .validation {
      await recordFailure(classification, source: source, message: "A user action failed.")
    }
    return UserFacingError.message(for: classification, copy: userFacingErrorCopy)
  }

  /// Return safe copy for a background CloudKit failure while retaining the
  /// exact transport detail in the local diagnostics ring. Connectivity errors get an actionable retry hint.
  func cloudSyncUserFacingErrorMessage(for error: Error, source: String) async -> String {
    let classification = UserFacingError.classify(error)
    await recordFailure(classification, source: source, message: "Cloud sync failed.")
    if case .unrecoverable = classification.category {
      return UserFacingError.message(for: classification, copy: userFacingErrorCopy)
    }
    return CloudSyncErrorMessage.message(for: error, fallback: userFacingErrorCopy.somethingWentWrong)
  }

  func cloudSyncUserFacingErrorMessage(forMessage message: String, source: String) async -> String {
    await cloudSyncUserFacingErrorMessage(
      for: MessageBackedError(message: message), source: source)
  }
}

/// Re-wraps a raw failure message string as an `Error` so it can run through the
/// shared ``UserFacingError`` classifier, which keys off a bound message.
private struct MessageBackedError: LocalizedError {
  let message: String
  var errorDescription: String? { message }
}
