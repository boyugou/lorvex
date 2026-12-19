import Foundation
import LorvexCore
import Testing

struct TaskSuggestionMatchTests {
  private var wednesday: Date? { LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-06") }

  @Test func sameTitleOnOneDayDoesNotEraseAnEntireSeries() async throws {
    let app = try SwiftLorvexCoreService.inMemory()
    let single = try await app.createTask(TaskCreateDraft(title: "Prepare demo", dueDate: wednesday))
    let repeating = TaskCreateDraft(
      title: single.title, dueDate: wednesday,
      recurrence: TaskRecurrenceRule(freq: .weekly, byDay: ["WE"]))
    let offered = try await app.proposeTaskForMcp(draft: repeating, reason: "Every week", reference: "demo")
    #expect(offered != nil)
    let day = try await app.loadToday()
    let card = try #require(day.suggestions.first)
    let match = try #require(card.match)
    #expect(match.recurrence == nil && match.due == "2038-01-06")
    await #expect(throws: TaskSuggestionMatch.self) {
      _ = try await app.resolveTaskSuggestion(id: card.id, decision: .accept)
    }
    let saved = try await app.resolveTaskSuggestion(
      id: card.id, decision: .addSeparately(nil, confirming: match))
    #expect(saved?.recurrence?.freq == .weekly && saved?.id != single.id)
    let old = try await app.loadTask(id: single.id)
    #expect(old.recurrence == nil && old.title == single.title)
    let sameAgain = try await app.proposeTaskForMcp(draft: repeating, reason: "Again", reference: "other")
    #expect(sameAgain == nil)
  }

  @Test func editingIntoAnExistingTaskPreservesTheDraftUntilAnExplicitChoice() async throws {
    let app = try SwiftLorvexCoreService.inMemory()
    let list = try await app.createList(name: "Studio", description: nil)
    let saved = try await app.createTask(TaskCreateDraft(title: "Préparer   la salle", listID: list.id))
    _ = try await app.proposeTaskForMcp(
      draft: .init(title: "Set up"), reason: "Before the demo", reference: "room")
    let before = try await app.loadToday()
    let card = try #require(before.suggestions.first)
    #expect(card.match == nil)
    var edit = try #require(card.proposal)
    edit.draft.listID = list.id
    edit.draft.title = "PRÉPARER la salle"
    let decision = TaskSuggestionDecision.edited(edit)
    do {
      _ = try await app.resolveTaskSuggestion(id: card.id, decision: decision)
      Issue.record("Edited title bypassed duplicate review")
    } catch let match as TaskSuggestionMatch {
      #expect(match.listID == list.id && match.title == saved.title)
    }
    let unchanged = try await app.loadToday()
    #expect(unchanged.suggestions == before.suggestions)
    #expect(unchanged.localChangeSequence == before.localChangeSequence)
    let all = try await app.loadTasksForDataExport()
    #expect(all.count == 1)
    edit.draft.title = "Move the chairs"
    let result = try await app.resolveTaskSuggestion(id: card.id, decision: .edited(edit))
    #expect(result?.title == edit.draft.title)
  }

  @Test func aSecondConnectionCanChangeTheComparisonBeforeAcceptance() async throws {
    let fixture = mcpOnDiskRegistry()
    defer { fixture.cleanup() }
    let app = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    let peer = SwiftLorvexCoreService(databasePath: fixture.dbPath, writeInitiatorDefault: "user")
    let list = try await peer.createList(name: "Studio", description: nil)
    let title = "Print handouts"
    _ = try await app.proposeTaskForMcp(draft: .init(title: title), reason: "Demo", reference: "print")
    let day = try await app.loadToday()
    let card = try #require(day.suggestions.first)
    #expect(card.match == nil)
    let manual = try await peer.createTask(TaskCreateDraft(title: title, listID: list.id))
    await #expect(throws: TaskSuggestionMatch.self) {
      _ = try await app.resolveTaskSuggestion(id: card.id, decision: .accept)
    }
    let update = try await app.loadToday()
    let match = try #require(update.suggestions.first?.match)
    #expect(!match.completed)
    _ = try await peer.completeTask(id: manual.id)
    await #expect(throws: TaskSuggestionMatch.self) {
      _ = try await app.resolveTaskSuggestion(id: card.id, decision: .addSeparately(nil, confirming: match))
    }
    let latest = try await app.loadToday()
    #expect(latest.suggestions.first?.match?.completed == true)
    _ = try await app.resolveTaskSuggestion(id: card.id, decision: .dismiss)
    let all = try await app.loadTasksForDataExport()
    #expect(all.count == 1)
    let final = try await app.loadToday()
    #expect(final.suggestions.isEmpty)
  }

  @Test func distinctTimesAndDueDatesAreVisibleBeforeAChoice() async throws {
    let app = try SwiftLorvexCoreService.inMemory()
    _ = try await app.createTask(
      TaskCreateDraft(
        title: "Handoff", plannedDate: wednesday, plannedTime: 540..<570))
    let late = TaskCreateDraft(title: "Handoff", plannedDate: wednesday, plannedTime: 960..<990)
    _ = try await app.proposeTaskForMcp(draft: late, reason: "PM shift", reference: "pm")
    _ = try await app.proposeTaskForMcp(
      draft: .init(title: "Handoff", dueDate: wednesday), reason: "Contract", reference: "due")
    let day = try await app.loadToday()
    #expect(day.suggestions.count == 2)
    #expect(day.suggestions.allSatisfy { $0.match?.time == 540..<570 && $0.match?.due == nil })
    let exact = TaskCreateDraft(title: "Handoff", plannedDate: wednesday, plannedTime: 540..<570)
    let token = try await app.proposeTaskForMcp(draft: exact, reason: "AM shift", reference: "am")
    #expect(token == nil)
  }

  @Test func aDifferentDayIsIndependentButAnIdenticalSeriesIsCovered() async throws {
    let app = try SwiftLorvexCoreService.inMemory()
    let weekly = TaskCreateDraft(
      title: "Send notes", dueDate: wednesday, recurrence: .init(freq: .weekly, byDay: ["WE"]))
    _ = try await app.createTask(weekly)
    let token = try await app.proposeTaskForMcp(draft: weekly, reason: "Meeting", reference: "weekly")
    #expect(token == nil)
    let other = TaskCreateDraft(
      title: weekly.title, plannedDate: LorvexDateFormatters.utcMidnight(ofDayKey: "2038-01-07"))
    _ = try await app.proposeTaskForMcp(draft: other, reason: "Different event", reference: "thu")
    let today = try await app.loadToday()
    #expect(today.suggestions.count == 1 && today.suggestions.first?.match == nil)
  }
}
