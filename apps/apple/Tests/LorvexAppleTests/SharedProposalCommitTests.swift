#if DEBUG
  import CloudKit
  import Foundation
  import LorvexCore
  import LorvexSync
  import Testing
  @testable import LorvexCloudSync

  /// Real record codecs and independent SQLite stores. Only the server's
  /// conditional save, atomicity and network failures are simulated.
  actor MemoryProposalZone: ProposalZone {
    let scope: String
    init(scope: String = "account-a") { self.scope = scope }
    private let zone = CKRecordZone.ID(zoneName: "LorvexProposalQA-test", ownerName: CKCurrentUserDefaultName)
    private var records: [String: CKRecord] = [:]
    private var generation = 0
    private var fault: Fault?
    enum Fault: Error { case beforeCommit, lostReply, missingChild, disconnectAfterSave, invalidChild }
    private var disconnected = false
    private(set) var attempts: [[SyncEnvelope]] = []
    func disconnect() { disconnected = true }
    func reconnect() { disconnected = false }
    private var beforeDelivery: (@Sendable () throws -> Void)?
    func interceptDelivery(_ action: @escaping @Sendable () throws -> Void) { beforeDelivery = action }

    func failNext(_ fault: Fault) { self.fault = fault }
    var count: Int { records.count }

    func fetch(_ id: UUID) throws -> ProposalSnapshot? {
      if disconnected { throw Fault.disconnectAfterSave }
      guard let record = records[CloudKitProposalZone.key(id)] else { return nil }
      return try ProposalSnapshot(
        record: CloudKitProposalZone.decode(record, in: zone), tag: String(generation), scope: scope)
    }

    func saveAtomically(_ change: ProposalChange) throws {
      try saveAtomically(change, at: Date())
    }

    func saveAtomically(_ change: ProposalChange, at now: Date) throws {
      let fault = self.fault
      if fault != .invalidChild && fault != .missingChild { self.fault = nil }
      attempts.append(change.entities)
      try change.check(current: fetch(change.record.id), now: now)
      let batch = try CloudKitProposalZone.records(for: change, updating: nil, in: zone)
      var next = records
      for item in batch {
        if item.recordType != CloudKitProposalZone.recordType {
          guard next[item.recordID.recordName] == nil else { throw ProposalCommitError.changed }
        }
        next[item.recordID.recordName] = item
      }
      if fault == .beforeCommit { throw Fault.beforeCommit }
      generation += 1
      records = next
      if fault == .lostReply { throw Fault.lostReply }
      if fault == .disconnectAfterSave { disconnected = true; throw Fault.disconnectAfterSave }
    }

    func fetchEntities(_ keys: [String]) throws -> [SyncEnvelope] {
      var result = try keys.map { key in
        guard let record = records[key], let entity = CloudSyncEnvelopeRecord.envelope(from: record)
        else { throw ProposalCommitError.incomplete }
        return entity
      }
      if fault == .invalidChild, !result.isEmpty {
        fault = nil
        result[result.count - 1].payload = ""
      }
      if fault == .missingChild {
        fault = nil
        _ = result.popLast()
      }
      try beforeDelivery?()
      beforeDelivery = nil
      return result
    }
  }

  struct SharedProposalCommitTests {
    private func sample() async throws -> (ProposalRecord, TaskSuggestion) {
      let publisher = try SwiftLorvexCoreService.inMemory()
      let first = LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06")
      let draft = TaskCreateDraft(
        title: "Review the gallery proof", notes: "Bring a pencil",
        estimatedMinutes: 25, dueDate: first, plannedDate: first, plannedTime: 480..<505,
        rawInput: "not part of the shared offer", recurrence: .init(freq: .weekly, byDay: ["WE"]))
      let created = Date()
      _ = try await publisher.proposeTaskForMcp(
        draft: draft, checklist: ["Check colors", "Call the studio"],
        reminders: ["2038-01-06T15:50:00Z"], reason: "The studio meets on Thursdays", reference: "private-reference")
      let snapshot = try await publisher.loadToday()
      let card = try #require(snapshot.suggestions.first)
      return try (ProposalRecord(card: card, created: created, expires: created.addingTimeInterval(600)), card)
    }

    private func shared() async throws -> (MemoryProposalZone, ProposalCommit, ProposalSnapshot) {
      let zone = MemoryProposalZone()
      let commit = ProposalCommit(zone: zone)
      let (record, _) = try await sample()
      return try await (zone, commit, commit.send(.publish(record)))
    }

    @Test func twoDevicesAgreeOnOneSeriesIncludingAllChildren() async throws {
      let (zone, commit, offer) = try await shared()
      let mac = try SwiftLorvexCoreService.inMemory()
      let phone = try SwiftLorvexCoreService.inMemory()
      let a = try ProposalChange.decide(.add(), reviewing: offer, in: mac)
      let b = try ProposalChange.decide(.add(), reviewing: offer, in: phone)
      #expect(a.record != b.record)
      for store in [mac, phone] {
        #expect(try await store.loadSearchIndexTasks().isEmpty)
        #expect(try store.pendingOutbound().isEmpty)
      }
      async let first = commit.send(a)
      async let second = commit.send(b)
      let (winner, other) = try await (first, second)
      #expect(winner.record == other.record)
      guard case .added(let id, _) = winner.record.state else {
        Issue.record("Expected one accepted series")
        return
      }
      #expect(await zone.count == 5)
      for store in [mac, phone] {
        try await commit.reconcile(offer.record.id, in: store)
        try await commit.reconcile(offer.record.id, in: store)
        #expect(try await store.loadSearchIndexTasks().count == 1)
        let task = try await store.loadTask(id: id)
        #expect(task.recurrence?.freq == .weekly && task.recurrence?.byDay == ["WE"])
        #expect(task.plannedTime == 480..<505 && task.estimatedMinutes == 25)
        #expect(task.dueDate == LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06"))
        #expect(task.checklistItems.map(\.text) == ["Check colors", "Call the studio"])
        #expect(task.reminders.count == 1)
        #expect(try store.pendingOutbound().isEmpty)
      }
    }

    @Test func dismissOrWithdrawBeatsStaleAddWithoutCreatingAnOrphan() async throws {
      for choice in [ProposalChange.Choice.dismiss, .withdraw] {
        let (zone, commit, offer) = try await shared()
        let phone = try SwiftLorvexCoreService.inMemory()
        let add = try ProposalChange.decide(.add(), reviewing: offer, in: phone)
        let result = try await commit.send(.decide(choice, reviewing: offer, in: phone))
        let stale = try await commit.send(add)
        #expect(result.record == stale.record)
        #expect(await zone.count == 1)
        try await commit.reconcile(offer.record.id, in: phone)
        #expect(try await phone.loadSearchIndexTasks().isEmpty)
        #expect(try phone.pendingOutbound().isEmpty)
      }
    }

    @Test func interruptedSaveNeverFallsBackToLocalAdd() async throws {
      let (zone, commit, offer) = try await shared()
      let phone = try SwiftLorvexCoreService.inMemory()
      let unrelated = try await phone.createTask(title: "Keep my pending change", notes: "")
      let outbox = try phone.pendingOutbound()
      let add = try ProposalChange.decide(.add(), reviewing: offer, in: phone)
      #expect(!add.entities.contains { $0.entityId == unrelated.id })
      #expect(try phone.pendingOutbound() == outbox)
      await zone.failNext(.beforeCommit)
      await #expect(throws: MemoryProposalZone.Fault.self) { try await commit.send(add) }
      #expect(await zone.count == 1)
      await zone.failNext(.lostReply)
      let saved = try await commit.send(add)
      #expect(saved.record == add.record)
      #expect(try await phone.loadSearchIndexTasks().count == 1)
      let restarted = try SwiftLorvexCoreService.inMemory()
      await zone.failNext(.missingChild)
      await #expect(throws: ProposalCommitError.incomplete) {
        try await commit.reconcile(offer.record.id, in: restarted)
      }
      #expect(try await restarted.loadSearchIndexTasks().isEmpty)
      try await commit.reconcile(offer.record.id, in: restarted)
      #expect(try await restarted.loadSearchIndexTasks().count == 1)
      #expect(await zone.count == 5)
    }

    @Test func revisedOfferInvalidatesAPreparedAddAndAnOldNotification() async throws {
      let publisher = try SwiftLorvexCoreService.inMemory()
      let phone = try SwiftLorvexCoreService.inMemory()
      let zone = MemoryProposalZone()
      let commit = ProposalCommit(zone: zone)
      let created = Date()
      let expires = created.addingTimeInterval(3600)
      let token = try await publisher.proposeTaskForMcp(
        draft: .init(title: "First proof"), reason: "Sample", reference: "proof")
      let original = try await publisher.loadToday()
      let card = try #require(original.suggestions.first)
      let old = try await commit.send(.publish(ProposalRecord(card: card, created: created, expires: expires)))
      let add = try ProposalChange.decide(.add(), reviewing: old, in: phone)
      let dismiss = try ProposalChange.decide(.dismiss, reviewing: old, in: phone)
      _ = try await publisher.proposeTaskForMcp(
        draft: .init(title: "Final proof"), reason: "Sample", reference: "proof", replacing: token)
      let latest = try await publisher.loadToday()
      let replacement = try #require(latest.suggestions.first)
      let next = try ProposalRecord(card: replacement, created: created, expires: expires)
      let updated = try await commit.send(.publish(next, replacing: old))
      #expect(updated.record.revision != old.record.revision)
      await #expect(throws: ProposalCommitError.changed) { try await commit.send(add) }
      await #expect(throws: ProposalCommitError.changed) { try await commit.send(dismiss) }
      #expect(try await zone.fetch(next.id)?.record == next)
      #expect(await zone.count == 1)
      #expect(try await phone.loadSearchIndexTasks().isEmpty)
      let accepted = try await commit.send(.decide(.add(), reviewing: updated, in: phone))
      guard case .added(let id, _) = accepted.record.state else {
        Issue.record("Revised offer should still be actionable")
        return
      }
      try await commit.reconcile(next.id, in: phone)
      #expect(try await phone.loadTask(id: id).title == "Final proof")
    }

    @Test func peerRechecksTheEditedTitleAndNeverSilentlyRedirectsAList() async throws {
      let publisher = try SwiftLorvexCoreService.inMemory()
      let peer = try SwiftLorvexCoreService.inMemory()
      _ = try await publisher.proposeTaskForMcp(
        draft: .init(title: "Prepare a poster"), reason: "Sample", reference: "poster")
      let today = try await publisher.loadToday()
      let card = try #require(today.suggestions.first)
      var proposal = try #require(card.proposal)
      let record = try ProposalRecord(card: card, created: Date(), expires: Date().addingTimeInterval(300))
      let view = ProposalSnapshot(record: record, tag: "v1", scope: "test")
      _ = try await peer.createTask(title: "Prepare a program", notes: "Keep my notes")
      proposal.draft.title = "Prepare a program"
      #expect(throws: TaskSuggestionMatch.self) {
        try ProposalChange.decide(.add(edited: proposal), reviewing: view, in: peer)
      }
      proposal.draft.listID = UUID().uuidString.lowercased()
      #expect(throws: (any Error).self) {
        try ProposalChange.decide(.add(edited: proposal), reviewing: view, in: peer)
      }
      #expect(try await peer.loadSearchIndexTasks().count == 1)
    }

    @Test func projectionAndTerminalStateKeepTheLedgerPrivate() async throws {
      let (record, card) = try await sample()
      let zone = CKRecordZone.ID(zoneName: "QA", ownerName: CKCurrentUserDefaultName)
      let batch = try CloudKitProposalZone.records(for: .publish(record), updating: nil, in: zone)
      let wire = try #require(batch.first)
      let field = CloudKitProposalZone.field
      #expect(wire.encryptedValues.allKeys() == [field])
      #expect(Set(wire.allKeys()).subtracting([field]).isEmpty)
      #expect(wire[field] == nil)
      let plain = CKRecord(recordType: wire.recordType, recordID: wire.recordID)
      plain[field] = try #require(wire.encryptedValues[field] as? String)
      #expect(throws: ProposalCommitError.invalidRecord) {
        try CloudKitProposalZone.decode(plain, in: zone)
      }
      #expect(wire.recordID.recordName.count == 64)
      if case .foreign = CloudSyncEnvelopeRecord.decode(wire) {} else { Issue.record("Old clients must skip offers") }
      let contents = try CloudKitProposalZone.decode(wire, in: zone)
      #expect(contents == record)
      var draft = try #require(card.proposal)
      draft.draft.rawInput = "secret capture"
      let data = try JSONEncoder().encode(SharedTaskDraft(draft))
      let encoded = String(decoding: data, as: UTF8.self)
      #expect(!encoded.contains("secret capture") && !encoded.contains("rawInput"))
      let phone = try SwiftLorvexCoreService.inMemory()
      let change = try ProposalChange.decide(
        .add(), reviewing: .init(record: record, tag: "1", scope: "test"), in: phone)
      let updated = try CloudKitProposalZone.records(for: change, updating: wire, in: zone)
      let terminal = try #require(updated.first)
      let saved = try CloudKitProposalZone.decode(terminal, in: zone)
      let bytes = try JSONEncoder().encode(saved)
      let text = String(decoding: bytes, as: UTF8.self)
      #expect(!text.contains(card.title) && !text.contains(card.reason) && !text.contains("Bring a pencil"))
      #expect(!change.entities.contains { $0.payload.contains(card.reason) })
      #expect(throws: ProposalCommitError.expired) {
        try change.check(current: change.expected, now: record.expires)
      }
    }
  }
#endif
