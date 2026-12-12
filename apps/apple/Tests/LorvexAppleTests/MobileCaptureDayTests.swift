import Foundation
import LorvexCore
import Testing

@testable import LorvexMobile

@MainActor
struct MobileCaptureDayTests {
  @Test("A selected day applies per pasted line without replacing typed days, repeat schedules or lists")
  func batchDestinations() async throws {
    let core = try makeInMemoryCore()
    let work = try await core.createList(name: "Studio", description: nil)
    let home = try await core.createList(name: "House", description: nil)
    let store = MobileStore(core: core)
    await store.refresh()
    let selected = try store.captureStorageDate(daysFromLogicalToday: 9)
    let tomorrow = try store.captureStorageDate(daysFromLogicalToday: 1)
    let repeating = "Standup every mon and thu 9:30am"
    let first = try #require(store.captureParse(repeating).resolvedDueDayOffset)
    store.captureDraft.title = ["Read", "Call 3pm #House", "Pack tomorrow", repeating].joined(separator: "\n")
    store.captureDraft.defaultPlannedDate = selected
    store.captureDraft.defaultListID = work.id
    let preview = store.capturePreview("Call 3pm #House")
    #expect(preview.words.first?.label == LorvexDayPhrase.phrase(
      for: selected, logicalDay: store.logicalTodayString, position: .leading))
    await store.submitCaptureDraft()
    #expect(store.errorMessage == nil)
    let rows = try await core.listTasks(
      status: "open", listID: nil, priority: nil, text: nil, limit: 50, offset: 0).tasks
    let plain = try #require(rows.first { $0.title == "Read" })
    #expect(plain.plannedDate == selected && plain.dueDate == nil && plain.listID == work.id)
    let call = try #require(rows.first { $0.title == "Call" })
    #expect(call.plannedDate == selected && call.listID == home.id)
    #expect(call.plannedTime == 900..<930)
    #expect(rows.first { $0.title == "Pack" }?.plannedDate == tomorrow)
    let standup = try #require(rows.first { $0.title == "Standup" })
    #expect(standup.plannedDate == (try store.captureStorageDate(daysFromLogicalToday: first)))
    #expect(standup.dueDate == standup.plannedDate)
    #expect(store.captureDraft == MobileCaptureDraft())
  }

  @Test("Keeping the title literal keeps the chosen day and leaves typed words alone")
  func literalAndClear() async throws {
    let store = MobileStore(core: try makeInMemoryCore(), todayString: { "2026-12-31" })
    let selected = try store.captureStorageDate(daysFromLogicalToday: 2)
    store.captureDraft.defaultPlannedDate = selected
    #expect(store.captureDraft.hasContent && !store.captureDraft.canSubmit)
    let line = "Borrow Tomorrow at 3pm"
    let draft = try store.captureTaskDraft(line: line, notes: "", keepOriginalTitle: true)
    #expect(draft.plannedDate == selected)
    #expect(draft.plannedTime == nil && draft.title == line)
    store.captureDraft.defaultPlannedDate = nil
    #expect(!store.captureDraft.hasContent)
    #expect(try store.captureTaskDraft(line: "Borrow", notes: "").plannedDate == nil)
  }

  @Test("An open draft keeps its absolute day over New Year and preserves an independent due date")
  func retainedDay() throws {
    let store = MobileStore(core: try makeInMemoryCore(), todayString: { "2027-01-01" })
    let chosen = try #require(PlannedDayBridge.storageDate(forLogicalDay: "2026-12-31", addingDays: 1))
    store.captureDraft.defaultPlannedDate = chosen
    let draft = try store.captureTaskDraft(line: "Print due tomorrow", notes: "")
    #expect(draft.plannedDate == chosen)
    #expect(draft.dueDate == (try store.captureStorageDate(daysFromLogicalToday: 1)))
  }
}
