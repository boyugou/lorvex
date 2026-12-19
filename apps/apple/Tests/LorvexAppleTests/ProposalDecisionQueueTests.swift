#if DEBUG
  import Foundation
  import LorvexCore
  import Testing
  @testable import LorvexCloudSync

  struct ProposalDecisionQueueTests {
    private func offer(_ zone: MemoryProposalZone) async throws -> ProposalSnapshot {
      let source = try SwiftLorvexCoreService.inMemory()
      let first = LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06")
      _ = try await source.proposeTaskForMcp(
        draft: .init(title: "Edit the gallery guide", dueDate: first, recurrence: .init(freq: .weekly, byDay: ["WE"])),
        checklist: ["Crop photo", "Check dimensions"], reminders: ["2038-01-06T13:50:00Z"],
        reason: "Proofs are due on Thursday", reference: "gallery")
      let snapshot = try await source.loadToday()
      let card = try #require(snapshot.suggestions.first)
      let record = try ProposalRecord(card: card, created: Date(), expires: Date().addingTimeInterval(600))
      return try await ProposalCommit(zone: zone).send(.publish(record))
    }

    @Test(arguments: [MemoryProposalZone.Fault.beforeCommit, .disconnectAfterSave, .missingChild, .invalidChild])
    func reopenDiskStoreAcrossInterruptedDecision(_ fault: MemoryProposalZone.Fault) async throws {
      let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: root) }
      let path = root.appendingPathComponent("peer.sqlite").path
      let zone = MemoryProposalZone()
      let view = try await offer(zone)
      let id = view.record.id
      let sharing = UUID()
      func open() -> ProposalDecisionQueue {
        let db = SwiftLorvexCoreService(
          databasePath: path, writeInitiatorDefault: SwiftLorvexCoreService.ChangelogInitiator.user)
        return .init(commit: .init(zone: zone), store: db, sharingID: sharing)
      }
      do {
        let first = open()
        try first.enqueue(.add(), reviewing: view)
        #expect(try first.status(id) == .queued)
        #expect(try first.store.pendingOutbound().isEmpty)
        #expect(try await first.store.loadSearchIndexTasks().isEmpty)
        first.store.closeStoreForCutover()
      }
      do {
        let interrupted = open()
        #expect(try interrupted.ids() == [id])
        await zone.failNext(fault)
        await #expect(throws: (any Error).self) { try await interrupted.resume(id) }
        #expect(try interrupted.status(id) == .sending)
        // A malformed last child must roll back even the already-applied parent.
        #expect(try await interrupted.store.loadSearchIndexTasks().isEmpty)
        #expect(throws: ProposalCheckpointError.changed) { try interrupted.cancel(id) }
        interrupted.store.closeStoreForCutover()
      }
      await zone.reconnect()
      let fresh = open()
      let result = try await fresh.resume(id)
      guard case .resolved(.added(let task, _)) = result else {
        Issue.record("Missing outcome after re-opening the database")
        return
      }
      let writes = await zone.attempts.filter { !$0.isEmpty }
      #expect(writes.count == (fault == .beforeCommit ? 2 : 1))
      #expect(writes.first == writes.last)
      #expect(try fresh.ids().isEmpty)
      #expect(try fresh.store.pendingOutbound().isEmpty)
      let saved = try await fresh.store.loadTask(id: task)
      #expect(saved.checklistItems.count == 2 && saved.reminders.count == 1 && saved.recurrence?.freq == .weekly)
      fresh.store.closeStoreForCutover()
      let final = open()
      #expect(try final.ids().isEmpty)
      #expect(try await final.store.loadSearchIndexTasks().count == 1)
      await #expect(throws: ProposalCheckpointError.changed) { try await final.resume(id) }
    }

    @Test func cancelDuplicateAndAccountSwitchDoNotSend() async throws {
      let zone = MemoryProposalZone()
      let view = try await offer(zone)
      let id = view.record.id
      let phone = try SwiftLorvexCoreService.inMemory()
      let queue = ProposalDecisionQueue(commit: .init(zone: zone), store: phone, sharingID: UUID())
      try queue.enqueue(.add(), reviewing: view)
      #expect(throws: ProposalCheckpointError.changed) { try queue.enqueue(.dismiss, reviewing: view) }
      let switched = ProposalDecisionQueue(
        commit: .init(zone: MemoryProposalZone(scope: "account-b")),
        store: phone, sharingID: queue.sharingID)
      #expect(try switched.ids().isEmpty)
      #expect(throws: ProposalCommitError.accountChanged) { try switched.enqueue(.dismiss, reviewing: view) }
      let renewed = ProposalDecisionQueue(commit: queue.commit, store: phone, sharingID: UUID())
      #expect(try renewed.ids().isEmpty)
      try renewed.revoke()
      #expect(try queue.ids() == [id])
      try queue.cancel(id)
      await #expect(throws: ProposalCheckpointError.changed) { try await queue.resume(id) }
      #expect(await zone.attempts.count == 1)
      #expect(try phone.pendingOutbound().isEmpty)
    }

    @Test func remoteDismissPreservesPersonalEditsWithoutCreatingATask() async throws {
      let zone = MemoryProposalZone()
      let view = try await offer(zone)
      let id = view.record.id
      let queue = ProposalDecisionQueue(commit: .init(zone: zone), store: try .inMemory(), sharingID: UUID())
      guard case .pending(_, let draft) = view.record.state else { Issue.record("Missing offer"); return }
      var personal = try draft.proposal()
      personal.draft.title = "Edit my own copy"
      try queue.enqueue(.add(edited: personal), reviewing: view)
      _ = try await queue.commit.send(.decide(.dismiss, reviewing: view, in: .inMemory()))
      #expect(try await queue.resume(id) == .resolved(.dismissed))
      #expect(try queue.status(id) == .comparison(SharedTaskDraft(personal)))
      await #expect(throws: ProposalCheckpointError.changed) { try await queue.resume(id) }
      try queue.discardComparison(id)
      #expect(try queue.ids().isEmpty)
      #expect(try await queue.store.loadSearchIndexTasks().isEmpty)
      #expect(await zone.count == 1)
    }

    @Test func revokingDuringDownloadRollsBackTheEntireLocalResult() async throws {
      let zone = MemoryProposalZone()
      let view = try await offer(zone)
      let queue = ProposalDecisionQueue(commit: .init(zone: zone), store: try .inMemory(), sharingID: UUID())
      try queue.enqueue(.add(), reviewing: view)
      await zone.interceptDelivery { try queue.revoke() }
      await #expect(throws: ProposalCheckpointError.changed) { try await queue.resume(view.record.id) }
      #expect(try queue.ids().isEmpty)
      #expect(try await queue.store.loadSearchIndexTasks().isEmpty)
      #expect(try queue.store.pendingOutbound().isEmpty)
      #expect(await zone.count == 5)
    }

    @Test func newMatchWhileOfflineStopsSubmission() async throws {
      let zone = MemoryProposalZone()
      let view = try await offer(zone)
      let queue = ProposalDecisionQueue(commit: .init(zone: zone), store: try .inMemory(), sharingID: UUID())
      try queue.enqueue(.add(), reviewing: view)
      _ = try await queue.store.createTask(title: "Edit the gallery guide", notes: "Local work")
      await #expect(throws: TaskSuggestionMatch.self) { try await queue.resume(view.record.id) }
      #expect(await zone.attempts.count == 1)
      try queue.cancel(view.record.id)
    }
  }
#endif
