#if DEBUG
  import Foundation
  import LorvexCore
  import Testing
  import UserNotifications
  @testable import LorvexCloudSync
  @testable import LorvexMobile

  @MainActor
  struct MobileSuggestionAlertTests {
    private typealias Alert = MobileSuggestionNotification
    private final class Recorder: SuggestionNotificationCenter {
      var sent: [UNNotificationRequest] = []
      var withdrawn: [String] = []
      var showTitles = true
      func allowsTitles() async -> Bool { showTitles }
      func send(_ request: UNNotificationRequest) async throws { sent.append(request) }
      func withdraw(_ id: String) { withdrawn.append(id) }
    }

    private actor Remote {
      var views: [ProposalSnapshot] = []
      func replace(_ items: [ProposalSnapshot]) { views = items }
      private var shouldWait = false
      private var resume: CheckedContinuation<Void, Never>?
      private var arrived: CheckedContinuation<Void, Never>?
      func hold() { shouldWait = true }
      func waitForRead() async {
        if resume == nil { await withCheckedContinuation { arrived = $0 } }
      }
      func release() {
        shouldWait = false
        resume?.resume()
        resume = nil
      }
      func read() async -> [ProposalSnapshot] {
        if shouldWait {
          await withCheckedContinuation {
            resume = $0
            arrived?.resume()
            arrived = nil
          }
        }
        return views
      }
    }

    private struct Fixture {
      let mobile: MobileStore
      let recorder: Recorder
      let remote: Remote
      let zone: MemoryProposalZone
      let session: SharedSuggestionReview
      let receiver: SwiftLorvexCoreService
      let publisher: ProposalPublisher
      let snapshot: ProposalSnapshot
      let token: String
      let defaults: UserDefaults
    }

    private func fixture(complex: Bool = false, mode: MobileSuggestionAlerts.Mode = .titles) async throws -> Fixture {
      let zone = MemoryProposalZone(scope: String(repeating: "a", count: 64))
      let remote = Remote()
      let source = try SwiftLorvexCoreService.inMemory()
      _ = try source.enableProposalSource(scope: zone.scope)
      let token = try await source.proposeTaskForMcp(draft: .init(title: "Pick up prints"),
        checklist: complex ? ["Inspect colors"] : [], reason: "Sensitive reason", reference: "private-ref")
      let publisher = ProposalPublisher(commit: .init(zone: zone), store: source)
      let snapshot = try await publisher.refresh(#require(try publisher.publications().first))
      let receiver = try SwiftLorvexCoreService.inMemory()
      _ = try receiver.enableProposalReceiver(scope: zone.scope, alerts: mode)
      let candidate = try SharedSuggestionReview.reopen(zone: zone, store: receiver, read: { await remote.read() })
      let session = try #require(candidate)
      let defaults = try #require(UserDefaults(suiteName: "alert-test-" + UUID().uuidString))
      let mobile = MobileStore(core: receiver, defaults: defaults)
      let recorder = Recorder()
      mobile.suggestionAlerts = MobileSuggestionAlerts(defaults: defaults, center: recorder)
      mobile.sharedReview = session
      mobile.suggestionAlertMode = mode
      await mobile.refreshSharedSuggestions(background: true)
      await remote.replace([snapshot])
      return Fixture(mobile: mobile, recorder: recorder, remote: remote, zone: zone, session: session, receiver: receiver,
        publisher: publisher, snapshot: snapshot, token: try #require(token), defaults: defaults)
    }

    @Test(arguments: [true, false])
    func actionDuringActivationWaitsAndRechecksTheSession(revoking: Bool) async throws {
      let f = try await fixture()
      defer { f.mobile.disconnectSharedReview() }
      await f.mobile.refreshSharedSuggestions(background: true)
      let notification = try #require(f.recorder.sent.first)
      await f.remote.hold()
      let refresh = Task { await f.mobile.refreshSharedSuggestions() }
      await f.remote.waitForRead()
      let tap = Task {
        await f.mobile.handleSuggestionNotification(id: notification.identifier, category: Alert.quick, action: Alert.add)
      }
      for _ in 0..<1000 where f.mobile.reviewWaiters.isEmpty { await Task.yield() }
      #expect(f.mobile.reviewWaiters.count == 1)
      if revoking { f.mobile.disconnectSharedReview() }
      await f.remote.release()
      await refresh.value
      let applied = await tap.value
      #expect(applied == !revoking)
      #expect(f.mobile.reviewWaiters.isEmpty)
      #expect(try await f.receiver.loadSearchIndexTasks().count == (revoking ? 0 : 1))
    }

    @Test func accountRecheckHidesTheCardWithoutDeletingAnInterruptedDecision() async throws {
      let f = try await fixture()
      await f.mobile.refreshSharedSuggestions(background: true)
      let binding = try #require(f.session.receiver)
      let queue = ProposalDecisionQueue(commit: .init(zone: f.zone), store: f.receiver,
        sharingID: binding.generation, receiver: binding)
      try queue.enqueue(.add(), reviewing: f.snapshot)
      await f.mobile.handleCloudKitAccountChange()
      #expect(f.mobile.sharedReview == nil)
      #expect(f.mobile.reviewCards.isEmpty)
      #expect(f.recorder.withdrawn.count == 1)
      #expect(try f.receiver.proposalReceiver() == binding)
      #expect(try queue.ids() == [f.snapshot.record.id])
      let active = try SharedSuggestionReview.reopen(zone: f.zone, store: f.receiver,
        read: { [remote = f.remote] in await remote.read() })
      let sameAccount = try #require(active)
      let recovered = try await sameAccount.refresh()
      #expect(recovered.addedTask && recovered.items.isEmpty)
      #expect(try queue.ids().isEmpty)
      #expect(try await f.receiver.loadSearchIndexTasks().count == 1)
      try sameAccount.revokeReceiver()
    }

    @Test func receiverCannotRebindOldChoicesAfterRevokeOrAccountChange() async throws {
      let f = try await fixture()
      let previous = try #require(f.session.receiver)
      #expect(try f.receiver.enableProposalReceiver(scope: f.zone.scope, alerts: .titles) == previous)
      let other = MemoryProposalZone(scope: String(repeating: "b", count: 64))
      #expect(throws: ProposalCommitError.accountChanged) {
        _ = try SharedSuggestionReview.reopen(zone: other, store: f.receiver, read: { [] })
      }
      await f.mobile.refreshSharedSuggestions(background: true)
      let request = try #require(f.recorder.sent.first)
      let card = try #require(f.mobile.reviewCards.first)
      let queue = ProposalDecisionQueue(commit: .init(zone: f.zone), store: f.receiver,
        sharingID: previous.generation, receiver: previous)
      try queue.enqueue(.dismiss, reviewing: f.snapshot)
      #expect(try queue.ids().count == 1)
      f.mobile.disconnectSharedReview()
      #expect(try queue.ids().isEmpty)
      #expect(try SharedSuggestionReview.reopen(zone: f.zone, store: f.receiver, read: { [] }) == nil)
      let next = try f.receiver.enableProposalReceiver(scope: f.zone.scope, alerts: .titles)
      #expect(next.generation != previous.generation)
      #expect(throws: ProposalCheckpointError.changed) { try queue.enqueue(.dismiss, reviewing: f.snapshot) }
      #expect(throws: ProposalCheckpointError.changed) { try f.receiver.disableProposalReceiver(previous) }
      await #expect(throws: ProposalCommitError.accountChanged) {
        try await f.session.perform(.quickAdd, on: card)
      }
      #expect(try f.receiver.proposalReceiver() == next)
      f.mobile.sharedReview = try SharedSuggestionReview.reopen(zone: f.zone, store: f.receiver, read: { [snapshot = f.snapshot] in [snapshot] })
      f.mobile.suggestionAlertMode = .titles
      #expect(!(await f.mobile.handleSuggestionNotification(id: request.identifier,
        category: Alert.quick, action: Alert.add)))
      #expect(try await f.receiver.loadSearchIndexTasks().isEmpty)
      f.mobile.disconnectSharedReview()
    }

    @Test func categoryActionsRequireUnlockAndNeverReplaceReminders() throws {
      let set = lorvexNotificationCategories().union(Alert.categories)
      #expect(set.contains { $0.identifier == LorvexNotificationCategory.taskReminder })
      let quick = try #require(set.first { $0.identifier == Alert.quick })
      #expect(quick.actions.map(\.identifier) == [Alert.add, Alert.decline])
      #expect(!quick.options.contains(.customDismissAction))
      #expect(quick.actions.allSatisfy { $0.options.contains(.authenticationRequired) })
      let review = try #require(set.first { $0.identifier == Alert.review })
      #expect(review.actions.map(\.identifier) == [Alert.open])
      #expect(review.actions.first?.options.contains(.foreground) == true)
    }

    @Test func simpleInboxApprovalSurvivesReopeningAndCannotBeReplayed() async throws {
      let f = try await fixture()
      defer { f.mobile.disconnectSharedReview() }
      await f.mobile.refreshSharedSuggestions(background: true)
      await f.mobile.refreshSharedSuggestions(background: true)
      #expect(f.recorder.sent.count == 1)
      let request = try #require(f.recorder.sent.first)
      #expect(request.content.categoryIdentifier == Alert.quick)
      #expect(request.content.body == "Pick up prints" && request.content.userInfo.isEmpty)
      #expect(!request.identifier.contains(f.snapshot.record.id.uuidString))
      let reopened = MobileStore(core: f.receiver, defaults: f.defaults)
      reopened.suggestionAlertMode = .titles
      reopened.suggestionAlerts = MobileSuggestionAlerts(defaults: f.defaults, center: f.recorder)
      reopened.sharedReview = try SharedSuggestionReview.reopen(zone: f.zone, store: f.receiver,
        read: { [remote = f.remote] in await remote.read() })
      #expect(reopened.sharedReview !== f.session)
      #expect(reopened.sharedReview?.alertScope == f.session.alertScope)
      #expect(await reopened.handleSuggestionNotification(id: request.identifier, category: Alert.quick, action: Alert.add))
      #expect(!(await reopened.handleSuggestionNotification(id: request.identifier, category: Alert.quick, action: Alert.add)))
      #expect(try await f.receiver.loadSearchIndexTasks().count == 1)
      let publication = try #require(f.publisher.publications().first)
      guard case .added(let id, _) = try await f.publisher.refresh(publication).record.state else {
        Issue.record("Expected a committed approval")
        return
      }
      let task = try await f.receiver.loadTask(id: id)
      #expect(task.listID == "inbox" && task.dueDate == nil && task.plannedDate == nil)
    }

    @Test func onlyAnExplicitDeclineRetiresTheCard() async throws {
      let f = try await fixture()
      defer { f.mobile.disconnectSharedReview() }
      await f.mobile.refreshSharedSuggestions(background: true)
      let id = try #require(f.recorder.sent.first?.identifier)
      #expect(!(await f.mobile.handleSuggestionNotification(id: id, category: Alert.quick,
        action: UNNotificationDismissActionIdentifier)))
      #expect(f.mobile.reviewCards.count == 1)
      #expect(await f.mobile.handleSuggestionNotification(id: id, category: Alert.quick, action: Alert.decline))
      #expect(f.mobile.reviewCards.isEmpty)
      #expect(try await f.receiver.loadSearchIndexTasks().isEmpty)
      #expect(try await f.publisher.refresh(#require(f.publisher.publications().first)).record.state == .dismissed)
    }

    @Test func discreetOrComplexAlertsCanOnlyOpenReview() async throws {
      for complex in [true, false] {
        let f = try await fixture(complex: complex, mode: complex ? .titles : .discreet)
        defer { f.mobile.disconnectSharedReview() }
        await f.mobile.refreshSharedSuggestions(background: true)
        let request = try #require(f.recorder.sent.first)
        #expect(request.content.categoryIdentifier == Alert.review)
        if !complex { #expect(request.content.body == MobileSuggestionCopy.openSuggestions) }
        #expect(request.content.userInfo.isEmpty)
        #expect(!(await f.mobile.handleSuggestionNotification(id: request.identifier, category: Alert.review, action: Alert.add)))
        #expect(await f.mobile.handleSuggestionNotification(id: request.identifier, category: Alert.review, action: Alert.open))
        #expect(f.mobile.selectedTab == .tasks)
        #expect(f.mobile.notificationReviewID == f.mobile.reviewCards.first?.reviewID)
        #expect(try await f.receiver.loadSearchIndexTasks().isEmpty)
      }
    }

    @Test func hiddenSystemPreviewsPreventBlindApprovalEvenAfterDelivery() async throws {
      for initiallyVisible in [false, true] {
        let f = try await fixture()
        defer { f.mobile.disconnectSharedReview() }
        f.recorder.showTitles = initiallyVisible
        await f.mobile.refreshSharedSuggestions(background: true)
        let request = try #require(f.recorder.sent.first)
        if initiallyVisible {
          #expect(request.content.categoryIdentifier == Alert.quick)
          f.recorder.showTitles = false
        } else {
          #expect(request.content.categoryIdentifier == Alert.review)
          #expect(request.content.body == MobileSuggestionCopy.openSuggestions)
        }
        #expect(!(await f.mobile.handleSuggestionNotification(id: request.identifier,
          category: request.content.categoryIdentifier, action: Alert.add)))
        #expect(f.mobile.reviewCards.count == 1)
        #expect(try await f.receiver.loadSearchIndexTasks().isEmpty)
      }
    }

    @Test func staleBannerCannotAddARevisionOrCrossAccounts() async throws {
      let f = try await fixture()
      defer { f.mobile.disconnectSharedReview() }
      await f.mobile.refreshSharedSuggestions(background: true)
      let id = try #require(f.recorder.sent.first?.identifier)
      #expect(f.mobile.suggestionAlerts.consume(id: id, category: Alert.quick, action: Alert.add,
        scope: "other", mode: .titles) == nil)
      _ = try await f.publisher.store.proposeTaskForMcp(draft: .init(title: "Revised task"),
        reason: "Changed", reference: "private-ref", replacing: f.token)
      let updated = try await f.publisher.refresh(#require(try f.publisher.publications().first))
      await f.remote.replace([updated])
      #expect(!(await f.mobile.handleSuggestionNotification(id: id, category: Alert.quick, action: Alert.add)))
      #expect(f.mobile.reviewCards.first?.title == "Revised task")
      #expect(f.recorder.sent.count == 1 && f.recorder.withdrawn == [id])
      #expect(try await f.receiver.loadSearchIndexTasks().isEmpty)
    }

    @Test func lateDuplicateStopsQuickAdd() async throws {
      let f = try await fixture()
      defer { f.mobile.disconnectSharedReview() }
      await f.mobile.refreshSharedSuggestions(background: true)
      let id = try #require(f.recorder.sent.first?.identifier)
      _ = try await f.receiver.createTask(title: "Pick up prints", notes: "")
      #expect(!(await f.mobile.handleSuggestionNotification(id: id, category: Alert.quick, action: Alert.add)))
      #expect(f.mobile.reviewCards.count == 1)
      #expect(try await f.receiver.loadSearchIndexTasks().count == 1)
    }

    @Test func catchUpForegroundChangesAndRevocationAreQuiet() async throws {
      let f = try await fixture()
      defer { f.mobile.disconnectSharedReview() }
      f.mobile.suggestionAlerts.revoke()
      await f.mobile.refreshSharedSuggestions(background: true)
      #expect(f.recorder.sent.isEmpty)
      await f.remote.replace([])
      await f.mobile.refreshSharedSuggestions()
      await f.remote.replace([f.snapshot])
      await f.mobile.refreshSharedSuggestions()
      await f.mobile.refreshSharedSuggestions(background: true)
      #expect(f.recorder.sent.isEmpty)
      f.mobile.suggestionAlertMode = .off
      await f.mobile.refreshSharedSuggestions(background: true)
      #expect(f.recorder.sent.isEmpty)
    }

    @Test func groupIsPrivateAndRevocationRemovesTheSystemEntry() async throws {
      let f = try await fixture()
      _ = try await f.publisher.store.proposeTaskForMcp(draft: .init(title: "Call the gallery"),
        reason: "Private", reference: "second")
      let item = try #require(f.publisher.publications().first { !$0.published })
      let other = try await f.publisher.refresh(item)
      await f.remote.replace([f.snapshot, other])
      await f.mobile.refreshSharedSuggestions(background: true)
      #expect(f.recorder.sent.count == 1)
      let request = try #require(f.recorder.sent.first)
      #expect(request.content.categoryIdentifier == Alert.review)
      #expect(request.content.body == MobileSuggestionCopy.openSuggestions)
      f.mobile.disconnectSharedReview()
      #expect(f.recorder.withdrawn == [request.identifier])
      #expect(f.mobile.reviewCards.isEmpty)
    }
  }
#endif
