import Foundation
import GRDB
import LorvexDomain
import LorvexRuntime
import LorvexStore
import LorvexWorkflow

/// The canonical workspace state a reminder pass began reading. The identity
/// detects a reset even if the fresh database happens to reach the same sequence.
struct ReminderPlanRevision: Equatable, Sendable {
  let workspaceID: String
  let sequence: UInt64
}

extension SwiftLorvexCoreService {
  func readReminderPlanRevision() throws -> ReminderPlanRevision {
    try readWorkspaceSnapshot { db, workspaceID in
      ReminderPlanRevision(workspaceID: workspaceID, sequence: try LocalChangeSeq.read(db))
    }
  }

  /// Accept the OS reports only while their task and habit inputs are current.
  /// Both receipts are written in one short transaction across processes.
  func recordReminderPlan(
    taskIDs: [String], habitArmedThrough: [String: Date]?, asOf now: Date,
    revision: ReminderPlanRevision
  ) throws -> Bool {
    try write { db in
      guard try SyncCheckpoints.get(db, key: SyncCheckpoints.keyDatabaseInstanceId) == revision.workspaceID,
        try LocalChangeSeq.read(db) == revision.sequence
      else { return false }
      let timestamp = SyncTimestampFormat.formatSyncTimestamp(now)
      try TaskRepo.Reminders.replaceRemindersArmed(db, armedReminderIDs: taskIDs, armedAt: timestamp)
      if let habitArmedThrough {
        try HabitReminderOps.replaceHabitRemindersArmed(
          db, armedThroughByPolicy: habitArmedThrough.mapValues(SyncTimestampFormat.formatSyncTimestamp),
          now: timestamp)
      }
      return true
    }
  }
}
