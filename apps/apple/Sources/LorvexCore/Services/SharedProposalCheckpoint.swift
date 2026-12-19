#if DEBUG
  import Foundation
  import GRDB
  import LorvexSync
  import LorvexStore

  /// Local permission to reopen *one* suggestion receiver. A database
  /// replacement, an account change or a new opt-in must invalidate old taps.
  /// Nothing here grants access to an assistant or publishes local drafts.
  public struct ProposalReceiver: Codable, Equatable, Sendable {
    public enum Alerts: String, Codable, Sendable { case off, discreet, titles }
    public let scope: String
    public let generation: UUID
    public let alerts: Alerts
    fileprivate let workspace: String
    fileprivate static let key = "proposal_receiver_v1"

    public var decisionScope: String {
      SyncRecordName.opaque(entityType: "proposal-queue", entityId: scope + ":" + generation.uuidString)
    }

    fileprivate static func load(_ db: Database) throws -> Self? {
      guard
        let raw = try String.fetchOne(
          db, sql: "SELECT value FROM device_state WHERE key = ?",
          arguments: [key])
      else { return nil }
      let binding = try JSONDecoder().decode(Self.self, from: Data(raw.utf8))
      guard binding.workspace == (try SyncCheckpoints.get(db, key: SyncCheckpoints.keyDatabaseInstanceId))
      else { throw ProposalCheckpointError.changed }
      return binding
    }
  }

  extension SwiftLorvexCoreService {
    /// Creation is explicit. A launch, push or stale notification can only
    /// look up an existing binding, never silently create one.
    public func enableProposalReceiver(scope: String, alerts: ProposalReceiver.Alerts) throws -> ProposalReceiver {
      guard scope.count == 64, scope.utf8.count == 64, scope.allSatisfy(\.isHexDigit)
      else { throw ProposalCheckpointError.invalid }
      return try withStoreCutoverImmediateTransaction { db in
        if let current = try ProposalReceiver.load(db) {
          guard current.scope == scope, current.alerts == alerts else { throw ProposalCheckpointError.changed }
          return current
        }
        let receiver = try ProposalReceiver(
          scope: scope, generation: UUID(), alerts: alerts,
          workspace: SyncCheckpoints.getOrCreateDatabaseInstanceId(db))
        let value = String(decoding: try JSONEncoder().encode(receiver), as: UTF8.self)
        try db.execute(
          sql: "INSERT INTO device_state (key, value) VALUES (?, ?)",
          arguments: [ProposalReceiver.key, value])
        return receiver
      }
    }

    public func proposalReceiver() throws -> ProposalReceiver? {
      try read { db in try ProposalReceiver.load(db) }
    }

    public func disableProposalReceiver(_ receiver: ProposalReceiver) throws {
      try withStoreCutoverImmediateTransaction { db in
        guard try ProposalReceiver.load(db) == receiver else { throw ProposalCheckpointError.changed }
        let prefix = try ProposalCheckpoint.keys(receiver.decisionScope)
        try db.execute(
          sql: "DELETE FROM device_state WHERE key = ? OR key GLOB ?",
          arguments: [ProposalReceiver.key, prefix + "*"])
      }
    }
  }

  public enum ProposalCheckpointError: Error, Equatable {
    case changed, invalid, incomplete, full
  }

  /// An opaque local receipt. Only a byte-for-byte match can advance or
  /// consume it, even across two independently opened database connections.
  public struct ProposalCheckpoint: Sendable {
    private static let prefix = "proposal_decision_v1."
    private static let maximumBytes = 2 * 1024 * 1024
    fileprivate let key: String
    public let id: UUID
    public let value: String

    public init(scope: String, id: UUID, value: String) throws {
      guard scope.utf8.count == 64, scope.allSatisfy(\.isHexDigit),
        !value.isEmpty, value.utf8.count <= Self.maximumBytes
      else { throw ProposalCheckpointError.invalid }
      self.key = Self.prefix + scope + "." + id.uuidString.lowercased()
      self.id = id
      self.value = value
    }

    fileprivate func replace(in db: Database, with next: Self?) throws {
      if let next {
        guard key == next.key else { throw ProposalCheckpointError.invalid }
        try db.execute(
          sql: "UPDATE device_state SET value = ? WHERE key = ? AND value = ?",
          arguments: [next.value, key, value])
      } else {
        try db.execute(sql: "DELETE FROM device_state WHERE key = ? AND value = ?", arguments: [key, value])
      }
      guard db.changesCount == 1 else { throw ProposalCheckpointError.changed }
    }

    fileprivate static func keys(_ scope: String) throws -> String {
      guard scope.utf8.count == 64, scope.allSatisfy(\.isHexDigit) else { throw ProposalCheckpointError.invalid }
      return prefix + scope + "."
    }

    fileprivate func insert(in db: Database) throws {
      let count =
        try Int.fetchOne(
          db, sql: "SELECT COUNT(*) FROM device_state WHERE key GLOB ?",
          arguments: [Self.prefix + "*"]) ?? 0
      guard count < 64 else { throw ProposalCheckpointError.full }
      try db.execute(
        sql: "INSERT INTO device_state (key, value) VALUES (?, ?) ON CONFLICT(key) DO NOTHING",
        arguments: [key, value])
      guard db.changesCount == 1 else { throw ProposalCheckpointError.changed }
    }
  }

  extension SwiftLorvexCoreService {
    public func checkpointIDs(scope: String) throws -> [UUID] {
      let prefix = try ProposalCheckpoint.keys(scope)
      return try read { db in
        try String.fetchAll(
          db, sql: "SELECT key FROM device_state WHERE key GLOB ? ORDER BY key",
          arguments: [prefix + "*"]
        ).map { key in
          guard let id = UUID(uuidString: String(key.dropFirst(prefix.count))) else {
            throw ProposalCheckpointError.invalid
          }
          return id
        }
      }
    }

    public func checkpoint(scope: String, id: UUID) throws -> ProposalCheckpoint? {
      let key = try ProposalCheckpoint.keys(scope) + id.uuidString.lowercased()
      return try read { db in
        guard
          let value = try String.fetchOne(
            db, sql: "SELECT value FROM device_state WHERE key = ?",
            arguments: [key])
        else { return nil }
        return try ProposalCheckpoint(scope: scope, id: id, value: value)
      }
    }

    public func stageDecision(_ receipt: ProposalCheckpoint, receiver: ProposalReceiver? = nil) throws {
      try write { db in
        if let receiver {
          guard try ProposalReceiver.load(db) == receiver,
            receipt.key.hasPrefix(try ProposalCheckpoint.keys(receiver.decisionScope))
          else { throw ProposalCheckpointError.changed }
        }
        try receipt.insert(in: db)
      }
    }

    /// Even after a reset or opt-out during a fetch, a response cannot
    /// populate a fresh store whose matching intent no longer exists.
    public func advanceDecision(
      _ receipt: ProposalCheckpoint, to next: ProposalCheckpoint?, applying entities: [SyncEnvelope] = []
    ) throws {
      if entities.isEmpty {
        try write { db in try receipt.replace(in: db, with: next) }
        return
      }
      _ = try applyInboundAttempt(entities, undecodable: 0) { db, complete in
        guard complete else { throw ProposalCheckpointError.incomplete }
        try receipt.replace(in: db, with: next)
      }
    }

    /// Dropping a sharing generation invalidates in-flight local applies.
    /// A request already accepted by the server cannot be recalled.
    public func forgetDecisions(scope: String) throws {
      let prefix = try ProposalCheckpoint.keys(scope)
      try write { db in
        try db.execute(sql: "DELETE FROM device_state WHERE key GLOB ?", arguments: [prefix + "*"])
      }
    }
  }
#endif
