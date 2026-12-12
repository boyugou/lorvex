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
    }

    private struct Fixture {
      let mobile: MobileStore
      let recorder: Recorder
      let remote: Remote
      let session: SharedSuggestionReview
      let receiver: SwiftLorvexCoreService
      let publisher: ProposalPublisher
      let snapshot: ProposalSnapshot
      let token: String
      let defaults: UserDefaults
    }

    private func fixture(complex: Bool = false, mode: MobileSuggestionAlerts.Mode = .titles) async throws -> Fixture {
      let zone = MemoryProposalZone()
      let remote = Remote()
      let source = try SwiftLorvexCoreService.inMemory()
      _ = try source.enableProposalSource(scope: zone.scope)
      let token = try await source.proposeTaskForMcp(draft: .init(title: "Pick up prints"),
        checklist: complex ? ["Inspect colors"] : [], reason: "Sensitive reason", reference: "private-ref")
      let publisher = ProposalPublisher(commit: .init(zone: zone), store: source)
      let snapshot = try await publisher.refresh(#require(try publisher.publications().first))
      let receiver = try SwiftLorvexCoreService.inMemory()
      let session = SharedSuggestionReview(
        queue: .init(commit: .init(zone: zone), store: receiver, sharingID: UUID()),
        read: { await remote.views })
      let defaults = try #require(UserDefaults(suiteName: "alert-test-" + UUID().uuidString))
      let mobile = MobileStore(core: receiver, defaults: defaults)
      let recorder = Recorder()
      mobile.suggestionAlerts = MobileSuggestionAlerts(defaults: defaults, center: recorder)
      mobile.sharedReview = session
      mobile.suggestionAlertMode = mode
      await mobile.refreshSharedSuggestions(background: true)
      await remote.replace([snapshot])
      return Fixture(mobile: mobile, recorder: recorder, remote: remote, session: session, receiver: receiver,
        publisher: publisher, snapshot: snapshot, token: try #require(token), defaults: defaults)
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
      reopened.sharedReview = f.session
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
