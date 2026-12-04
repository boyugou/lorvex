import Foundation
import GRDB
import LorvexRuntime
import LorvexStore
import Synchronization
import Testing

@testable import LorvexCore

/// A suspended store takes no lock the system could suspend the process on: the
/// cutover lease, a `flock` on a file in the App Group container, is not taken
/// either, so database work is refused as a suspended connection refuses it, and
/// runs again once the store is resumed.
@Suite(.serialized)
struct DatabaseSuspensionLeaseTests {
  @Test
  func suspendedColdReadCreatesNeitherDatabaseNorLock() async throws {
    try await withManagedFixture { service, database in
      let state = DatabaseSuspension.State { _ in }
      try await DatabaseSuspension.$stateOverride.withValue(state) {
        DatabaseSuspension.suspend()
        await expectSuspended { try await service.getPreference(key: "theme") }
        #expect(!FileManager.default.fileExists(atPath: database.path))
        #expect(!FileManager.default.fileExists(atPath: database.path + ".storage-lock"))
        #expect(state.operations.waitUntilIdle(deadline: Date()))

        DatabaseSuspension.resume()
        let theme = try await service.getPreference(key: "theme")
        #expect(theme == nil)
        #expect(FileManager.default.fileExists(atPath: database.path))
      }
    }
  }

  @Test
  func suspendedFirstWriteDoesNotCreateIdentityLock() async throws {
    try await withManagedFixture { service, database in
      _ = try await service.getPreference(key: "theme")
      let lock = database.path + ".install-identity-lock"
      #expect(!FileManager.default.fileExists(atPath: lock))
      let state = DatabaseSuspension.State { _ in }
      try await DatabaseSuspension.$stateOverride.withValue(state) {
        DatabaseSuspension.suspend()
        await expectSuspended { try await service.setPreference(key: "theme", value: "system") }
        #expect(!FileManager.default.fileExists(atPath: lock))
        #expect(state.operations.waitUntilIdle(deadline: Date()))

        DatabaseSuspension.resume()
        _ = try await service.setPreference(key: "theme", value: "system")
        let theme = try await service.getPreference(key: "theme")
        #expect(theme == "\"system\"")
      }
    }
  }

  @Test
  func suspensionAfterOpenFaultDefersQuarantine() async throws {
    try await withManagedFixture { service, database in
      try FileManager.default.createDirectory(
        at: database.deletingLastPathComponent(), withIntermediateDirectories: true)
      let damaged = Data("not a database".utf8)
      try damaged.write(to: database)
      let state = DatabaseSuspension.State { _ in }
      try await DatabaseSuspension.$stateOverride.withValue(state) {
        await SwiftLorvexCoreService.$beforeManagedQuarantineRecoveryForTesting.withValue({
          #expect(!state.operations.waitUntilIdle(deadline: Date()))
          DatabaseSuspension.suspend()
        }) {
          await expectSuspended { try await service.getPreference(key: "theme") }
        }
        let bytes = try Data(contentsOf: database)
        #expect(bytes == damaged)
        #expect(ManagedStorageGeneration.read(forDatabase: database.path) == nil)
        #expect(state.operations.waitUntilIdle(deadline: Date()))

        DatabaseSuspension.resume()
        let theme = try await service.getPreference(key: "theme")
        #expect(theme == nil)
        #expect(ManagedStorageGeneration.read(forDatabase: database.path) == 1)
      }
    }
  }

  @Test
  func managedWorkIsRefusedWithoutTheLeaseWhileSuspendedAndRunsAfterwards() async throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("lorvex-suspension-lease-\(UUID().uuidString)", isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let dataDir = root.appendingPathComponent("AppSupport").path
    let env = InMemoryDbLocatorEnv(dataDir: dataDir, homeDir: root.path, platform: .current)

    try await SwiftLorvexCoreService.$dbLocatorEnvironmentOverride.withValue(env) {
      let service = SwiftLorvexCoreService(databasePath: nil)
      _ = try await service.setPreference(key: "theme", value: "system")

      // Suspended: refused before any lock, with the error a suspended connection raises.
      await DatabaseSuspension.$suspendedOverride.withValue(true) {
        do {
          _ = try await service.getPreference(key: "theme")
          Issue.record("work ran while the store was suspended")
        } catch let error as DatabaseError {
          #expect(error.resultCode == .SQLITE_ABORT)
        } catch {
          Issue.record("unexpected error \(error)")
        }
      }

      // Resumed: the same work runs.
      let value = try await service.getPreference(key: "theme")
      #expect(value == "\"system\"")
    }
  }

  /// Suspending interrupts a statement, but the operation that ran it holds its
  /// locks until its thread has unwound, so a host waits for the operations in
  /// flight before it lets the system suspend the process.
  @Test
  func suspendingWaitsForTheOperationsInFlight() {
    let state = DatabaseSuspension.State { _ in }
    DatabaseSuspension.$stateOverride.withValue(state) {
      // Nothing in flight: no wait.
      #expect(DatabaseSuspension.suspend(waitingForOperations: 5))
      #expect(DatabaseSuspension.isSuspended)
      DatabaseSuspension.resume()

      // One that ends while the suspension waits. The wait blocks this thread,
      // so the operation ends on a thread of its own: a task would need the
      // cooperative pool, which a full parallel run can keep busy past the bound.
      DatabaseSuspension.operationWillBegin()
      Thread.detachNewThread {
        Thread.sleep(forTimeInterval: 0.04)
        state.operations.leave()
      }
      #expect(DatabaseSuspension.suspend(waitingForOperations: 5))
      DatabaseSuspension.resume()

      // One that does not end: the wait gives up at its bound and says so.
      DatabaseSuspension.operationWillBegin()
      #expect(!DatabaseSuspension.suspend(waitingForOperations: 0.05))
      DatabaseSuspension.operationDidEnd()
    }
  }

  /// A managed operation is counted from before it reads the suspended flag
  /// until its lock is released, and a refused one leaves nothing counted.
  @Test
  func managedOperationsAreCountedWhileTheyHoldTheLease() async throws {
    let fm = FileManager.default
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("lorvex-suspension-count-\(UUID().uuidString)", isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let env = InMemoryDbLocatorEnv(
      dataDir: root.appendingPathComponent("AppSupport").path, homeDir: root.path,
      platform: .current)
    let state = DatabaseSuspension.State { _ in }

    try await DatabaseSuspension.$stateOverride.withValue(state) {
      try await SwiftLorvexCoreService.$dbLocatorEnvironmentOverride.withValue(env) {
        let service = SwiftLorvexCoreService(databasePath: nil)
        _ = try await service.setPreference(key: "theme", value: "system")

        let idleInside = try service.read { _ in
          // In flight: a suspension asked to wait gives up at its bound.
          state.operations.waitUntilIdle(deadline: Date().addingTimeInterval(0.05))
        }
        #expect(!idleInside)
        #expect(state.operations.waitUntilIdle(deadline: Date()))

        DatabaseSuspension.suspend()
        #expect(throws: DatabaseError.self) { try service.read { _ in } }
        #expect(state.operations.waitUntilIdle(deadline: Date()))
        DatabaseSuspension.resume()
      }
    }
  }

  @Test
  func suspendAndResumeTrackTheirOwnState() {
    // A state of its own: the real one is shared with every test running beside
    // this one, and a posted notification flags every connection they hold open.
    let posted = Mutex<[Notification.Name]>([])
    let state = DatabaseSuspension.State { name in posted.withLock { $0.append(name) } }
    DatabaseSuspension.$stateOverride.withValue(state) {
      #expect(!DatabaseSuspension.isSuspended)
      DatabaseSuspension.suspend()
      #expect(DatabaseSuspension.isSuspended)
      DatabaseSuspension.resume()
      #expect(!DatabaseSuspension.isSuspended)
    }
    #expect(posted.withLock { $0 } == [Database.suspendNotification, Database.resumeNotification])
  }

  private func withManagedFixture(
    _ body: (SwiftLorvexCoreService, URL) async throws -> Void
  ) async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let data = root.appending(path: "AppSupport")
    let env = InMemoryDbLocatorEnv(dataDir: data.path, homeDir: root.path, platform: .current)
    try await SwiftLorvexCoreService.$dbLocatorEnvironmentOverride.withValue(env) {
      let service = SwiftLorvexCoreService(databasePath: nil)
      let path = try SwiftLorvexCoreService.managedDatabasePath()
      try await body(service, URL(fileURLWithPath: path))
    }
  }

  private func expectSuspended<T>(_ body: () async throws -> T) async {
    do {
      _ = try await body()
      Issue.record("database work ran after suspension")
    } catch let error as DatabaseError {
      #expect(error.resultCode == .SQLITE_ABORT)
    } catch {
      Issue.record("unexpected error \(error)")
    }
  }
}
