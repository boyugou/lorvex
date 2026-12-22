import GRDB
import Synchronization

/// Names the tables that a store's committed transactions changed, so the
/// surfaces that show them can be read again and the others left alone.
public final class ChangedTables: TransactionObserver, Sendable {
  private struct State {
    var open: Set<String> = []
    var committed: Set<String> = []
  }

  private let state = Mutex(State())

  /// The tables changed by every transaction committed since the last call.
  public func take() -> Set<String> {
    state.withLock { state in
      defer { state.committed = [] }
      return state.committed
    }
  }

  public func observes(eventsOfKind eventKind: DatabaseEventKind) -> Bool { true }

  public func databaseDidChange(with event: DatabaseEvent) {
    state.withLock { _ = $0.open.insert(event.tableName) }
  }

  public func databaseDidCommit(_ db: Database) {
    state.withLock {
      $0.committed.formUnion($0.open)
      $0.open = []
    }
  }

  public func databaseDidRollback(_ db: Database) {
    state.withLock { $0.open = [] }
  }
}
