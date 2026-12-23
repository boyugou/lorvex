import Foundation

/// Points at which a test steps into the service. None of them is bound in production.
extension SwiftLorvexCoreService {
  /// Test seam: invoked by the write funnels (`withWrite`, `applyInbound`)
  /// immediately after `writeState()` resolves identity and before the store
  /// handle is re-resolved for the transaction. It exists so a test can
  /// deterministically interleave a cross-process factory reset into that exact
  /// window — the one the storage-cutover guard defends — rather than racing two
  /// real processes. Task-local (matching ``dbLocatorEnvironmentOverride``) so
  /// concurrent tests never leak a barrier into each other; never bound in
  /// production, where it is `nil` and the call is a no-op.
  @TaskLocal static var afterWriteStateBarrierForTesting: (@Sendable () -> Void)?

  /// Test seam: overrides the physical-time source feeding every HLC mint on
  /// both clock lanes (``HlcClock`` and ``HlcTransactionHandle``). Binding a
  /// deterministic monotonically increasing source gives every mint a distinct
  /// physical millisecond, so version-ordering assertions are independent of
  /// wall-clock resolution and machine load. Task-local (matching
  /// ``afterWriteStateBarrierForTesting``) so concurrent tests never leak a
  /// clock into each other; never bound in production, where wall time is used.
  @TaskLocal static var hlcPhysicalNowMsForTesting: (@Sendable () -> UInt64)?

  /// Test seam inside the native calendar backup read, after durable boundaries
  /// have been fetched and before event rows are fetched from the same SQLite
  /// snapshot. A concurrency test uses it to commit a split from a second
  /// connection in that window and prove the bundle cannot observe mixed eras.
  /// It is never bound in production.
  @TaskLocal static var afterCalendarCutoverExportReadForTesting: (@Sendable () -> Void)?

  /// Test seam inside the native task-graph backup read, after task roots have
  /// been fetched and before independently stored edges/children are fetched
  /// from the same SQLite snapshot. Never bound in production.
  @TaskLocal static var afterNativeTaskRowsExportReadForTesting: (@Sendable () -> Void)?

  /// Test seam inside the whole-export snapshot, after active lists have been
  /// fetched and before archived lists are fetched. A second connection can
  /// archive a list in this window to prove the two catalog partitions still
  /// come from one read transaction. Never bound in production.
  @TaskLocal static var afterActiveListsExportReadForTesting: (@Sendable () -> Void)?

  /// Test seam after the Today portion of the atomic widget source has been
  /// read, while the same SQLite transaction and managed-storage lease remain
  /// active. A peer writer can be started here to prove it cannot split the
  /// later list/habit/stat reads into another revision.
  @TaskLocal static var afterWidgetTodayReadForTesting: (@Sendable () -> Void)?

  /// Test seam: invoked inside ``runWriteAttempt``'s `BEGIN IMMEDIATE` body,
  /// immediately after ``assertCommittingDatabaseIdentity(_:expected:)`` passes and
  /// before the mutation body runs — i.e. while the thread holds GRDB's serial
  /// writer queue and the managed-store shared cutover lease. A test pauses here,
  /// starts reset independently, and proves reset's exclusive acquisition waits
  /// until the transaction commits and releases the lease. Task-local (matching
  /// ``afterWriteStateBarrierForTesting``) so concurrent tests never leak a
  /// barrier into each other; never bound in production, where it is `nil` and
  /// the call is a no-op.
  @TaskLocal static var afterIdentityAssertBarrierForTesting: (@Sendable () -> Void)?

  /// Test seam: invoked in the managed open path once a corrupt / structurally
  /// incomplete file has surfaced a quarantine-recoverable fault and the open is
  /// about to enter the EXCLUSIVE-locked quarantine-and-recreate recovery —
  /// AFTER the shared cutover lock is released and BEFORE the exclusive lock is
  /// acquired. It exists so a test can deterministically rendezvous two openers
  /// in that exact window (both having detected the fault against the same
  /// corrupt file, neither yet holding the exclusive lock), exercising the cross-
  /// process quarantine serialization + under-lock re-check without racing real
  /// processes. Task-local (matching ``afterWriteStateBarrierForTesting``) so
  /// concurrent tests never leak a barrier into each other; never bound in
  /// production, where it is `nil` and the call is a no-op.
  @TaskLocal static var beforeManagedQuarantineRecoveryForTesting: (@Sendable () -> Void)?
}
