#if DEBUG && os(macOS)
  @preconcurrency import CloudKit
  import Foundation
  import LorvexCore
  import LorvexSync
  import Security

  /// Explicit developer smoke test in the signed Mac app only. No production
  /// environment, normal sync zone, App Group store or real user content.
  public enum SharedProposalProbe {
    @MainActor
    public static func runIfRequested() {
      let paired = CommandLine.arguments.contains("--pair-shared-proposals")
      guard paired || CommandLine.arguments.contains("--probe-shared-proposals") else { return }
      guard let task = SecTaskCreateFromSelf(nil),
        SecTaskCopyValueForEntitlement(
          task, "com.apple.developer.icloud-container-environment" as CFString, nil) as? String == "Development"
      else {
        print("Proposal probe requires a Development CloudKit entitlement.")
        exit(2)
      }
      Task {
        do {
          try await run(paired: paired)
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

    private static func run(paired: Bool) async throws {
      let identity = CloudKitUserRecordAccountIdentifier()
      guard let account = await identity.currentAccountIdentifier() else { throw ProposalCommitError.accountChanged }
      let database = CKContainer(identifier: LorvexProductMetadata.cloudKitContainerIdentifier).privateCloudDatabase
      let run = UUID()
      let zone = CKRecordZone(zoneName: "LorvexProposalQA-" + run.uuidString)
      print("Testing in disposable zone \(zone.zoneID.zoneName)")
      do {
        let saved = try await database.save(zone)
        let transport = try CloudKitProposalZone(database: database, zone: saved, account: identity, accountID: account)
        do {
          try await transport.ensureWakeSubscription()
          try await transport.ensureWakeSubscription()
          print("Verified silent private-zone subscription and reuse.")
          if paired {
            try await exercisePeer(run, in: transport)
          } else {
            try await exercise(transport)
          }
        } catch {
          try await transport.removeWakeSubscription()
          throw error
        }
        try await transport.removeWakeSubscription()
        print("Verified subscription removal.")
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
        draft: .init(
          title: "Prepare the studio brief", dueDate: first, recurrence: .init(freq: .weekly, byDay: ["WE"])),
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
          try store.pendingOutbound().isEmpty
        else { throw ProposalCommitError.incomplete }
      }
      print("Three stores replayed twice with one series, two steps and one reminder each.")
      try await checkDelayedAdd(in: zone)
      try await checkRestart(in: zone, card: card)
      try await checkSource(in: zone)
      try await checkExpiredOffer(in: zone)
    }

    private static func checkExpiredOffer(in zone: CloudKitProposalZone) async throws {
      let source = try SwiftLorvexCoreService.inMemory()
      _ = try await source.proposeTaskForMcp(
        draft: .init(title: "Return the samples"),
        reason: "Synthetic expiry check", reference: "expiry-proof")
      guard let card = try await source.loadToday().suggestions.first else { throw ProposalCommitError.invalidRecord }
      let created = Date()
      let offer = try ProposalRecord(card: card, created: created, expires: created.addingTimeInterval(12))
      let commit = ProposalCommit(zone: zone)
      let view = try await commit.send(.publish(offer))
      let delayed = try ProposalChange.decide(.add(), reviewing: view, in: source)
      try await Task.sleep(for: .seconds(max(0, offer.expires.timeIntervalSinceNow) + 0.1))
      do {
        try await zone.saveAtomically(delayed)
        throw ProposalCommitError.invalidRecord
      } catch ProposalCommitError.expired {}
      let result = try await commit.send(.decide(.withdraw, reviewing: view, in: source))
      guard result.record.state == .withdrawn, result.record.revision == offer.revision,
        try await zone.inbox().pending.isEmpty
      else { throw ProposalCommitError.incomplete }
      try await verifyAbsent(delayed, in: zone)
      print("Expired offer reduced to a withdrawal marker. No delayed task was created.")
    }

    /// Exercise the real helper transaction and local source handoff.
    /// The receiving service has no reference to the publisher's ledger.
    private static func checkSource(in zone: CloudKitProposalZone) async throws {
      let source = try SwiftLorvexCoreService.inMemory()
      let mac = ProposalPublisher(commit: .init(zone: zone), store: source)
      let grant = try source.enableProposalSource(scope: zone.scope)
      let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: folder) }
      func newReceiver() -> SwiftLorvexCoreService {
        SwiftLorvexCoreService(
          databasePath: folder.appendingPathComponent("receiver.sqlite").path,
          writeInitiatorDefault: SwiftLorvexCoreService.ChangelogInitiator.user)
      }
      guard
        let token = try await source.proposeTaskForMcp(
          draft: .init(title: "Prepare a print"),
          reason: "Synthetic entry", reference: "source-proof"),
        let first = try mac.publications().first, try await source.loadToday().suggestions.isEmpty
      else {
        throw ProposalCommitError.incomplete
      }
      let original = try await mac.refresh(first)
      let initialInbox = try await zone.inbox()
      guard initialInbox.pending.map(\.record) == [original.record] else { throw ProposalCommitError.incomplete }
      guard
        let revised = try await source.proposeTaskForMcp(
          draft: .init(title: "Prepare a framed print"),
          checklist: ["Measure the frame"], reason: "Synthetic revision", reference: "source-proof", replacing: token),
        let latest = try mac.publications().first
      else { throw ProposalCommitError.incomplete }
      let sent = try await mac.refresh(latest)
      let revisedInbox = try await zone.inbox(after: initialInbox)
      guard original.record.id == sent.record.id, original.record.revision != sent.record.revision,
        revisedInbox.pending.count == 1, let incoming = revisedInbox.pending.first,
        incoming.record == sent.record
      else { throw ProposalCommitError.incomplete }
      let alertScope: String
      do {
        let receiver = newReceiver()
        defer { receiver.closeStoreForCutover() }
        let binding = try receiver.enableProposalReceiver(scope: zone.scope, alerts: .discreet)
        guard let phone = try SharedSuggestionReview.reopen(zone: zone, store: receiver),
          phone.alertScope == binding.decisionScope,
          let card = try await phone.refresh().items.first?.card, card.title == "Prepare a framed print",
          card.id == sent.record.revision.uuidString.lowercased()
        else { throw ProposalCommitError.incomplete }
        alertScope = phone.alertScope
      }
      let reopened = newReceiver()
      defer { reopened.closeStoreForCutover() }
      guard let phone = try SharedSuggestionReview.reopen(zone: zone, store: reopened),
        phone.alertScope == alertScope, phone.receiver?.alerts == .discreet,
        let card = try await phone.refresh().items.first?.card, card.id == sent.record.revision.uuidString.lowercased()
      else { throw ProposalCommitError.incomplete }
      let decision = try await phone.perform(.decide(.accept), on: card)
      try phone.revokeReceiver()
      guard try SharedSuggestionReview.reopen(zone: zone, store: reopened) == nil,
        try await reopened.loadSearchIndexTasks().count == 1
      else { throw ProposalCommitError.incomplete }
      print("Reopened a disk receiver with the same grant. Accepted once. Revocation prevented reconnect.")
      guard decision.result == .resolved, decision.items.isEmpty, decision.addedTask,
        let waiting = try mac.publications().first,
        case .added(let id, _) = try await mac.refresh(waiting).record.state
      else { throw ProposalCommitError.incomplete }
      let task = try await source.loadTask(id: id)
      guard task.title == "Prepare a framed print", task.checklistItems.count == 1,
        try mac.publications().isEmpty, try source.pendingOutbound().isEmpty,
        try await source.resolveTaskSuggestion(id: latest.revision, decision: .accept) == nil,
        try await source.withdrawTaskProposalForMcp(reference: "source-proof", token: revised) == false,
        try await source.loadSearchIndexTasks().count == 1
      else { throw ProposalCommitError.incomplete }
      guard try await zone.inbox(after: revisedInbox).pending.isEmpty,
        try await zone.inbox().pending.isEmpty
      else { throw ProposalCommitError.incomplete }
      print("Fresh inbox discovered the offer without its ID. Updated, incremental and cold inboxes agree.")
      try source.disableProposalSource(grant)
      print("Published and revised a helper offer. Peer accepted. Source retired the receipt with exactly one task.")
    }

    /// Perform the real conditional write but deny the caller its reply and
    /// subsequent readback, like losing connectivity right after upload.
    private actor DropReply: ProposalZone {
      let zone: CloudKitProposalZone
      nonisolated let scope: String
      private var saved = false
      enum Offline: Error { case disconnected }

      init(_ zone: CloudKitProposalZone) {
        self.zone = zone
        scope = zone.scope
      }

      func saveAtomically(_ change: ProposalChange) async throws {
        try await zone.saveAtomically(change)
        saved = true
        throw Offline.disconnected
      }

      func fetch(_ id: UUID) async throws -> ProposalSnapshot? {
        guard !saved else { throw Offline.disconnected }
        return try await zone.fetch(id)
      }

      func fetchEntities(_ keys: [String]) async throws -> [SyncEnvelope] { throw Offline.disconnected }
    }

    private static func checkRestart(in zone: CloudKitProposalZone, card: TaskSuggestion) async throws {
      let source = try SwiftLorvexCoreService.inMemory()
      guard let draft = card.proposal else { throw ProposalCommitError.incomplete }
      _ = try await source.proposeTaskForMcp(
        draft: draft.draft, checklist: draft.checklist,
        reminders: ["2038-01-06T15:50:00Z"], reason: "Synthetic restart", reference: "restart")
      guard let fresh = try await source.loadToday().suggestions.first else { throw ProposalCommitError.incomplete }
      let offer = try ProposalRecord(card: fresh, created: Date(), expires: Date().addingTimeInterval(600))
      let view = try await ProposalCommit(zone: zone).send(.publish(offer))
      let fm = FileManager.default
      let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try fm.createDirectory(at: directory, withIntermediateDirectories: false)
      defer { try? fm.removeItem(at: directory) }
      let path = directory.appendingPathComponent("receiver.sqlite").path
      let sharing = UUID()
      do {
        let store = SwiftLorvexCoreService(
          databasePath: path, writeInitiatorDefault: SwiftLorvexCoreService.ChangelogInitiator.user)
        defer { store.closeStoreForCutover() }
        let queue = ProposalDecisionQueue(commit: .init(zone: DropReply(zone)), store: store, sharingID: sharing)
        try queue.enqueue(.add(), reviewing: view)
        do {
          _ = try await queue.resume(offer.id)
          throw ProposalCommitError.incomplete
        } catch DropReply.Offline.disconnected {}
        guard try queue.status(offer.id) == .sending, try await store.loadSearchIndexTasks().isEmpty
        else { throw ProposalCommitError.incomplete }
      }
      let store = SwiftLorvexCoreService(
        databasePath: path, writeInitiatorDefault: SwiftLorvexCoreService.ChangelogInitiator.user)
      defer { store.closeStoreForCutover() }
      let queue = ProposalDecisionQueue(commit: .init(zone: zone), store: store, sharingID: sharing)
      guard try queue.ids() == [offer.id],
        case .resolved(.added(let taskID, _)) = try await queue.resume(offer.id),
        try queue.ids().isEmpty, try store.pendingOutbound().isEmpty,
        try await store.loadSearchIndexTasks().count == 1
      else { throw ProposalCommitError.incomplete }
      let task = try await store.loadTask(id: taskID)
      guard task.recurrence?.freq == .weekly, task.checklistItems.count == 2, task.reminders.count == 1
      else { throw ProposalCommitError.incomplete }
      print("Dropped reply after real save. Reopened disk store and recovered one complete series.")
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
      _ = try await publisher.proposeTaskForMcp(
        draft: .init(title: "Print samples"),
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
        try await reader.loadSearchIndexTasks().isEmpty
      else { throw ProposalCommitError.incomplete }
      print("Server rejected a stale change tag after Dismiss. No task or checklist item survived.")
    }
  }
#endif
