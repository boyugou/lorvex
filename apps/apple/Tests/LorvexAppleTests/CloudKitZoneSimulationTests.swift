import CloudKit
import Foundation
import GRDB
import LorvexDomain
import LorvexSync
import XCTest

@testable import LorvexCloudSync
@testable import LorvexCore

/// Random edits on several devices that sync through one simulated CloudKit
/// zone.
///
/// Each device is a real database behind a real ``CloudSyncController``. Only
/// `CKSyncEngine` and the server are simulated: the zone keeps the newest
/// version of each record with its change tag, refuses a save based on an older
/// tag and returns its own copy, and hands out changes from a device's position
/// in pages. Fetches break off, replies get lost, edits land while a save is in
/// flight, and devices join and restart along the way.
///
/// Once every device has nothing left to send or fetch, they must hold the
/// same records, and so must a new device that reads the zone from the start.
/// Odd seeds settle through `syncNow()`; even seeds settle through what the
/// engine does on its own, so a record that waits for a later edit or an
/// explicit sync shows as a failure.
///
/// `LORVEX_ZONE_SIM_SEEDS`, `LORVEX_ZONE_SIM_STEPS` and
/// `LORVEX_ZONE_SIM_FIRST_SEED` widen or move a run for a soak.
final class CloudKitZoneSimulationTests: XCTestCase {
  func testDevicesConvergeThroughOneZone() async throws {
    let environment = ProcessInfo.processInfo.environment
    let seeds = Int(environment["LORVEX_ZONE_SIM_SEEDS"] ?? "") ?? 6
    let steps = Int(environment["LORVEX_ZONE_SIM_STEPS"] ?? "") ?? 100
    let firstSeed = UInt64(environment["LORVEX_ZONE_SIM_FIRST_SEED"] ?? "") ?? 1
    var failures: [String] = []
    for seed in firstSeed..<(firstSeed + UInt64(seeds)) {
      let problems = try await ZoneSimulation(seed: seed).run(steps: steps)
      if !problems.isEmpty { failures.append("seed \(seed): " + problems.joined(separator: "\n")) }
    }
    XCTAssertTrue(failures.isEmpty, "\n" + failures.joined(separator: "\n\n"))
  }
}

/// SplitMix64, so a seed replays the same choices.
struct SimulationRandom: RandomNumberGenerator {
  private var state: UInt64

  init(seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }

  mutating func below(_ bound: Int) -> Int { Int(next() % UInt64(bound)) }
  mutating func chance(_ percent: Int) -> Bool { below(100) < percent }
  mutating func pick<T>(_ items: [T]) -> T? { items.isEmpty ? nil : items[below(items.count)] }
}

// MARK: - The zone

/// The server side of the record zone. A record's change tag is the zone
/// revision that wrote it.
private final class SimulatedZone {
  struct Slot {
    let record: CKRecord
    let revision: Int
  }

  private(set) var slots: [String: Slot] = [:]
  private(set) var revision = 0

  /// Saves `record` when it is based on the current version, or refuses it with the server's copy.
  func save(_ record: CKRecord, basedOn base: Int?) -> Slot? {
    let name = record.recordID.recordName
    if let current = slots[name], current.revision != base { return current }
    revision += 1
    slots[name] = Slot(record: record.copy() as! CKRecord, revision: revision)
    return nil
  }

  func changes(after position: Int, limit: Int) -> [Slot] {
    Array(
      slots.values.filter { $0.revision > position }.sorted { $0.revision < $1.revision }
        .prefix(limit))
  }
}

/// A device's record cache. The archived system fields cannot carry a
/// simulated change tag, so the store remembers which revision of a record the
/// device was last given and files that with the archive.
private final class ChangeTagStore: CloudSyncRecordSystemFieldsStoring, @unchecked Sendable {
  private let lock = NSLock()
  private var given: [String: Int] = [:]
  private var cached: [String: (fields: Data, revision: Int?)] = [:]

  func give(_ name: String, revision: Int) { lock.withLock { given[name] = revision } }
  func revision(of name: String) -> Int? { lock.withLock { cached[name]?.revision } }

  func systemFields(accountIdentifier: String, zoneName: String, recordName: String) async -> Data? {
    lock.withLock { cached[recordName]?.fields }
  }
  func store(
    _ systemFields: Data, accountIdentifier: String, zoneName: String, recordName: String
  ) async {
    lock.withLock { cached[recordName] = (systemFields, given[recordName]) }
  }
  func remove(accountIdentifier: String, zoneName: String, recordName: String) async {
    lock.withLock { cached[recordName] = nil }
  }
  func removeAll(accountIdentifier: String, zoneName: String) async { await removeAll() }
  func removeAll() async { lock.withLock { cached = [:] } }
}

// MARK: - A device

private final class SimulatedDevice: @unchecked Sendable {
  final class Position: @unchecked Sendable { var revision = 0 }
  /// How far the device's clock runs ahead of the real one.
  final class Clock: @unchecked Sendable { var advance: TimeInterval = 0 }

  let name: String
  let core: SwiftLorvexCoreService
  let controller: CloudSyncController
  let engines = FakeCloudSyncEngineBox()
  let tags = ChangeTagStore()
  let clock = Clock()
  var position = Position()
  var joined = false

  init(name: String) throws {
    self.name = name
    core = try SwiftLorvexCoreService.inMemory()
    controller = CloudSyncController(
      store: core, accountChecker: StubAccountStatusChecker(),
      accountIdentifier: MutableAccountIdentifier("account-a"),
      accountIdentityStore: InMemoryCloudSyncAccountIdentityStore(),
      pauseStore: InMemoryCloudSyncPauseStateStore(), systemFieldsStore: tags,
      recreateZone: { _ in }, makeEngine: engines.factory)
  }

  /// A record that waits for a retry goes out on the first foreground after
  /// its deadline.
  func openNextDay() async {
    clock.advance += 86_400
    await controller.setClock { [clock] in Date(timeIntervalSinceNow: clock.advance) }
    await controller.noteLocalChanges()
  }

  func unsentRows() throws -> [String] {
    try core.read { db in
      try String.fetchAll(
        db,
        sql: """
          SELECT entity_type || ' ' || entity_id || ' ' || operation || ' @' || version || ' '
            || COALESCE(disposition, 'active') || ' ' || COALESCE(last_error, '')
          FROM sync_outbox WHERE synced_at IS NULL AND entity_type != 'ai_changelog' ORDER BY id
          """)
    }
  }
}

// MARK: - The simulation

private final class ZoneSimulation: @unchecked Sendable {
  private let seed: UInt64
  private var random: SimulationRandom
  private let zone = SimulatedZone()
  private var devices: [SimulatedDevice] = []
  private let edits: SimulationEdits
  private var settling = false
  private var problems: [String] = []
  private var trace: [String] = []

  init(seed: UInt64) throws {
    self.seed = seed
    random = SimulationRandom(seed: seed)
    edits = SimulationEdits(seed: seed &* 31 &+ 7)
    for index in 0..<(2 + random.below(2)) { devices.append(try makeDevice("D\(index)")) }
  }

  private func makeDevice(_ name: String) throws -> SimulatedDevice {
    let device = try SimulatedDevice(name: name)
    device.engines.configure = { [weak self, weak device] engine in
      guard let device else { return }
      let position = SimulatedDevice.Position()
      position.revision = engine.initialState.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
      device.position = position
      engine.onFetch = { [weak self, weak device, unowned engine] in
        guard let self, let device else { return }
        try await self.fetch(device, engine, position)
      }
      engine.onSend = { [weak self, weak device, unowned engine] in
        guard let self, let device else { return }
        try await self.send(device, engine)
      }
    }
    return device
  }

  func run(steps: Int) async throws -> [String] {
    for step in 0..<steps {
      let device = devices[random.below(devices.count)]
      if !device.joined, random.chance(step < 5 ? 40 : 12) {
        device.joined = true
        _ = await device.controller.start()
        note("\(device.name) turns on sync")
      }
      switch random.below(100) {
      case 0..<70: await edit(device)
      case 70..<80: await automaticFetch(device)
      case 80..<90: await automaticSend(device)
      case 90..<97: await explicitSync(device)
      default:
        guard device.joined else { continue }
        await device.controller.stop()
        _ = await device.controller.start()
        note("\(device.name) restarts")
      }
    }
    try await settle()
    try await compare()
    return problems
  }

  private func note(_ text: String) { trace.append(text) }

  private func edit(_ device: SimulatedDevice) async {
    if let unexpected = await edits.perform(on: device.core, name: device.name) {
      problems.append(unexpected)
    }
    if let done = edits.last { note("\(device.name): \(done)") }
    if device.joined, random.chance(60) { await device.controller.scheduleLocalChanges() }
  }

  // MARK: Traffic

  private func automaticFetch(_ device: SimulatedDevice) async {
    guard device.joined, let engine = device.engines.latest else { return }
    try? await engine.fetchChanges(.init())
    await device.controller.refetch?.value
  }

  private func automaticSend(_ device: SimulatedDevice) async {
    guard device.joined, let engine = device.engines.latest,
      !engine.pendingRecordZoneChanges.isEmpty
    else { return }
    try? await engine.sendChanges(.init())
  }

  private func explicitSync(_ device: SimulatedDevice) async {
    guard device.joined else { return }
    _ = try? await device.controller.syncNow()
  }

  private func fetch(
    _ device: SimulatedDevice, _ engine: FakeCloudSyncEngine, _ position: SimulatedDevice.Position
  ) async throws {
    while true {
      let page = zone.changes(after: position.revision, limit: 1 + random.below(40))
      guard let last = page.last else { break }
      for slot in page { device.tags.give(slot.record.recordID.recordName, revision: slot.revision) }
      note("\(device.name) fetches " + page.map { describe($0.record) }.joined(separator: ", "))
      await device.controller.handleFetchedRecords(page.map { $0.record.copy() as! CKRecord })
      position.revision = last.revision
      await device.controller.handleStateUpdate(Data(String(position.revision).utf8))
      if !settling, random.chance(12) { throw CKError(.networkFailure) }
    }
    await device.controller.handleDidFetchChanges()
  }

  private func send(_ device: SimulatedDevice, _ engine: FakeCloudSyncEngine) async throws {
    if engine.queuesZoneSave {
      await device.controller.handleSentDatabaseChanges(
        savedZoneIDs: [TestCloudSync.lorvexZone], failedZoneSaves: [], deletedZoneIDs: [],
        failedZoneDeletes: [:])
    }
    var conflicts: [CKRecord.ID: any Error] = [:]
    for _ in 0..<400 {
      let batch = await device.controller.nextBatch(scope: .all)
      if batch.isEmpty { break }
      let bases = batch.map { device.tags.revision(of: $0.recordID.recordName) }
      engine.remove(pendingRecordZoneChanges: batch.map { .saveRecord($0.recordID) })
      if !settling, random.chance(15) { await edit(device) }
      let isOffline = !settling && random.chance(4)
      var saved: [CKRecord] = []
      var failed: [(CKRecord, CKError)] = []
      for (record, base) in zip(batch, bases) {
        let name = record.recordID.recordName
        if isOffline {
          engine.add(pendingRecordZoneChanges: [.saveRecord(record.recordID)])
          failed.append((record, CKError(.networkFailure)))
        } else if let current = zone.save(record, basedOn: base) {
          device.tags.give(name, revision: current.revision)
          note("\(device.name) conflicts on \(describe(record)) with \(describe(current.record))")
          let error = CKError(
            .serverRecordChanged,
            userInfo: [
              CKRecordChangedErrorServerRecordKey: current.record.copy(),
              CKRecordChangedErrorClientRecordKey: record,
            ])
          conflicts[record.recordID] = error
          failed.append((record, error))
        } else if !settling, random.chance(3) {
          note("\(device.name) saves \(describe(record)), reply lost")
          failed.append((record, CKError(.serverResponseLost)))
        } else {
          device.tags.give(name, revision: zone.revision)
          note("\(device.name) saves \(describe(record))")
          saved.append(record)
        }
      }
      await device.controller.handleSentRecords(saved: saved, failed: failed)
      if isOffline { throw CKError(.networkFailure) }
      if !conflicts.isEmpty, random.chance(30) { break }
    }
    if !conflicts.isEmpty {
      throw CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: conflicts])
    }
  }

  // MARK: The end state

  private func settle() async throws {
    settling = true
    let automatically = seed % 2 == 0
    for device in devices where !device.joined {
      device.joined = true
      _ = await device.controller.start()
    }
    if automatically {
      // The last edits announce themselves; nothing else is announced later.
      for device in devices { await device.controller.scheduleLocalChanges() }
    }
    var days = 0
    for _ in 0..<60 {
      let before = zone.revision
      for device in devices {
        if automatically {
          await automaticFetch(device)
          await automaticSend(device)
        } else {
          await explicitSync(device)
        }
      }
      let isQuiet = devices.allSatisfy {
        $0.position.revision == zone.revision
          && $0.engines.latest?.pendingRecordZoneChanges.isEmpty == true
      }
      if zone.revision == before, isQuiet {
        let waiting = try devices.filter { try !$0.unsentRows().isEmpty }
        if !waiting.isEmpty, days < 3 {
          days += 1
          for device in waiting { await device.openNextDay() }
          continue
        }
        for device in waiting {
          problems.append("\(device.name) holds unsent rows: \(try device.unsentRows().prefix(4))")
        }
        return
      }
    }
    problems.append(
      "the devices did not settle within 60 rounds; the last traffic:\n"
        + trace.suffix(12).map { "  " + $0 }.joined(separator: "\n"))
  }

  private func compare() async throws {
    devices.append(try makeDevice("New"))
    try await settle()
    let everyone = devices
    let sent = try everyone.map { device in
      try device.core.read { db in
        try String.fetchAll(
          db,
          sql: """
            SELECT id || ' ' || entity_type || ' ' || entity_id || ' ' || operation || ' @' || version
              || ' synced ' || COALESCE(synced_at, 'never')
            FROM sync_outbox ORDER BY id
            """)
      }
    }
    let states = try everyone.map { try liveRecords(of: $0.core) }
    var suspects: [String] = []
    for (device, state) in zip(everyone, states).dropFirst() where state != states[0] {
      let onlyFirst = states[0].filter { state[$0.key] != $0.value }
      let onlyOther = state.filter { states[0][$0.key] != $0.value }
      problems.append(
        "\(everyone[0].name) and \(device.name) differ:\n"
          + lines(onlyFirst, "only \(everyone[0].name)") + lines(onlyOther, "only \(device.name)"))
      suspects += (onlyFirst.keys.sorted().prefix(3) + onlyOther.keys.sorted().prefix(3))
    }
    for device in everyone {
      let (parked, broken) = try device.core.read { db in
        (
          try String.fetchAll(
            db,
            sql: "SELECT envelope_entity_type || ' ' || envelope_entity_id || ': ' || reason FROM sync_pending_inbox"),
          try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").count
        )
      }
      if !parked.isEmpty { problems.append("\(device.name) still parks \(parked.prefix(4))") }
      if broken != 0 { problems.append("\(device.name) has \(broken) broken references") }
    }
    guard !problems.isEmpty else { return }
    var ids = Set(suspects.flatMap { $0.split(separator: " ")[1].split(separator: ":").map(String.init) })
    for state in states {
      for suspect in suspects {
        guard let record = state[suspect], let brace = record.firstIndex(of: "{"),
          case .object(let payload)? = JSONValue.parse(String(record[brace...]))
        else { continue }
        for field in ["task_id", "habit_id"] {
          if case .string(let parent)? = payload[field] { ids.insert(parent) }
        }
      }
    }
    for device in everyone {
      // What happened to a record under an id merged away explains its winner.
      ids.formUnion(
        try device.core.read { db in
          try Row.fetchAll(db, sql: "SELECT source_id, target_id FROM sync_entity_redirects")
        }.filter { ids.contains($0["target_id"]) }.map { $0["source_id"] })
    }
    for (device, rows) in zip(everyone, sent) {
      let about = rows.filter { row in ids.contains { row.contains($0) } }
      problems.append("\(device.name) sent or queued:\n" + about.map { "  \($0)" }.joined(separator: "\n"))
    }
    for id in ids.sorted().prefix(8) {
      let about = String(id.prefix(18))
      problems.append(
        "history of \(id):\n"
          + trace.compactMap { line -> String? in
            guard line.contains(about) else { return nil }
            guard line.contains(" fetches ") else { return "  " + line }
            let parts = line.components(separatedBy: " fetches ")
            return "  \(parts[0]) fetches "
              + parts[1].components(separatedBy: ", ").filter { $0.contains(about) }
              .joined(separator: ", ")
          }.prefix(45).joined(separator: "\n"))
    }
  }

  private func lines(_ records: [String: String], _ label: String) -> String {
    records.sorted { $0.key < $1.key }.prefix(5)
      .map { "  \(label): \($0.key) \($0.value.prefix(2400))\n" }.joined()
  }

  /// Every live record of a database by type and id, read back as the payloads
  /// a full upload would send.
  private func liveRecords(of core: SwiftLorvexCoreService) throws -> [String: String] {
    _ = try core.enqueueFullResyncBackfill()
    var records: [String: String] = [:]
    while true {
      let page = try core.pendingOutbound()
      if page.isEmpty { return records }
      for envelope in page.map(\.envelope) where envelope.operation == .upsert {
        records["\(envelope.entityType) \(envelope.entityId)"] = "\(envelope.version) \(envelope.payload)"
      }
      try core.markOutboundSynced(outboxIds: page.map(\.outboxId))
    }
  }

  private func describe(_ record: CKRecord) -> String {
    guard case .decoded(let envelope) = CloudSyncEnvelopeRecord.decode(record) else { return "?" }
    var ids = envelope.entityId.split(separator: ":").map(String.init)
    if envelope.entityType == .entityRedirect,
      case .object(let alias)? = JSONValue.parse(envelope.payload),
      case .string(let source)? = alias["source_id"], case .string(let target)? = alias["target_id"]
    {
      ids = [source, target]
    }
    let id = ids.map { String($0.prefix(18)) }.joined(separator: ":")
    return "\(envelope.entityType) \(id) \(envelope.operation) @\(envelope.version.description.dropFirst(5).prefix(18))"
  }
}

extension CloudSyncController {
  fileprivate func setClock(_ clock: @escaping @Sendable () -> Date) { now = clock }
}
