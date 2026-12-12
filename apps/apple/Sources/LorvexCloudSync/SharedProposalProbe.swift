#if DEBUG && os(macOS)
  @preconcurrency import CloudKit
  import Foundation
  import LorvexCore
  import Security

  /// Explicit developer smoke test in the signed Mac app only. No production
  /// environment, normal sync zone, App Group store or real user content.
  public enum SharedProposalProbe {
    @MainActor
    public static func runIfRequested() {
      guard CommandLine.arguments.contains("--probe-shared-proposals") else { return }
      guard let task = SecTaskCreateFromSelf(nil),
        SecTaskCopyValueForEntitlement(
          task, "com.apple.developer.icloud-container-environment" as CFString, nil) as? String == "Development"
      else {
        print("Proposal probe requires a Development CloudKit entitlement.")
        exit(2)
      }
      Task {
        do {
          try await run()
          print("Proposal probe passed. Temporary zone removed.")
          exit(0)
        } catch {
          // Never dump the CKError userInfo, account, records or local paths.
          let ns = error as NSError
          print("Proposal probe failed (\(ns.domain) \(ns.code)).")
          exit(1)
        }
      }
      RunLoop.main.run()
      exit(1)
    }

    private static func run() async throws {
      let identity = CloudKitUserRecordAccountIdentifier()
      guard let account = await identity.currentAccountIdentifier() else { throw ProposalCommitError.accountChanged }
      let database = CKContainer(identifier: LorvexProductMetadata.cloudKitContainerIdentifier).privateCloudDatabase
      let zone = CKRecordZone(zoneName: "LorvexProposalQA-" + UUID().uuidString)
      print("Testing in disposable zone \(zone.zoneID.zoneName)")
      do {
        let saved = try await database.save(zone)
        let transport = try CloudKitProposalZone(database: database, zone: saved, account: identity, accountID: account)
        try await exercise(transport)
      } catch {
        try await remove(zone.zoneID, from: database, identity: identity, account: account)
        throw error
      }
      try await remove(zone.zoneID, from: database, identity: identity, account: account)
    }

    private static func remove(
      _ id: CKRecordZone.ID, from database: CKDatabase,
      identity: CloudKitUserRecordAccountIdentifier, account: String
    ) async throws {
      guard await identity.currentAccountIdentifier() == account else { throw ProposalCommitError.accountChanged }
      do {
        _ = try await database.deleteRecordZone(withID: id)
      } catch let failure as CKError where failure.code == .zoneNotFound || failure.code == .unknownItem {
        return
      }
      print("Removed temporary zone.")
    }

    private static func exercise(_ zone: CloudKitProposalZone) async throws {
      let coordinator = ProposalCommit(zone: zone)
      let source = try SwiftLorvexCoreService.inMemory()
      let now = Date()
      let first = LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06")
      _ = try await source.proposeTaskForMcp(
        draft: .init(title: "Prepare the studio brief", dueDate: first, recurrence: .init(freq: .weekly, byDay: ["WE"])),
        checklist: ["Pick photographs", "Check dates"], reminders: ["2038-01-06T15:50:00Z"],
        reason: "Synthetic review", reference: "probe")
      guard let card = try await source.loadToday().suggestions.first else { throw ProposalCommitError.invalidRecord }
      let offer = try ProposalRecord(card: card, created: now, expires: now.addingTimeInterval(600))
      let phone = try SwiftLorvexCoreService.inMemory()
      let tablet = try SwiftLorvexCoreService.inMemory()
      let one = try await coordinator.send(.publish(offer))
      guard let two = try await zone.fetch(offer.id) else { throw ProposalCommitError.incomplete }
      let a = try ProposalChange.decide(.add(), reviewing: one, in: phone)
      let b = try ProposalChange.decide(.add(), reviewing: two, in: tablet)
      guard a.record != b.record else { throw ProposalCommitError.invalidRecord }
      print("Published one offer and prepared two independent candidates.")
      async let left = coordinator.send(a)
      async let right = coordinator.send(b)
      let (result, peer) = try await (left, right)
      guard result.record == peer.record, case .added(let id, _) = result.record.state else {
        throw ProposalCommitError.changed
      }
      let loser = result.record == a.record ? b : a
      try await verifyAbsent(loser, in: zone)
      print("Both decisions agree. All losing records are absent.")
      for store in [phone, tablet, try SwiftLorvexCoreService.inMemory()] {
        try await coordinator.reconcile(offer.id, in: store)
        try await coordinator.reconcile(offer.id, in: store)
        let task = try await store.loadTask(id: id)
        guard try await store.loadSearchIndexTasks().count == 1, task.recurrence?.freq == .weekly,
          task.dueDate == first, task.checklistItems.count == 2, task.reminders.count == 1,
          try store.pendingOutbound().isEmpty else { throw ProposalCommitError.incomplete }
      }
      print("Three stores replayed twice with one series, two steps and one reminder each.")
      try await checkDelayedAdd(in: zone)
    }

    private static func verifyAbsent(_ change: ProposalChange, in zone: CloudKitProposalZone) async throws {
      guard case .added(_, let losingKeys) = change.record.state else { throw ProposalCommitError.incomplete }
      let ids = losingKeys.map { CKRecord.ID(recordName: $0, zoneID: zone.zoneID) }
      let absent = try await zone.database.records(for: ids)
      for key in ids {
        guard case .failure(let error) = absent[key], (error as? CKError)?.code == .unknownItem
        else { throw ProposalCommitError.incomplete }
      }
    }

    private static func checkDelayedAdd(in zone: CloudKitProposalZone) async throws {
      let coordinator = ProposalCommit(zone: zone)
      let publisher = try SwiftLorvexCoreService.inMemory()
      let reader = try SwiftLorvexCoreService.inMemory()
      let now = Date()
      _ = try await publisher.proposeTaskForMcp(draft: .init(title: "Print samples"),
        checklist: ["Check dimensions"], reason: "Sample project", reference: "print")
      guard let card = try await publisher.loadToday().suggestions.first else { throw ProposalCommitError.incomplete }
      let offer = try ProposalRecord(card: card, created: now, expires: now.addingTimeInterval(600))
      let snapshot = try await coordinator.send(.publish(offer))
      let add = try ProposalChange.decide(.add(), reviewing: snapshot, in: reader)
      let dismiss = try ProposalChange.decide(.dismiss, reviewing: snapshot, in: publisher)
      do {
        try await zone.saveAtomically(add) {
          _ = try await coordinator.send(dismiss)
        }
        throw ProposalCommitError.incomplete
      } catch let error as CKError {
        let key = CKRecord.ID(recordName: offer.key, zoneID: zone.zoneID)
        let conflict = (error.partialErrorsByItemID?[key] as? CKError)?.code
        guard error.code == .serverRecordChanged || conflict == .serverRecordChanged else { throw error }
      }
      try await verifyAbsent(add, in: zone)
      guard try await coordinator.reconcile(offer.id, in: reader) == .dismissed,
        try await reader.loadSearchIndexTasks().isEmpty else { throw ProposalCommitError.incomplete }
      print("Server rejected a stale change tag after Dismiss. No task or checklist item survived.")
    }
  }
#endif
