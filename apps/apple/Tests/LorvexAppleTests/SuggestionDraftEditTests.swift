import Foundation
import Testing

@testable import LorvexApple
@testable import LorvexCore

struct SuggestionDraftEditTests {
  private let wed = LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06")
  private let fri = LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-08")

  @Test func restoringStepsKeepsTheChosenOccurrenceAndOrder() {
    let original = ["Check", "Check", "Print"]
    var rows = SuggestionSteps(original: original, retained: original)
    rows.toggle(0)
    #expect(rows.included == IndexSet([1, 2]))
    rows.toggle(2)
    rows.toggle(1)
    #expect(rows.values.isEmpty)
    rows.toggle(2)
    rows.toggle(0)
    #expect(rows.values == ["Check", "Print"])
    rows.toggle(1)
    #expect(rows.values == original)
    let reopened = SuggestionSteps(original: original, retained: ["Print"])
    #expect(reopened.included == IndexSet([2]))
  }

  @Test func acceptingEditedStepsPreservesSeriesAndOtherEdits() async throws {
    let app = try SwiftLorvexCoreService.inMemory()
    _ = try await app.proposeTaskForMcp(
      draft: .init(title: "Workshop", dueDate: wed, recurrence: .init(freq: .weekly, byDay: ["WE"])),
      checklist: ["Print", "Set up", "Share"], reason: "Weekly session", reference: "workshop")
    let snapshot = try await app.loadToday()
    let card = try #require(snapshot.suggestions.first)
    var proposal = try #require(card.proposal)
    var rows = SuggestionSteps(original: proposal.checklist, retained: proposal.checklist)
    rows.toggle(0)
    rows.toggle(1)
    proposal.draft.notes = "Use the new handout"
    rows.toggle(0)
    proposal.checklist = rows.values
    let result = try await app.resolveTaskSuggestion(id: card.id, decision: .edited(proposal))
    let saved = try #require(result)
    #expect(saved.notes == proposal.draft.notes)
    // The store materializes the default weekly interval when saving.
    #expect(saved.recurrence == TaskRecurrenceRule(freq: .weekly, interval: 1, byDay: ["WE"]))
    #expect(try await app.loadTask(id: saved.id).checklistItems.map(\.text) == ["Print", "Share"])
  }

  @Test("Keeping my estimate adopts the assistant's revised calendar block", arguments: [nil, 40] as [Int?])
  func estimateAcrossRevision(minutes: Int?) async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let token = try await core.proposeTaskForMcp(
      draft: .init(title: "Outline", estimatedMinutes: 25, plannedDate: wed, plannedTime: 840..<865),
      reason: "Workshop", reference: "outline")
    let first = try #require(try await core.loadToday().suggestions.first)
    let original = try #require(first.proposal)
    var edit = SuggestionDraftEdit(version: first.id, original: original, value: original)
    edit.value.draft.estimatedMinutes = minutes
    let receipt: String = try #require(token)
    _ = try await core.proposeTaskForMcp(
      draft: .init(title: "Final outline", estimatedMinutes: 30, plannedDate: fri, plannedTime: 600..<660),
      reason: "Moved to Friday", reference: "outline", replacing: receipt)
    let update = try #require(try await core.loadToday().suggestions.first)
    let recovered = try #require(edit.recovery(for: update))
    #expect(recovered.value.draft.estimatedMinutes == minutes)
    #expect(try await core.loadSearchIndexTasks().isEmpty)
    let created = try #require(try await core.resolveTaskSuggestion(id: update.id, decision: .edited(recovered.value)))
    let saved = try await core.loadTask(id: created.id)
    #expect(saved.estimatedMinutes == minutes)
    #expect(saved.plannedDate == fri && saved.plannedTime == 600..<660)
  }

  @Test func movingTimeSurvivesARevisionWithoutFreezingOtherFields() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let token = try await core.proposeTaskForMcp(
      draft: .init(title: "Outline", plannedDate: wed, plannedTime: 840..<865),
      reason: "Workshop", reference: "outline")
    let first = try #require(try await core.loadToday().suggestions.first)
    let original = try #require(first.proposal)
    var edit = SuggestionDraftEdit(version: first.id, original: original, value: original)
    let block = try #require(original.draft.plannedTime)
    edit.value.draft.plannedTime = LorvexTaskFieldChoices.time(block, movingStartTo: 900)
    let receipt: String = try #require(token)
    _ = try await core.proposeTaskForMcp(
      draft: .init(title: "Final outline", dueDate: fri, plannedDate: fri, plannedTime: 600..<625),
      checklist: ["Proofread"], reminders: ["2038-01-08T13:50:00Z"],
      reason: "Rescheduled", reference: "outline", replacing: receipt)
    let latest = try #require(try await core.loadToday().suggestions.first)
    let merged = try #require(edit.recovery(for: latest))
    #expect(try await core.loadSearchIndexTasks().isEmpty)
    #expect(merged.value.draft.plannedTime == 900..<925 && merged.value.draft.plannedDate == fri)
    #expect(merged.value.draft.title == "Final outline" && merged.value.draft.dueDate == fri)
    #expect(merged.value.checklist == ["Proofread"] && merged.value.reminders.count == 1)
    _ = try await core.resolveTaskSuggestion(id: latest.id, decision: .edited(merged.value))
    let task = try #require(try await core.loadAgendaTasks(on: "2038-01-08").first)
    #expect(task.plannedTime == 900..<925 && task.plannedDate == fri)
  }

  @Test func remindersNeedDistinctFutureTimesWhileReviewStaysOpen() throws {
    let now = try #require(wed)
    let next = now.addingTimeInterval(60)
    let second = next.addingTimeInterval(600)
    let first = SuggestionReminderReview([now, next, next, second], now: now)
    #expect(first.problems == [0: .expired, 2: .duplicate])
    #expect(first.nextExpiry == next)
    let corrected = SuggestionReminderReview([next, second], now: now)
    #expect(corrected.problems.isEmpty)
    let later = SuggestionReminderReview([next, second], now: next)
    #expect(later.problems == [0: .expired] && later.nextExpiry == second)
    let merged = SuggestionReminderReview((1...51).map { now.addingTimeInterval(Double($0) * 60) }, now: now)
    #expect(merged.problems == [50: .limit])
  }

  @Test func rescheduledReminderSurvivesAssistantRevisionAndSavesOnce() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let old = "2038-01-06T13:45:00Z"
    let extra = "2038-01-06T10:30:00Z"
    let mine = try #require(TaskReminderDateTime.instant(from: "2038-01-06T14:45:00Z"))
    let token = try await core.proposeTaskForMcp(
      draft: .init(title: "Prepare notes", plannedDate: wed, plannedTime: 840..<865),
      reminders: [old], reason: "Studio", reference: "notes")
    let card = try #require(try await core.loadToday().suggestions.first)
    let initial = try #require(card.proposal)
    var edit = SuggestionDraftEdit(version: card.id, original: initial, value: initial)
    edit.value.draft.plannedTime = 900..<925
    #expect(edit.value.reminders == initial.reminders)
    edit.value.reminders[0] = mine
    _ = try await core.proposeTaskForMcp(
      draft: .init(title: "Prepare studio notes", plannedDate: wed, plannedTime: 840..<865),
      reminders: [old, extra], reason: "Studio", reference: "notes", replacing: token)
    let update = try #require(try await core.loadToday().suggestions.first)
    let recovered = try #require(edit.recovery(for: update))
    let earlier = try #require(TaskReminderDateTime.instant(from: extra))
    #expect(recovered.value.reminders == [earlier, mine])
    var agreed = try #require(update.proposal)
    agreed.reminders = [mine]
    #expect(edit.applyingChanges(to: agreed).reminders == [mine])
    #expect(try await core.loadSearchIndexTasks().isEmpty)
    let saved = try #require(try await core.resolveTaskSuggestion(id: update.id, decision: .edited(recovered.value)))
    let task = try await core.loadTask(id: saved.id)
    #expect(task.title == "Prepare studio notes" && task.plannedTime == 900..<925)
    #expect(
      task.reminders.compactMap { TaskReminderDateTime.instant(from: $0.reminderAt) }.sorted() == [earlier, mine])
  }

  @Test func revisionsKeepTheReviewButInvalidateEveryOldButton() async throws {
    let app = try SwiftLorvexCoreService.inMemory()
    let token = try await app.proposeTaskForMcp(
      draft: .init(title: "Prepare handouts", notes: "Old location", plannedDate: wed, plannedTime: 500..<520),
      checklist: ["Print"], reason: "Workshop", reference: "room")
    let snapshot = try await app.loadToday()
    let first = try #require(snapshot.suggestions.first)
    let before = try #require(first.proposal)
    var edit = SuggestionDraftEdit(version: first.id, original: before, value: before)
    #expect(!edit.changed)
    edit.value.draft.title = "Prepare exercises"
    edit.value.draft.notes = "Use the short example"
    #expect(edit.changed)
    let receipt: String = try #require(token)
    let next = try await app.proposeTaskForMcp(
      draft: .init(title: "Slides", plannedDate: wed), reason: "Online", reference: "room",
      replacing: receipt)
    let revision: String = try #require(next)
    let last = try await app.proposeTaskForMcp(
      draft: .init(title: "Slides", plannedDate: fri, plannedTime: 600..<660),
      checklist: ["Share"], reason: "Moved to Friday", reference: "room", replacing: revision)
    #expect(last != nil)
    let latest = try await app.loadToday()
    let revised = try #require(latest.suggestions.first)
    #expect(first.reviewID == revised.reviewID)
    #expect(first.id != revised.id)
    let stale = try await app.resolveTaskSuggestion(id: first.id, decision: .edited(edit.value))
    #expect(stale == nil)
    let updated = try #require(revised.proposal)
    #expect(edit.recovery(for: first) == nil)
    let recovered = try #require(edit.recovery(for: revised))
    #expect(recovered.original == updated)
    let result = recovered.value
    #expect(result.draft.title == edit.value.draft.title)
    #expect(result.draft.notes == edit.value.draft.notes)
    #expect(result.checklist == ["Share"])
    #expect(result.draft.plannedDate == fri && result.draft.plannedTime == 600..<660)
    let noSave = try await app.loadTasksForDataExport()
    #expect(noSave.isEmpty)
    let saved = try await app.resolveTaskSuggestion(id: revised.id, decision: .edited(result))
    #expect(saved?.title == "Prepare exercises" && saved?.plannedDate == fri)
    #expect(saved?.notes == "Use the short example")
  }

  @Test func alreadyIncorporatedEditsNeedNoDecision() async throws {
    let app = try SwiftLorvexCoreService.inMemory()
    let token = try await app.proposeTaskForMcp(
      draft: .init(title: "Draft"), checklist: ["Print"], reason: "Workshop", reference: "slides")
    let first = try await app.loadToday()
    let card = try #require(first.suggestions.first)
    let before = try #require(card.proposal)
    var edit = SuggestionDraftEdit(version: card.id, original: before, value: before)
    let receipt: String = try #require(token)
    _ = try await app.proposeTaskForMcp(
      draft: .init(title: "Slides"), checklist: ["Share"], reason: "Online", reference: "slides", replacing: receipt)
    let latest = try await app.loadToday()
    let revised = try #require(latest.suggestions.first)
    #expect(edit.recovery(for: revised) == nil)
    edit.value.checklist = []
    edit.value.draft.title = "Slides"
    #expect(edit.changed)
    #expect(edit.recovery(for: revised) == nil)
  }

  @Test func removedItemsStayRemovedWithoutRecoveringSupersededDetails() throws {
    let a = try #require(wed)
    let b = try #require(fri)
    let original = TaskProposal(
      draft: .init(title: "Talk", tags: ["old", "delete"], dependsOn: ["a", "b"]),
      checklist: ["Rehearse", "Print", "Print", "Call"], reminders: [a])
    var edit = SuggestionDraftEdit(version: "1", original: original, value: original)
    edit.value.draft.tags = []
    edit.value.draft.dependsOn = ["a"]
    edit.value.reminders = []
    edit.value.checklist = ["Rehearse", "Print"]
    let latest = TaskProposal(
      draft: .init(title: "Talk", tags: ["delete", "new"], dependsOn: ["b", "c"]),
      checklist: ["Print", "Print", "Call", "Share"], reminders: [a, b])
    let result = edit.applyingChanges(to: latest)
    #expect(result.draft.tags == ["new"] && result.draft.dependsOn == ["c"])
    #expect(result.checklist == ["Print", "Share"] && result.reminders == [b])
  }

  @Test func clearedPlanCannotLeaveOrphanTimeAndPersonalDeadlineCannotStartAnUnintendedSeries() {
    let original = TaskProposal(draft: .init(title: "Talk", plannedDate: wed), checklist: [], reminders: [])
    var edit = SuggestionDraftEdit(version: "1", original: original, value: original)
    edit.value.draft.plannedDate = nil
    edit.value.draft.dueDate = wed
    let revised = TaskProposal(
      draft: .init(
        title: "Talk", dueDate: fri, plannedDate: fri, plannedTime: 600..<615,
        recurrence: .init(freq: .weekly, byDay: ["FR"])), checklist: [], reminders: [])
    let result = edit.applyingChanges(to: revised)
    #expect(result.draft.plannedDate == nil && result.draft.plannedTime == nil)
    #expect(result.draft.dueDate == wed && result.draft.recurrence == nil)
  }
}
