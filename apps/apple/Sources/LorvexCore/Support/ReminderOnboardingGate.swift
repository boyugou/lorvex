import UserNotifications

/// Withholds arming brand-new task/habit reminders while the first-run setup
/// wizard hasn't finished AND the OS has never been asked about notifications.
///
/// Both `UserNotificationTaskReminderScheduler` and
/// `UserNotificationHabitReminderScheduler` call `requestAuthorization` the
/// moment they're handed a non-empty reminder set — the first such call with a
/// `.notDetermined` status is what pops the system's one-time permission
/// dialog. A background reminder re-plan can run beside the wizard on first
/// launch, for example for reminders an MCP client created before the app was
/// ever opened. The dialog would then cover the welcome page and ask about
/// something the person has not seen yet.
///
/// `gate(...)` is the pure decision: given the candidates a re-plan would
/// otherwise arm, whether onboarding is done, and the current OS authorization
/// status, it returns either the candidates unchanged or an empty set. Once
/// authorization has been decided, in System Settings or a prior session, or
/// the wizard completes, arming proceeds immediately. The hold never delays an
/// already-resolved permission.
public enum ReminderOnboardingGate {
  public static func gate(
    tasks: [ScheduledTaskReminder],
    habits: [DueHabitReminderOccurrence],
    setupCompleted: Bool,
    authorizationStatus: UNAuthorizationStatus
  ) -> (tasks: [ScheduledTaskReminder], habits: [DueHabitReminderOccurrence]) {
    guard !setupCompleted, authorizationStatus == .notDetermined else {
      return (tasks, habits)
    }
    return ([], [])
  }
}
