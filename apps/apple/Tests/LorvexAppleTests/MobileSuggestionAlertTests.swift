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
      var beforePermissionReturns: (() -> Void)?
      var beforeSendReturns: (() -> Void)?
      var enabled = true
      func permission() async -> SuggestionAlertPermission {
        beforePermissionReturns?()
        guard enabled else { return .disabled }
        return showTitles ? .titles : .discreet
      }
      func send(_ request: UNNotificationRequest) async throws {
        sent.append(request)
        beforeSendReturns?()
      }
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
      let token = try await source.proposeTaskForMcp(
        draft: .init(title: "Pick up prints"),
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
      return Fixture(
        mobile: mobile, recorder: recorder, remote: remote, zone: zone, session: session, receiver: receiver,
        publisher: publisher, snapshot: snapshot, token: try #require(token), defaults: defaults)
    }

    // A synthetic payload is parsed by the real CloudKit SDK. The hint
    // contains no proposal content or ID and cannot grant permission.
    private func wake(
      _ scope: String, kind: String = "fet", database: Int = 1,
      container: String = LorvexProductMetadata.cloudKitContainerIdentifier
    ) -> ProposalZoneWake? {
      let info: [String: Any] = [
        "aps": ["content-available": 1],
        "ck": [
          "ce": 2, "cid": container, "nid": UUID().uuidString,
          "ckuserid": "_0123456789abcdef0123456789abcdef",
          kind: [
            "dbs": database, "sid": ProposalZoneWake.identifier(scope: scope),
            "zid": "LorvexProposalQA-Sample", "zoid": "_defaultOwner",
          ],
        ] as [String: Any],
      ]
      return ProposalZoneWake(info)
    }

    @Test func onlyPrivateZoneHintsForThisReceiverCanDiscoverSuggestions() async throws {
      let f = try await fixture()
      defer { f.mobile.disconnectSharedReview() }
      let scope = f.zone.scope
      #expect(wake(scope, kind: "met") == nil)
      #expect(wake(scope, kind: "qry") == nil)
      #expect(wake(scope, database: 3) == nil)
      #expect(wake(scope, container: "iCloud.com.example.other") == nil)
      #expect(wake("bad") == nil)
      let hint = try #require(wake(scope))
      let foreign = try #require(wake(String(repeating: "b", count: 64)))
      #expect(await f.mobile.handleSuggestionWake(foreign) { true } == .noData)
      #expect(f.mobile.reviewCards.isEmpty)
      #expect(await f.mobile.handleSuggestionWake(hint) { true } == .newData)
      #expect(await f.mobile.handleSuggestionWake(hint) { true } == .noData)
      #expect(f.mobile.reviewCards.count == 1)
      #expect(f.recorder.sent.count == 1)
      #expect(try await f.receiver.loadSearchIndexTasks().isEmpty)
      await f.remote.replace([])
      #expect(await f.mobile.handleSuggestionWake(hint) { true } == .newData)
      #expect(f.mobile.reviewCards.isEmpty)
      #expect(f.recorder.withdrawn == f.recorder.sent.map(\.identifier))
      f.mobile.disconnectSharedReview()
      #expect(await f.mobile.handleSuggestionWake(hint) { true } == .noData)
    }

    @Test func wakeAfterEnteringForegroundIsQuietAndDoesNotSendStagedChoices() async throws {
      let f = try await fixture()
      defer { f.mobile.disconnectSharedReview() }
      let hint = try #require(wake(f.zone.scope))
      let receiver = try #require(f.session.receiver)
      let queue = ProposalDecisionQueue(
        commit: .init(zone: f.zone), store: f.receiver,
        sharingID: receiver.generation, receiver: receiver)
      try queue.enqueue(.dismiss, reviewing: f.snapshot)
      #expect(await f.mobile.handleSuggestionWake(hint) { false } == .newData)
      #expect(f.mobile.sharedReviewItems.first?.phase == .queued)
      #expect(try queue.ids().count == 1)
      #expect(f.recorder.sent.isEmpty)
      #expect(await f.mobile.handleSuggestionWake(hint) { true } == .noData)
      #expect(try queue.ids().count == 1)
    }

    private final class Visibility {
      var background = true
    }

    @Test func reEnablingSystemAlertsDoesNotReplayMissedNotifications() async throws {
      let f = try await fixture()
      defer { f.mobile.disconnectSharedReview() }
      f.recorder.enabled = false
      await f.mobile.refreshSharedSuggestions(background: true)
      #expect(f.recorder.sent.isEmpty)
      f.recorder.enabled = true
      await f.mobile.refreshSharedSuggestions(background: true)
      #expect(f.recorder.sent.isEmpty)
      #expect(f.mobile.reviewCards.count == 1)
    }

    @Test func disablingSystemAlertsAfterDeliveryPreventsQuickApproval() async throws {
      let f = try await fixture()
      defer { f.mobile.disconnectSharedReview() }
      await f.mobile.refreshSharedSuggestions(background: true)
      let request = try #require(f.recorder.sent.first)
      f.recorder.enabled = false
      #expect(
        !(await f.mobile.handleSuggestionNotification(
          id: request.identifier, category: Alert.quick,
          action: Alert.add)))
      #expect(f.mobile.reviewCards.count == 1)
      #expect(try await f.receiver.loadSearchIndexTasks().isEmpty)
    }

    @Test func foregroundDuringPermissionCheckKeepsTheCardWithoutAnAlert() async throws {
      let f = try await fixture()
      defer { f.mobile.disconnectSharedReview() }
      let hint = try #require(wake(f.zone.scope))
      let visibility = Visibility()
      f.recorder.beforePermissionReturns = { visibility.background = false }
      #expect(await f.mobile.handleSuggestionWake(hint) { visibility.background } == .newData)
      #expect(f.mobile.reviewCards.count == 1)
      #expect(f.recorder.sent.isEmpty)
      visibility.background = true
      f.recorder.beforePermissionReturns = nil
      #expect(await f.mobile.handleSuggestionWake(hint) { visibility.background } == .noData)
      #expect(f.recorder.sent.isEmpty)
    }

    @Test func cancelledWakeDuringPermissionCheckDoesNotPost() async throws {
      let f = try await fixture()
      defer { f.mobile.disconnectSharedReview() }
      let hint = try #require(wake(f.zone.scope))
      f.recorder.beforePermissionReturns = { withUnsafeCurrentTask { $0?.cancel() } }
      #expect(await f.mobile.handleSuggestionWake(hint) { true } == .noData)
      #expect(f.recorder.sent.isEmpty)
    }

    @Test func cancelledWakeDuringDeliveryWithdrawsTheRequestAndInvalidatesItsAction() async throws {
      let f = try await fixture()
      defer { f.mobile.disconnectSharedReview() }
      let hint = try #require(wake(f.zone.scope))
      f.recorder.beforeSendReturns = { withUnsafeCurrentTask { $0?.cancel() } }
      #expect(await f.mobile.handleSuggestionWake(hint) { true } == .noData)
      let request = try #require(f.recorder.sent.first)
      #expect(f.recorder.withdrawn == [request.identifier])
      #expect(
        f.mobile.suggestionAlerts.consume(
          id: request.identifier, category: Alert.quick, action: Alert.add,
          scope: f.session.alertScope, mode: .titles) == nil)
    }

    @Test func overlappingWakesCoalesceAndOptOutWinsOverBothReads() async throws {
      let f = try await fixture()
      let hint = try #require(wake(f.zone.scope))
      await f.remote.hold()
      let first = Task { await f.mobile.handleSuggestionWake(hint) { true } }
      await f.remote.waitForRead()
      let second = Task { await f.mobile.handleSuggestionWake(hint) { true } }
      for _ in 0..<1000 where f.mobile.reviewWaiters.isEmpty { await Task.yield() }
      #expect(f.mobile.reviewWaiters.count == 1)
      #expect(await f.mobile.handleSuggestionWake(hint) { true } == .noData)
      f.mobile.disconnectSharedReview()
      await f.remote.release()
      #expect(await first.value == .noData)
      #expect(await second.value == .noData)
      #expect(f.mobile.reviewWaiters.isEmpty)
      #expect(f.mobile.waitingSuggestionWake == nil)
      #expect(f.mobile.reviewCards.isEmpty)
      #expect(f.recorder.sent.isEmpty)
    }

    @Test func expiredWakeCannotPresentLateDataOrConsumeTheNextActivation() async throws {
      let f = try await fixture()
      defer { f.mobile.disconnectSharedReview() }
      let hint = try #require(wake(f.zone.scope))
      #expect(await f.mobile.handleSuggestionWake(hint, deadline: .zero) { true } == .noData)
      #expect(f.mobile.reviewCards.isEmpty)
      await f.remote.hold()
      let fetch = Task { await f.mobile.handleSuggestionWake(hint) { true } }
      await f.remote.waitForRead()
      fetch.cancel()
      let result = await fetch.value
      #expect(result == .noData)
      #expect(f.mobile.reviewCards.isEmpty)
      let activation = Task { await f.mobile.refreshSharedSuggestions() }
      for _ in 0..<1000 where f.mobile.reviewWaiters.isEmpty { await Task.yield() }
      #expect(f.mobile.reviewWaiters.count == 1)
      await f.remote.release()
      await activation.value
      #expect(f.mobile.reviewCards.count == 1)
      #expect(f.recorder.sent.isEmpty)
    }

    enum WhileWaiting: Sendable { case finish, revoke, cancel }

    @Test(arguments: [WhileWaiting.finish, .revoke, .cancel])
    func sheetDecisionWaitsForRefreshAndHonorsCancellation(_ interruption: WhileWaiting) async throws {
      let f = try await fixture()
      defer { f.mobile.disconnectSharedReview() }
      await f.mobile.refreshSharedSuggestions()
      let card = try #require(f.mobile.reviewCards.first)
      await f.remote.hold()
      let refresh = Task { await f.mobile.refreshSharedSuggestions() }
      await f.remote.waitForRead()
      let tap = Task { await f.mobile.reviewSuggestion(card, action: .decide(.accept)) }
      for _ in 0..<1000 where f.mobile.reviewWaiters.isEmpty { await Task.yield() }
      #expect(f.mobile.reviewWaiters.count == 1)
      switch interruption {
      case .finish: break
      case .revoke: f.mobile.disconnectSharedReview()
      case .cancel: tap.cancel()
      }
      await f.remote.release()
      await refresh.value
      #expect(await tap.value == (interruption == .finish ? .resolved : .stale))
      #expect(f.mobile.reviewWaiters.isEmpty)
      #expect(try await f.receiver.loadSearchIndexTasks().count == (interruption == .finish ? 1 : 0))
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
        await f.mobile.handleSuggestionNotification(
          id: notification.identifier, category: Alert.quick, action: Alert.add)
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
      let queue = ProposalDecisionQueue(
        commit: .init(zone: f.zone), store: f.receiver,
        sharingID: binding.generation, receiver: binding)
      try queue.enqueue(.add(), reviewing: f.snapshot)
      await f.mobile.handleCloudKitAccountChange()
      #expect(f.mobile.sharedReview == nil)
      #expect(f.mobile.reviewCards.isEmpty)
      #expect(f.recorder.withdrawn.count == 1)
      #expect(try f.receiver.proposalReceiver() == binding)
      #expect(try queue.ids() == [f.snapshot.record.id])
      let active = try SharedSuggestionReview.reopen(
        zone: f.zone, store: f.receiver,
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
      let queue = ProposalDecisionQueue(
        commit: .init(zone: f.zone), store: f.receiver,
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
      f.mobile.sharedReview = try SharedSuggestionReview.reopen(
        zone: f.zone, store: f.receiver, read: { [snapshot = f.snapshot] in [snapshot] })
      f.mobile.suggestionAlertMode = .titles
      #expect(
        !(await f.mobile.handleSuggestionNotification(
          id: request.identifier,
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
      reopened.sharedReview = try SharedSuggestionReview.reopen(
        zone: f.zone, store: f.receiver,
        read: { [remote = f.remote] in await remote.read() })
      #expect(reopened.sharedReview !== f.session)
      #expect(reopened.sharedReview?.alertScope == f.session.alertScope)
      #expect(
        await reopened.handleSuggestionNotification(id: request.identifier, category: Alert.quick, action: Alert.add))
      #expect(
        !(await reopened.handleSuggestionNotification(id: request.identifier, category: Alert.quick, action: Alert.add))
      )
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
      #expect(
        !(await f.mobile.handleSuggestionNotification(
          id: id, category: Alert.quick,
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
        #expect(
          !(await f.mobile.handleSuggestionNotification(
            id: request.identifier, category: Alert.review, action: Alert.add)))
        #expect(
          await f.mobile.handleSuggestionNotification(
            id: request.identifier, category: Alert.review, action: Alert.open))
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
        #expect(
          !(await f.mobile.handleSuggestionNotification(
            id: request.identifier,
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
      #expect(
        f.mobile.suggestionAlerts.consume(
          id: id, category: Alert.quick, action: Alert.add,
          scope: "other", mode: .titles) == nil)
      _ = try await f.publisher.store.proposeTaskForMcp(
        draft: .init(title: "Revised task"),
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
      _ = try await f.publisher.store.proposeTaskForMcp(
        draft: .init(title: "Call the gallery"),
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
