import Foundation
import UserNotifications

/// Schedules and replaces UNUserNotificationCenter-based task reminders.
public protocol TaskReminderScheduling: Sendable {
  /// Build the schedulable reminder candidates for `tasks` — future, non-terminal
  /// reminders — using the scheduler's localized fallback body.
  ///
  /// `includeNotes` gates whether a task's freeform `notes` may become the
  /// notification body (lock screen / banner) in place of the fallback; the
  /// caller passes the live `notification_show_task_notes` preference so notes
  /// only ever render when the user opted in on this device.
  func candidates(for tasks: [LorvexTask], includeNotes: Bool) -> [ScheduledTaskReminder]

  /// Replace every pending task-reminder notification with exactly `reminders`
  /// by removing obsolete requests and arming the given set. The cross-scheduler
  /// budgeter uses this to arm only the earliest-due subset that fits the shared OS cap.
  func scheduleReminders(_ reminders: [ScheduledTaskReminder]) async -> TaskReminderScheduleReport

  /// Task IDs that currently have a pending one-shot snooze notification.
  /// `scheduleReminders` deliberately leaves snoozes alone (they are not stored
  /// reminders), so ``clearRemindersOfResolvedTasks(core:)`` reads these to find
  /// the snoozes whose task has resolved. Default: none.
  func pendingSnoozeTaskIDs() async -> Set<LorvexTask.ID>

  /// Cancel the pending one-shot snooze for each task in `taskIDs`. The set is
  /// an explicit drop-set, so a snooze added concurrently for another task is
  /// never swept. Default: no-op.
  func cancelSnoozes(forResolvedTaskIDs taskIDs: Set<LorvexTask.ID>) async

  /// Task IDs whose reminder or snooze has fired and still waits in
  /// Notification Center. Default: none.
  func deliveredReminderTaskIDs() async -> Set<LorvexTask.ID>

  /// Take the fired reminders and snoozes of `taskIDs` out of Notification
  /// Center. Default: no-op.
  func removeDeliveredReminders(forResolvedTaskIDs taskIDs: Set<LorvexTask.ID>) async

  /// Cancel every pending one-shot snooze and take every fired reminder out of
  /// Notification Center, for a reset that removes every task. Default: no-op.
  func cancelAllSnoozes() async
}

extension TaskReminderScheduling {
  /// Default candidate builder using the generic fallback body; the live
  /// scheduler overrides it to inject its localized copy.
  public func candidates(for tasks: [LorvexTask], includeNotes: Bool) -> [ScheduledTaskReminder] {
    ScheduledTaskReminder.reminders(for: tasks, includeNotes: includeNotes)
  }

  /// Default: no scheduler-managed notifications, so no pending snoozes.
  public func pendingSnoozeTaskIDs() async -> Set<LorvexTask.ID> { [] }

  /// Default no-op; the live scheduler overrides it.
  public func cancelSnoozes(forResolvedTaskIDs taskIDs: Set<LorvexTask.ID>) async {}

  /// Default: no scheduler-managed notifications, so none delivered.
  public func deliveredReminderTaskIDs() async -> Set<LorvexTask.ID> { [] }

  /// Default no-op; the live scheduler overrides it.
  public func removeDeliveredReminders(forResolvedTaskIDs taskIDs: Set<LorvexTask.ID>) async {}

  /// Default no-op: preview/test/no-op schedulers manage no real notifications.
  /// The live `UserNotificationTaskReminderScheduler` overrides this.
  public func cancelAllSnoozes() async {}

  /// Cancel the pending one-shot snoozes, and take out of Notification Center
  /// the fired reminders, whose task no longer wants them: a task that is not
  /// actionable (completed, cancelled, or parked as someday), one in the
  /// Trash, or one deleted outright, here or on another device. A reminder
  /// left there offers Complete and Snooze for a task that is done.
  ///
  /// Only the tasks that have such a notification are read, one at a time, so
  /// the cost follows their (usually zero) number rather than the size of
  /// the task list, and no task is judged by its absence from a capped page. A
  /// read that fails for any reason other than a missing task (for example
  /// SQLITE_BUSY under a concurrent sync write) keeps the notification for the
  /// next pass instead of removing a reminder the user still wants.
  public func clearRemindersOfResolvedTasks(core: any LorvexTaskServicing) async {
    let snoozed = await pendingSnoozeTaskIDs()
    let delivered = await deliveredReminderTaskIDs()
    var resolved: Set<LorvexTask.ID> = []
    for id in snoozed.union(delivered) {
      do {
        let task = try await core.loadTask(id: id)
        if !task.status.isActionable || task.archivedAt != nil { resolved.insert(id) }
      } catch LorvexCoreError.taskNotFound {
        resolved.insert(id)
      } catch {
        continue
      }
    }
    let snoozes = resolved.intersection(snoozed)
    if !snoozes.isEmpty { await cancelSnoozes(forResolvedTaskIDs: snoozes) }
    let reminders = resolved.intersection(delivered)
    if !reminders.isEmpty { await removeDeliveredReminders(forResolvedTaskIDs: reminders) }
  }
}

/// A scheduler that performs no work. Used as the default in non-production contexts.
public struct NoopTaskReminderScheduler: TaskReminderScheduling {
  public init() {}
  public func scheduleReminders(_ reminders: [ScheduledTaskReminder]) async
    -> TaskReminderScheduleReport
  {
    .disabled
  }
}

/// Summary of a reminder scheduling operation.
public struct TaskReminderScheduleReport: Equatable, Sendable {
  public enum Status: String, Sendable {
    case disabled = "Disabled"
    case scheduled = "Scheduled"
    case permissionDenied = "Permission Denied"
    case failed = "Failed"
  }

  public var status: Status
  public var scheduledCount: Int
  public var requestedCount: Int
  public var errorMessage: String?

  /// Pending requests confirmed by the preflight read that a failed pass
  /// preserved. These are distinct from the successful additions it counted.
  var retainedRequestIDs: Set<String> = []

  func confirmedRequest(at index: Int, identifier: String) -> Bool {
    index < scheduledCount || retainedRequestIDs.contains(identifier)
  }

  public init(
    status: Status,
    scheduledCount: Int,
    requestedCount: Int,
    errorMessage: String? = nil
  ) {
    self.status = status
    self.scheduledCount = scheduledCount
    self.requestedCount = requestedCount
    self.errorMessage = errorMessage
  }

  public static var disabled: TaskReminderScheduleReport {
    TaskReminderScheduleReport(status: .disabled, scheduledCount: 0, requestedCount: 0)
  }

  public static func scheduled(_ count: Int) -> TaskReminderScheduleReport {
    TaskReminderScheduleReport(status: .scheduled, scheduledCount: count, requestedCount: count)
  }

  public static func permissionDenied(requestedCount: Int) -> TaskReminderScheduleReport {
    TaskReminderScheduleReport(status: .permissionDenied, scheduledCount: 0, requestedCount: requestedCount)
  }

  public static func failed(scheduledCount: Int, requestedCount: Int, error: any Error) -> TaskReminderScheduleReport {
    TaskReminderScheduleReport(
      status: .failed,
      scheduledCount: scheduledCount,
      requestedCount: requestedCount,
      errorMessage: error.localizedDescription
    )
  }
}

/// A pending task reminder mapped to a UNNotificationRequest.
///
/// Only created for tasks that are not completed/cancelled and whose reminder
/// fire date is in the future relative to `now`.
public struct ScheduledTaskReminder: Equatable, Sendable {
  public static let identifierPrefix = "lorvex-reminder:"

  /// Identifier prefix for one-shot snooze notifications. Deliberately distinct
  /// from `identifierPrefix` so replacing the stored reminders leaves live
  /// snoozes alone.
  public static let snoozeIdentifierPrefix = "lorvex-snooze:"

  public var identifier: String
  /// The bare `task_reminders.id` (the identifier without ``identifierPrefix``).
  /// Lets the reschedule pass tell the store exactly which reminder rows it
  /// armed, so their `last_armed_at` arming stamp reflects reality.
  public var reminderID: TaskReminder.ID
  public var taskID: LorvexTask.ID
  public var title: String
  public var body: String
  public var fireDate: Date

  /// - Parameter includeNotes: When `false` (the default), the body is always
  ///   `fallbackBody` — the task's freeform `notes` never render on the lock
  ///   screen / banner. When `true` and `task.notes` is non-empty, the notes
  ///   become the body instead. Callers thread in the live
  ///   `notification_show_task_notes` preference so this only ever happens
  ///   with the user's on-device opt-in.
  public init?(
    task: LorvexTask,
    reminder: TaskReminder,
    now: Date = Date(),
    fallbackBody: String = "Lorvex task reminder",
    includeNotes: Bool = false
  ) {
    guard task.status != .completed, task.status != .cancelled,
      let fireDate = Self.parseDate(reminder.reminderAt),
      fireDate > now
    else { return nil }
    identifier = Self.identifierPrefix + reminder.id
    reminderID = reminder.id
    taskID = task.id
    title = task.title
    body = (includeNotes && !task.notes.isEmpty) ? task.notes : fallbackBody
    self.fireDate = fireDate
  }

  public var notificationRequest: UNNotificationRequest {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    // Audible like habit reminders — the app requests `.sound` authorization and
    // presents `.sound` in the foreground, so a silent task reminder is easy to miss.
    content.sound = .default
    // A task reminder fires at a user-chosen moment, so mark it time-sensitive to
    // break through Focus / Do Not Disturb. Without the Time Sensitive entitlement
    // the system downgrades it to `.active`, so this is safe and forward-compatible.
    content.interruptionLevel = .timeSensitive
    content.categoryIdentifier = LorvexNotificationCategory.taskReminder
    content.userInfo = [
      LorvexNotificationRoute.taskIDUserInfoKey: taskID,
      LorvexNotificationRoute.deepLinkUserInfoKey: LorvexDeepLinkRoute.task(taskID).url
        .absoluteString,
    ]
    let trigger = UNCalendarNotificationTrigger.oneShot(at: fireDate)
    return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
  }

  public static func reminders(
    for tasks: [LorvexTask],
    now: Date = Date(),
    fallbackBody: String = "Lorvex task reminder",
    includeNotes: Bool = false
  ) -> [ScheduledTaskReminder] {
    tasks.flatMap { task in
      task.reminders.compactMap { reminder in
        ScheduledTaskReminder(
          task: task, reminder: reminder, now: now, fallbackBody: fallbackBody,
          includeNotes: includeNotes)
      }
    }
  }

  private static func parseDate(_ text: String) -> Date? {
    if let date = LorvexDateFormatters.iso8601Fractional.date(from: text) {
      return date
    }
    return LorvexDateFormatters.iso8601.date(from: text)
  }
}

/// Live implementation that schedules task reminders via UNUserNotificationCenter.
///
/// Requests authorization on first call. Returns `.permissionDenied` without
/// scheduling when the user has denied notifications.
public struct UserNotificationTaskReminderScheduler: TaskReminderScheduling {
  /// Notification body used when a reminder's task has no notes. `LorvexCore`
  /// carries no string catalog, so each host injects its localized copy.
  let fallbackBody: String

  /// The app's scheduler: it registers the notification categories, whose
  /// action buttons carry `actionTitles`.
  public init(
    fallbackBody: String = "Lorvex task reminder",
    actionTitles: LorvexNotificationActionTitles = LorvexNotificationActionTitles()
  ) {
    self.fallbackBody = fallbackBody
    registerLorvexNotificationCategories(UNUserNotificationCenter.current(), titles: actionTitles)
  }

  /// A scheduler for a process other than the app, such as the widget
  /// extension. It leaves the notification categories alone: registering
  /// replaces the app's whole set, and the app registered it with action
  /// titles in its own language. Its reminders name the same category, so
  /// they keep the app's buttons.
  public static func outsideTheApp(fallbackBody: String) -> Self {
    Self(leavingCategoriesWithFallbackBody: fallbackBody)
  }

  private init(leavingCategoriesWithFallbackBody fallbackBody: String) {
    self.fallbackBody = fallbackBody
  }

  public func candidates(for tasks: [LorvexTask], includeNotes: Bool) -> [ScheduledTaskReminder] {
    ScheduledTaskReminder.reminders(for: tasks, fallbackBody: fallbackBody, includeNotes: includeNotes)
  }

  public func scheduleReminders(_ reminders: [ScheduledTaskReminder]) async
    -> TaskReminderScheduleReport
  {
    let reports = await ReminderNotificationScheduler.live.replace([Self.batch(for: reminders)])
    return reports[0]
  }

  static func batch(for reminders: [ScheduledTaskReminder]) -> ReminderNotificationScheduler.Batch {
    .init(prefix: ScheduledTaskReminder.identifierPrefix, requests: reminders.map(\.notificationRequest))
  }

  public func pendingSnoozeTaskIDs() async -> Set<LorvexTask.ID> {
    let center = UNUserNotificationCenter.current()
    let pending = await center.pendingNotificationRequests()
    let prefix = ScheduledTaskReminder.snoozeIdentifierPrefix
    return Set(
      pending.map(\.identifier)
        .filter { $0.hasPrefix(prefix) }
        .map { String($0.dropFirst(prefix.count)) })
  }

  public func cancelSnoozes(forResolvedTaskIDs taskIDs: Set<LorvexTask.ID>) async {
    guard !taskIDs.isEmpty else { return }
    let center = UNUserNotificationCenter.current()
    let prefix = ScheduledTaskReminder.snoozeIdentifierPrefix
    center.removePendingNotificationRequests(
      withIdentifiers: taskIDs.map { prefix + $0 })
  }

  public func deliveredReminderTaskIDs() async -> Set<LorvexTask.ID> {
    Set(await Self.deliveredReminders().map(\.taskID))
  }

  public func removeDeliveredReminders(forResolvedTaskIDs taskIDs: Set<LorvexTask.ID>) async {
    let identifiers = await Self.deliveredReminders()
      .filter { taskIDs.contains($0.taskID) }.map(\.identifier)
    guard !identifiers.isEmpty else { return }
    UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: identifiers)
  }

  /// The task reminders and snoozes that wait in Notification Center.
  private static func deliveredReminders() async -> [(identifier: String, taskID: LorvexTask.ID)] {
    await UNUserNotificationCenter.current().deliveredNotifications().compactMap { notification in
      let request = notification.request
      guard
        request.identifier.hasPrefix(ScheduledTaskReminder.identifierPrefix)
          || request.identifier.hasPrefix(ScheduledTaskReminder.snoozeIdentifierPrefix),
        let taskID = request.content.userInfo[LorvexNotificationRoute.taskIDUserInfoKey] as? String
      else { return nil }
      return (request.identifier, taskID)
    }
  }

  public func cancelAllSnoozes() async {
    await cancelSnoozes(forResolvedTaskIDs: pendingSnoozeTaskIDs())
    await removeDeliveredReminders(forResolvedTaskIDs: deliveredReminderTaskIDs())
  }
}
