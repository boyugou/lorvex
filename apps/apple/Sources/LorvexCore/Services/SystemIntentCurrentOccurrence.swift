import Foundation

extension LorvexSystemIntentRunner {
  /// The task a stored id stands for now. A saved shortcut keeps the id of the
  /// occurrence it was set up with, and each occurrence of a repeating task is
  /// a task of its own, so once that one is finished the shortcut means the
  /// next.
  ///
  /// `dueOnly` leaves an occurrence of a later day alone: completing a daily
  /// task twice in a day must not finish tomorrow's. One that is started is on
  /// Today whatever its day, so it counts as due. The finished task itself
  /// comes back when there is nothing to move on to, so a caller asks
  /// `status.isResolved` before it acts.
  ///
  /// This is for shortcuts and Siri only. A widget row or a notification names
  /// the occurrence it shows, and a second tap on it must do nothing.
  public static func currentOccurrence(
    of id: LorvexTask.ID,
    dueOnly: Bool,
    core: any LorvexCoreServicing
  ) async throws -> LorvexTask {
    let stored = try await core.loadTask(id: validatedTaskID(id))
    guard stored.status.isResolved,
      let next = try await core.openOccurrence(inSeriesOf: stored.id)
    else { return stored }
    guard dueOnly, next.status != .inProgress else { return next }
    guard let day = next.plannedDate ?? next.dueDate else { return stored }
    let today = try await core.getSessionContext().date
    return LorvexDateFormatters.ymdUTC.string(from: day) <= today ? next : stored
  }
}
