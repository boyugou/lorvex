import Foundation
import UserNotifications

/// Schedules habit-reminder notifications from concrete due occurrences. Mirrors
/// the task-reminder contract: every re-plan replaces all previously scheduled
/// habit reminders (prefix-identified), so policy edits, disables, habit
/// completions, and deletions converge without per-policy bookkeeping. The
/// scheduler consumes ``DueHabitReminderOccurrence`` values — already filtered to
/// scheduled, not-yet-met, future firings by the core's
/// `getDueHabitReminderOccurrences` query — and arms one one-shot trigger each.
public protocol HabitReminderScheduling: Sendable {
  func replaceScheduledHabitReminders(
    for occurrences: [DueHabitReminderOccurrence]
  ) async -> TaskReminderScheduleReport

  /// The habits whose reminder has fired and still waits in Notification
  /// Center. Default: none.
  func deliveredReminderHabitIDs() async -> Set<LorvexHabit.ID>

  /// Take the fired reminders of `habitIDs` out of Notification Center.
  /// Default: no-op.
  func removeDeliveredReminders(forHabitIDs habitIDs: Set<LorvexHabit.ID>) async
}

extension HabitReminderScheduling {
  public func deliveredReminderHabitIDs() async -> Set<LorvexHabit.ID> { [] }

  public func removeDeliveredReminders(forHabitIDs habitIDs: Set<LorvexHabit.ID>) async {}

  /// Take out of Notification Center the fired reminders of the habits that
  /// ask for nothing more today: checked in, set aside for the day, done for
  /// the week or month, archived or deleted, here or on another device. The
  /// habits are read only while a reminder waits there, and a read that fails
  /// keeps it for the next pass.
  public func clearRemindersOfSettledHabits(
    core: any LorvexHabitServicing & LorvexSystemServicing
  ) async {
    let delivered = await deliveredReminderHabitIDs()
    guard !delivered.isEmpty, let today = try? await core.getSessionContext().date,
      let habits = try? await core.loadHabits(date: today).habits
    else { return }
    let waiting = habits.filter { habit in
      !habit.archived && !habit.isSkipped && habit.completionsToday < max(habit.targetCount, 1)
        && !HabitPeriodProgress.current(habit: habit).isComplete
    }
    let settled = delivered.subtracting(waiting.map(\.id))
    if !settled.isEmpty { await removeDeliveredReminders(forHabitIDs: settled) }
  }
}

/// A scheduler that performs no work. Used as the default in non-production contexts.
public struct NoopHabitReminderScheduler: HabitReminderScheduling {
  public init() {}
  public func replaceScheduledHabitReminders(
    for occurrences: [DueHabitReminderOccurrence]
  ) async -> TaskReminderScheduleReport {
    .disabled
  }
}

/// A single due habit reminder mapped to a `UNNotificationRequest`.
///
/// One per ``DueHabitReminderOccurrence``: a `repeats: false` calendar trigger at
/// the occurrence's exact instant, identified by
/// `identifierPrefix + policyID + ":" + fireInstantKey` so several reminder
/// times for one habit on different days each get a distinct, stable id that a
/// prefix sweep reaps on the next re-plan.
public struct ScheduledHabitReminder: Equatable, Sendable {
  public var identifier: String
  public var habitID: String
  public var title: String
  public var body: String
  public var fireDate: Date

  public init(occurrence: DueHabitReminderOccurrence, body: String) {
    identifier = Self.identifier(for: occurrence)
    habitID = occurrence.policy.habitID
    title = occurrence.policy.habitName
    self.body = body
    fireDate = occurrence.fireDate
  }

  public var notificationRequest: UNNotificationRequest {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    // A habit reminder fires at a user-chosen moment, so mark it time-sensitive to
    // break through Focus / Do Not Disturb. Without the Time Sensitive entitlement
    // the system downgrades it to `.active`, so this is safe and forward-compatible.
    content.interruptionLevel = .timeSensitive
    content.userInfo = [
      LorvexNotificationRoute.deepLinkUserInfoKey: LorvexDeepLinkRoute.habit(habitID).url
        .absoluteString
    ]
    let trigger = UNCalendarNotificationTrigger.oneShot(at: fireDate)
    return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
  }

  /// The habit a notification built by ``notificationRequest`` reminds of,
  /// which it names in the link it opens.
  static func habitID(of request: UNNotificationRequest) -> LorvexHabit.ID? {
    guard let link = request.content.userInfo[LorvexNotificationRoute.deepLinkUserInfoKey] as? String,
      let url = URL(string: link), case .habit(let id)? = LorvexDeepLinkRoute(url: url)
    else { return nil }
    return id
  }

  static func identifier(for occurrence: DueHabitReminderOccurrence) -> String {
    UserNotificationHabitReminderScheduler.identifierPrefix + occurrence.policy.id
      + ":" + fireInstantKey(occurrence.fireDate)
  }

  /// Stable per-instant identifier suffix (`yyyyMMddHHmmss`, UTC) so the same
  /// occurrence re-plans to the same id (idempotent re-add) while distinct
  /// instants stay distinct.
  static func fireInstantKey(_ date: Date) -> String {
    fireInstantFormatter.string(from: date)
  }

  private static let fireInstantFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = "yyyyMMddHHmmss"
    return formatter
  }()
}

/// UNUserNotificationCenter-backed habit reminders: one one-shot calendar-trigger
/// notification per due occurrence. The occurrence list is pre-gated by the core
/// query (scheduled day, period below target, future instant), so a completed or
/// met habit simply contributes no occurrence on the next re-plan and its pending
/// notification is reaped here.
public struct UserNotificationHabitReminderScheduler: HabitReminderScheduling {
  public static let identifierPrefix = "lorvex-habit-reminder-"

  /// Localized notification body; `LorvexCore` carries no string catalog, so
  /// each host injects its copy. The notification title is the habit's name.
  let body: String

  public init(body: String = "Time for your habit") {
    self.body = body
  }

  public func replaceScheduledHabitReminders(
    for occurrences: [DueHabitReminderOccurrence]
  ) async -> TaskReminderScheduleReport {
    let reports = await ReminderNotificationScheduler.live.replace([batch(for: occurrences)])
    return reports[0]
  }

  public func deliveredReminderHabitIDs() async -> Set<LorvexHabit.ID> {
    Set(await Self.deliveredReminders().map(\.habitID))
  }

  public func removeDeliveredReminders(forHabitIDs habitIDs: Set<LorvexHabit.ID>) async {
    let identifiers = await Self.deliveredReminders()
      .filter { habitIDs.contains($0.habitID) }.map(\.identifier)
    guard !identifiers.isEmpty else { return }
    UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: identifiers)
  }

  /// The habit reminders that wait in Notification Center.
  private static func deliveredReminders() async -> [(identifier: String, habitID: LorvexHabit.ID)] {
    await UNUserNotificationCenter.current().deliveredNotifications().compactMap { notification in
      let request = notification.request
      guard request.identifier.hasPrefix(identifierPrefix), let habitID = ScheduledHabitReminder.habitID(of: request)
      else { return nil }
      return (request.identifier, habitID)
    }
  }

  func batch(for occurrences: [DueHabitReminderOccurrence]) -> ReminderNotificationScheduler.Batch {
    .init(
      prefix: Self.identifierPrefix,
      requests: occurrences.map { ScheduledHabitReminder(occurrence: $0, body: body).notificationRequest })
  }
}
