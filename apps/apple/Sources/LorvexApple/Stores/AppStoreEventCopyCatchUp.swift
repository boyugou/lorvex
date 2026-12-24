import Foundation
import LorvexCore

/// Apple Calendar holds copies of Lorvex events. An edit in this window writes
/// its own copy. A change by the assistant, a shortcut or another device only
/// reaches the database, so a pass over the copies follows it.
extension AppStore {
  static let tablesWithEventCopies: Set<String> = ["calendar_events", "calendar_series_cutovers"]

  /// Runs a pass over the copies once `delay` went by without another change.
  /// Does nothing in a store that does not follow outside changes, such as a
  /// detached window's.
  func scheduleEventCopyCatchUp(after delay: Duration = .milliseconds(1500)) {
    guard eventKitCoordinator != nil, !lifetimeObserverTasks.isEmpty else { return }
    eventCopyCatchUpTask?.cancel()
    eventCopyCatchUpTask = Task { [weak self] in
      guard (try? await Task.sleep(for: delay)) != nil, !Task.isCancelled else { return }
      self?.eventCopyCatchUpTask = nil
      // Its own task, so that a later change cannot cancel a pass under way.
      Task { await self?.catchUpEventCopies() }
    }
  }

  /// Brings the copies in Apple Calendar in line with the stored events.
  func catchUpEventCopies() async {
    await eventCopyFlight.run { await performEventCopyCatchUp() }
  }

  private func performEventCopyCatchUp() async {
    // The edit under way writes its own copies and asks for a pass at its end.
    guard let eventKitCoordinator, calendarEditsWritingCopies == 0,
      !isDataImportRunning, !isLocalFactoryResetRunning
    else { return }
    let report = await eventKitCoordinator.catchUpEventCopies(now: now())
    if let error = report.error {
      lastCalendarExportReport = .failed(operation: "eventkit-catch-up", error: error)
    } else if report.written + report.removed > 0 {
      lastCalendarExportReport = .succeeded(
        operation: "eventkit-catch-up", eventCount: report.written + report.removed)
    }
    // A pass that is waiting already follows a change that arrived meanwhile,
    // and asks for the retry again at its end.
    if let retryAfter = report.retryAfter, eventCopyCatchUpTask == nil {
      scheduleEventCopyCatchUp(after: .seconds(retryAfter))
    }
  }

  /// Runs `edit`, a change of events that writes their copies itself, while no
  /// pass does the same.
  func writingOwnCopies<Result>(_ edit: () async -> Result) async -> Result {
    calendarEditsWritingCopies += 1
    let result = await edit()
    calendarEditsWritingCopies -= 1
    scheduleEventCopyCatchUp()
    return result
  }
}
