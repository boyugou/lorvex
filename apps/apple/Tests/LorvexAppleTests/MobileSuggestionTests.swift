import LorvexCore
import Testing

@testable import LorvexMobile

@MainActor
struct MobileSuggestionTests {
  @Test func revisedWhileOpenCannotBeAcceptedThroughOldButton() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let store = MobileStore(core: core)
    let token = try await core.proposeTaskForMcp(
      draft: .init(title: "Order prints"),
      reason: "Gallery", reference: "prints")
    store.snapshot.today = try await core.loadToday()
    let first = try #require(store.snapshot.today.suggestions.first)
    let receipt: String = try #require(token)
    _ = try await core.proposeTaskForMcp(
      draft: .init(title: "Order proofs"),
      reason: "Gallery", reference: "prints", replacing: receipt)
    #expect(await store.resolveLocalSuggestion(first.id, decision: .accept) == .stale)
    let current = try #require(store.snapshot.today.suggestions.first)
    #expect(current.reviewID == first.reviewID && current.id != first.id)
    #expect(await store.resolveLocalSuggestion(current.id, decision: .dismiss) == .resolved)
    #expect(store.snapshot.today.suggestions.isEmpty)
    #expect(try await core.loadSearchIndexTasks().isEmpty)
  }

  @Test func aFailedDecisionCarriesItsOwnMessageNotAnotherActionsAlert() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let store = MobileStore(core: core)
    _ = try await core.proposeTaskForMcp(
      draft: .init(title: "Order prints"),
      reason: "Gallery", reference: "prints")
    store.snapshot.today = try await core.loadToday()
    let card = try #require(store.snapshot.today.suggestions.first)
    var blank = try #require(card.proposal)
    blank.draft.title = "  "
    store.errorMessage = "Another action failed."

    let outcome = await store.resolveLocalSuggestion(card.id, decision: .edited(blank))

    guard case .failed(let message) = outcome else {
      Issue.record("Expected the decision to fail, got \(outcome)")
      return
    }
    #expect(message != nil && message != "Another action failed.")
  }

  @Test func editedRecurringDraftPreservesAnchorAndChecklist() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let store = MobileStore(core: core)
    let day = LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06")
    _ = try await core.proposeTaskForMcp(
      draft: .init(
        title: "Plan", estimatedMinutes: 45, dueDate: day,
        plannedDate: day, plannedTime: 840..<885,
        recurrence: .init(freq: .weekly, byDay: ["WE"])), checklist: ["Sketch", "Share"],
      reminders: ["2038-01-06T13:50:00Z"], reason: "Workshop", reference: "workshop")
    store.snapshot.today = try await core.loadToday()
    let card = try #require(store.snapshot.today.suggestions.first)
    var proposal = try #require(card.proposal)
    proposal.draft.title = "Plan workshop"
    let time = try #require(proposal.draft.plannedTime)
    proposal.draft.plannedTime = LorvexTaskFieldChoices.time(time, movingStartTo: 900)
    proposal.checklist.removeLast()
    let result = await store.reviewSuggestion(card, action: .decide(.edited(proposal)))
    #expect(await store.resolveLocalSuggestion(card.id, decision: .accept) == .stale)
    let tasks = try await core.loadAgendaTasks(from: "2038-01-06", to: "2038-01-06")
    let saved = try #require(tasks.first)
    #expect(tasks.count == 1 && saved.title == "Plan workshop")
    guard case .added(let task) = result else {
      Issue.record("Missing committed task")
      return
    }
    #expect(task.id == saved.id && task.title == saved.title)
    var session = MobileSuggestionSession()
    session.record(task, lists: [])
    #expect(store.captureReceipt == nil)
    session.openOnDismiss = true
    session.finish(in: store)
    #expect(store.selectedTab == .today)
    #expect(store.routePath == [.task(saved.id)])
    #expect(store.captureReceipt == nil)
    #expect(session.receipt == nil && !session.openOnDismiss)
    #expect(saved.dueDate == day && saved.recurrence != nil)
    let detail = try await core.loadTask(id: saved.id)
    #expect(detail.checklistItems.map(\.text) == ["Sketch"])
    #expect(detail.plannedDate == day && detail.plannedTime == 900..<945)
    #expect(detail.estimatedMinutes == 45 && detail.recurrence?.byDay == ["WE"])
    #expect(detail.reminders.map(\.reminderAt) == ["2038-01-06T13:50:00.000Z"])
  }

  @Test func changingDeadlinePreservesThePlan() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let store = MobileStore(core: core)
    let day = LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06")
    let task = try await core.createTask(.init(title: "Print", plannedDate: day, plannedTime: 480..<500))
    _ = try await core.proposeDeadlineForMcp(
      taskID: task.id, expected: nil, proposed: "2038-01-08",
      reason: "Workshop", reference: "dates")
    store.snapshot.today = try await core.loadToday()
    let card = try #require(store.snapshot.today.suggestions.first)
    #expect(await store.resolveLocalSuggestion(card.id, decision: .applyDeadline) == .resolved)
    let saved = try await core.loadTask(id: task.id)
    #expect(saved.plannedDate == day && saved.plannedTime == task.plannedTime)
    #expect(saved.dueDate == LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-08"))
    #expect(try await core.loadSearchIndexTasks().count == 1)
  }

  @Test func lateCollisionRequiresComparison() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let store = MobileStore(core: core)
    _ = try await core.proposeTaskForMcp(
      draft: .init(title: "Get paper", dueDate: LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-08")),
      reason: "Workshop", reference: "paper")
    store.snapshot.today = try await core.loadToday()
    let card = try #require(store.snapshot.today.suggestions.first)
    let existing = try await core.createTask(title: "Get paper", notes: "")
    guard case .compare(let match) = await store.resolveLocalSuggestion(card.id, decision: .accept) else {
      Issue.record("Expected a fresh comparison")
      return
    }
    #expect(store.snapshot.today.suggestions.count == 1)
    guard
      case .added(let task) = await store.resolveLocalSuggestion(
        card.id,
        decision: .addSeparately(nil, confirming: match))
    else {
      Issue.record("Missing separate task")
      return
    }
    #expect(task.id != existing.id)
    #expect(try await core.loadTask(id: task.id).title == "Get paper")
    #expect(try await core.loadSearchIndexTasks().count == 2)
  }

  @Test func sessionKeepsOnlyItsCommittedTasksAndOpensOnOriginalStack() async throws {
    let core = try await makeSeededInMemoryCore()
    let store = MobileStore(core: core)
    await store.refresh()
    store.selectedTab = .tasks
    let list = try #require(store.lists?.lists.first { !$0.isInbox })
    var session = MobileSuggestionSession()
    var ids: [LorvexTask.ID] = []
    for title in ["Confirm slide order", "Pick up the prints"] {
      _ = try await core.proposeTaskForMcp(
        draft: .init(title: title, listID: ids.isEmpty ? list.id : nil), reason: "Workshop", reference: title)
      store.snapshot.today = try await core.loadToday()
      let card = try #require(store.reviewCards.first { $0.title == title })
      guard case .added(let task) = await store.reviewSuggestion(card, action: .decide(.accept)) else {
        Issue.record("Expected a new task")
        return
      }
      ids.append(task.id)
      session.record(task, lists: store.lists?.lists ?? [])
      session.record(task, lists: store.lists?.lists ?? [])
      #expect(store.captureReceipt == nil)
    }
    session.finish(in: store)
    let batch = try #require(store.captureReceipt)
    #expect(batch.entries.map(\.id) == ids)
    #expect(batch.destinations == [list.displayName, LorvexListNaming.localizedInboxName])
    #expect(store.tasksRoutePath.isEmpty)
    store.openCaptureReceipt(batch)
    #expect(store.tasksRoutePath == [.capturedTasks(batch)])
    session.finish(in: store)
    #expect(store.captureReceipt == nil)
  }
}
