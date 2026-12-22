import GRDB

/// This device's record of which habit reminders it armed and showed
/// (`habit_reminder_delivery_state`, never synced).
public enum HabitReminderDelivery {
  /// Drops the record for `policyId`. It speaks for one time of day: once the
  /// policy moves to another, the reminder shown at the old time says nothing
  /// about the new one, which would otherwise stay silent for the rest of the
  /// period.
  public static func forget(_ db: Database, policyId: String) throws {
    try db.execute(
      sql: "DELETE FROM habit_reminder_delivery_state WHERE policy_id = ?", arguments: [policyId])
  }
}
