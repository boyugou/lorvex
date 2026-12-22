import Foundation
import GRDB
import LorvexRuntime
import Synchronization

/// Releases the managed store's file locks for as long as the host process is
/// suspended.
///
/// iOS terminates a process with `0xdead10cc` when the system suspends it while
/// it holds a lock on a file in a shared App Group container. The Lorvex
/// database is such a file, and its connections take the write lock up front
/// (`BEGIN IMMEDIATE`) and wait out contention for up to five seconds, so an
/// ordinary write still in flight when the app is backgrounded is precisely the
/// case the system kills for.
///
/// ``suspend()`` tells every connection `LorvexStore` opened to stop acquiring
/// locks: database work then raises `SQLITE_ABORT` or `SQLITE_INTERRUPT` until
/// ``resume()``. The sync pipeline classifies both as transient and retries
/// them without charging any retry budget, so suspending costs a deferred write
/// rather than a lost one.
///
/// A host whose process the system can suspend must pair the two calls: post
/// ``suspend()`` as it leaves the foreground, and ``resume()`` before it next
/// touches the database — including at the start of a background-task handler,
/// which runs while the app is otherwise backgrounded. Hosts the system does
/// not suspend this way (macOS) need neither; the notifications are simply
/// never posted and every connection behaves as if this type did not exist.
///
/// A process-wide flag refuses new opens and lock acquisitions. Open
/// connections also observe suspension so they can interrupt running SQLite
/// statements. Work started by the system in a backgrounded process — an App
/// Intent or a notification action — uses ``withBackgroundAccess(_:)`` to
/// resume the store for the duration of that work.
public enum DatabaseSuspension {
  /// The suspended flag and how a change of it reaches the open connections.
  /// There is one for the process; a test binds its own (``stateOverride``) so it
  /// can exercise ``suspend()`` and ``resume()`` without flagging the connections
  /// of the tests running beside it.
  final class State: Sendable {
    /// Whether the last call was ``suspend()``. The notifications reach only the
    /// connections open when they are posted, so this is what tells a connection
    /// opened later, and the cutover lease, that the process is on its way to being
    /// suspended.
    let suspended = Mutex<Bool>(false)
    let post: @Sendable (Notification.Name) -> Void
    /// Counts open, maintenance and transaction work from before it can
    /// acquire an App Group lock until it has released those locks.
    let operations = OperationGate()

    init(post: @escaping @Sendable (Notification.Name) -> Void) { self.post = post }
  }

  /// A count of operations in flight that a thread can wait on.
  final class OperationGate: @unchecked Sendable {
    private let condition = NSCondition()
    private var count = 0

    func enter() {
      condition.lock()
      count += 1
      condition.unlock()
    }

    func leave() {
      condition.lock()
      count -= 1
      if count == 0 { condition.broadcast() }
      condition.unlock()
    }

    /// Blocks until no operation is in flight or `deadline` passes, and
    /// returns whether none is.
    func waitUntilIdle(deadline: Date) -> Bool {
      condition.lock()
      defer { condition.unlock() }
      while count > 0 {
        if !condition.wait(until: deadline) { return count == 0 }
      }
      return true
    }
  }

  private static let processState = State { name in
    NotificationCenter.default.post(name: name, object: nil)
  }

  /// Test-only isolation hook: a state bound here replaces the process-wide one for
  /// the work running inside the binding. Product code never binds it.
  @TaskLocal static var stateOverride: State?

  private static var state: State { stateOverride ?? processState }

  /// Test-only isolation hook: a value bound here is what ``isSuspended`` reports
  /// for the work running inside the binding, so a test can see the suspended
  /// store without touching the process-wide state concurrent tests share.
  /// Product code never binds it.
  @TaskLocal static var suspendedOverride: Bool?

  /// Whether the store is suspended: ``suspend()`` was the last call.
  public static var isSuspended: Bool {
    suspendedOverride ?? state.suspended.withLock { $0 }
  }

  /// Stop the managed store from acquiring new database locks. Idempotent.
  public static func suspend() {
    let state = state
    state.suspended.withLock { $0 = true }
    state.post(Database.suspendNotification)
  }

  /// ``suspend()``, then wait up to `timeout` seconds for the store operations
  /// already in flight to end, and return whether they all did.
  ///
  /// Suspending interrupts a running statement, but the operation that ran it
  /// still holds its locks until its thread has rolled back and returned. A
  /// host that lets the system suspend the process the moment it has posted
  /// the suspension can be suspended inside that gap, which is the very
  /// termination suspending exists to prevent; waiting here, before the host
  /// gives up its background time, closes it. The wait blocks the calling
  /// thread. The operations run on other threads and need nothing from the
  /// caller, and they end within milliseconds of the interrupt.
  ///
  /// An interrupt stops the statement running at that moment. A long read that
  /// was between two statements goes on with the next, so the interrupt is
  /// repeated until the operations have ended.
  @discardableResult
  public static func suspend(waitingForOperations timeout: TimeInterval) -> Bool {
    let state = state
    let deadline = Date().addingTimeInterval(timeout)
    suspend()
    while !state.operations.waitUntilIdle(deadline: min(deadline, Date().addingTimeInterval(0.02))) {
      guard Date() < deadline else { return false }
      state.post(Database.suspendNotification)
    }
    return true
  }

  /// Marks the start of a store operation that takes the storage lock. Call it
  /// before reading ``isSuspended``: a suspension then either sees the
  /// operation and waits for it, or the operation sees the suspension and
  /// takes no lock. Balance it with ``operationDidEnd()``.
  public static func operationWillBegin() { state.operations.enter() }

  /// Marks the end of an operation begun with ``operationWillBegin()``, after
  /// its locks are released.
  public static func operationDidEnd() { state.operations.leave() }

  static func requireActive() throws {
    if isSuspended { throw suspendedError }
  }

  /// A wait for an App Group lock must stop when its host suspends. In
  /// particular, a writer waiting for the cutover lock may already hold
  /// the outer install-identity lock.
  static var storageLockConfiguration: ManagedStorageLock.LockConfiguration {
    .init(checkAvailability: requireActive)
  }

  /// Let the managed store acquire database locks again. Idempotent, and
  /// required before database work that follows a ``suspend()``.
  public static func resume() {
    let state = state
    state.suspended.withLock { $0 = false }
    state.post(Database.resumeNotification)
  }

  /// The error database work meets, without taking any lock, while the store is
  /// suspended. It is the one a suspended connection raises, so the sync
  /// pipeline already treats it as transient and retries it for free.
  static var suspendedError: DatabaseError {
    DatabaseError(
      resultCode: .SQLITE_ABORT,
      message: "Database access is suspended while the app is in the background.")
  }

  /// How a host takes the store back for the length of a piece of background
  /// work and gives it up again afterwards.
  ///
  /// The iOS app owns what decides this — whether the process is in the
  /// background and how many pieces of work are using the store — so it supplies
  /// both calls and ``withBackgroundAccess(_:)`` makes them around work that
  /// other modules start. ``begin`` resumes the store before the work. ``end``
  /// runs after the work however it ended, and suspends the store again only
  /// when the app is still in the background and no other work is using it.
  public struct BackgroundAccess: Sendable {
    public let begin: @Sendable () async -> Void
    public let end: @Sendable () async -> Void

    public init(
      begin: @escaping @Sendable () async -> Void,
      end: @escaping @Sendable () async -> Void
    ) {
      self.begin = begin
      self.end = end
    }
  }

  private static let installedBackgroundAccess = Mutex<BackgroundAccess?>(nil)

  /// Test-only isolation hook: a value bound here takes the place of the
  /// installed access for the work running inside the binding, so a test can
  /// watch the bracket without touching the process-wide installation that
  /// concurrent tests share. Product code never binds it.
  @TaskLocal static var backgroundAccessOverride: BackgroundAccess?

  /// Installs the host's ``BackgroundAccess``, which
  /// ``withBackgroundAccess(_:)`` uses. The iOS app installs it once at launch.
  /// Without one the bracket runs its work unchanged, which is right for hosts
  /// that never suspend the store (macOS, extension processes). Passing `nil`
  /// removes it.
  public static func installBackgroundAccess(_ access: BackgroundAccess?) {
    installedBackgroundAccess.withLock { $0 = access }
  }

  /// The installed ``BackgroundAccess``, for work that cannot be handed over as
  /// a closure because it is isolated to an actor: the caller awaits `begin`,
  /// does the work, and awaits `end`, however the work ended. Nil where no
  /// host installed one, where the work runs unchanged.
  public static var backgroundAccess: BackgroundAccess? {
    backgroundAccessOverride ?? installedBackgroundAccess.withLock { $0 }
  }

  /// Runs `body` with the store resumed for its duration, through the installed
  /// ``BackgroundAccess``, and returns or throws what `body` does.
  ///
  /// Wrap work that writes to the store and can start while the app is in the
  /// background. A write that reuses a connection suspended earlier fails with
  /// `SQLITE_ABORT`, so without the bracket a Shortcuts action or a task
  /// reminder's button could do nothing and report a failure. Brackets may
  /// nest; the store is suspended again only when the outermost one ends and
  /// the app is in the background.
  public static func withBackgroundAccess<Value>(
    _ body: () async throws -> Value
  ) async rethrows -> Value {
    try await withBackgroundAccess(backgroundAccess, body)
  }

  /// ``withBackgroundAccess(_:)`` through an explicit `access`; `nil` runs
  /// `body` unchanged.
  public static func withBackgroundAccess<Value>(
    _ access: BackgroundAccess?,
    _ body: () async throws -> Value
  ) async rethrows -> Value {
    guard let access else { return try await body() }
    await access.begin()
    do {
      let value = try await body()
      await access.end()
      return value
    } catch {
      await access.end()
      throw error
    }
  }
}
