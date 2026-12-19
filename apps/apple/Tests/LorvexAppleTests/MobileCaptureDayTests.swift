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
    #expect(
      preview.words.first?.label
        == LorvexDayPhrase.phrase(
          for: selected, logicalDay: store.logicalTodayString, position: .leading))
    await store.submitCaptureDraft()
    #expect(store.errorMessage == nil)
    let rows = try await core.listTasks(
      status: "open", listID: nil, priority: nil, text: nil, limit: 50, offset: 0
    ).tasks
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

  @Test("Expanded capture previews resolve the list and day for each line, even after dismissal")
  func previewDestinations() async throws {
    let core = try makeInMemoryCore()
    let studio = try await core.createList(name: "Studio", description: nil)
    _ = try await core.createList(name: "House", description: nil)
    let store = MobileStore(core: core, todayString: { "2026-12-14" })
    await store.refresh()
    let chosen = try store.captureStorageDate(daysFromLogicalToday: 5)
    let tomorrow = try store.captureStorageDate(daysFromLogicalToday: 1)
    let chosenLabel = LorvexDayPhrase.phrase(for: chosen, logicalDay: store.logicalTodayString, position: .leading)
    let tomorrowLabel = LorvexDayPhrase.phrase(for: tomorrow, logicalDay: store.logicalTodayString, position: .leading)
    let input = "Buy paper tomorrow #House"
    var draft = MobileCaptureDraft(title: "  Write  \n\n" + input + "\nCall every Wednesday")
    draft.defaultListID = studio.id
    draft.defaultPlannedDate = chosen
    let lines = draft.parsedTitles
    try #require(lines.count == 3)
    let plain = store.batchPreview(lines[0], draft: draft)
    #expect(plain.title == "Write")
    #expect(plain.words.map(\.label) == [chosenLabel, "Studio"])
    let override = store.batchPreview(lines[1], draft: draft)
    #expect(override.title == "Buy paper")
    #expect(override.words.map(\.label) == [tomorrowLabel, "House"])
    let repeatLine = store.batchPreview(lines[2], draft: draft)
    #expect(repeatLine.title == "Call")
    #expect(repeatLine.words.contains { $0.id == "repeats" })
    #expect(!repeatLine.words.contains { $0.label == chosenLabel })
    draft.keepsOriginalTitle = true
    let literal = store.batchPreview(input, draft: draft)
    #expect(literal.title == input)
    #expect(literal.words == plain.words)
    draft.defaultListID = nil
    draft.defaultPlannedDate = nil
    let inbox = store.batchPreview(input, draft: draft)
    #expect(inbox.words.map(\.label) == [LorvexListNaming.localizedInboxName])
    #expect(store.capturePreview("Write") == .empty)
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

extension MobileCaptureDayTests {
  @Test("Moving a typed day leaves the sentence, deadline, list and clock intact through the write")
  func correctOneDay() async throws {
    let core = try makeInMemoryCore()
    let studio = try await core.createList(name: "Studio", description: nil)
    let store = MobileStore(core: core)
    await store.refresh()
    let input = "Review the outline tomorrow 3pm 20 min by Friday urgent #Studio #paper"
    store.captureDraft = MobileCaptureDraft(title: input, notes: "Bring a copy")
    let parsed = store.captureParse(input)
    let today = try store.captureStorageDate(daysFromLogicalToday: 0)
    let deadline = try store.captureStorageDate(daysFromLogicalToday: #require(parsed.dueDayOffset))
    #expect(parsed.plannedDayOffset == 1 && parsed.listID == studio.id)
    store.captureDraft.chooseDay(today, for: parsed, logicalDay: store.logicalTodayString)
    store.captureDraft.chooseDay(nil, for: parsed, logicalDay: store.logicalTodayString)
    let preview = store.capturePreview(input)
    #expect(
      preview.words.first?.label
        == LorvexDayPhrase.phrase(
          for: today, logicalDay: store.logicalTodayString, position: .leading))
    #expect(store.captureDraft.title == input)
    await store.submitCaptureDraft()
    #expect(store.errorMessage == nil)
    let rows = try await core.listTasks(
      status: "open", listID: nil, priority: nil, text: nil, limit: 10, offset: 0
    ).tasks
    let saved = try #require(rows.first { $0.rawInput == input })
    #expect(saved.title == "Review the outline" && saved.title == preview.title)
    #expect(saved.listID == studio.id && saved.plannedDate == today)
    #expect(saved.dueDate == deadline)
    #expect(saved.plannedTime == 900..<920)
    #expect(saved.tags == ["paper"] && saved.priority == .p1)
    #expect(saved.notes == "Bring a copy")
    #expect(store.captureDraft == MobileCaptureDraft())
  }

  @Test("An explicit Inbox and No Date override Today and a list until the matching words change")
  func correctDestinations() async throws {
    let core = try makeInMemoryCore()
    let studio = try await core.createList(name: "Studio", description: nil)
    let store = MobileStore(core: core)
    await store.refresh()
    let today = try store.captureStorageDate(daysFromLogicalToday: 0)
    let input = "Print tomorrow #Studio"
    let parsed = store.captureParse(input)
    store.captureDraft = MobileCaptureDraft(forToday: today)
    store.captureDraft.title = input
    store.captureDraft.defaultListID = studio.id
    store.captureDraft.chooseDay(nil, for: parsed, logicalDay: store.logicalTodayString)
    store.captureDraft.chooseList(id: nil, name: LorvexListNaming.localizedInboxName, for: parsed)
    #expect(store.capturePreview(input).words.map(\.label) == [LorvexListNaming.localizedInboxName])
    let corrected = try store.captureTaskDraft(line: input, notes: "")
    #expect(corrected.plannedDate == nil && corrected.listID == LorvexListNaming.inboxID)
    let literal = try store.captureTaskDraft(line: input, notes: "", keepOriginalTitle: true)
    #expect(literal.title == input && literal.plannedDate == today && literal.listID == studio.id)
    let edit = "Print today #Studio"
    store.captureDraft.title = edit
    store.captureDraft.corrections.retainMatches(in: store.captureParse(edit))
    let moved = try store.captureTaskDraft(line: edit, notes: "")
    #expect(moved.plannedDate == today && moved.listID == LorvexListNaming.inboxID)
    #expect(store.captureDraft.corrections.day == nil)
    store.captureDraft.title = input + "\nPrint again"
    #expect(store.captureDraft.corrections == .init())
    #expect(try store.captureTaskDraft(line: input, notes: "").listID == studio.id)
  }

  @Test("Changing only the list keeps a recurring schedule and writes the chosen destination")
  func fileRecurringTask() async throws {
    let core = try makeInMemoryCore()
    let studio = try await core.createList(name: "Studio", description: nil)
    let home = try await core.createList(name: "House", description: nil)
    let store = MobileStore(core: core)
    await store.refresh()
    let input = "Water plants every Wednesday 9am #Studio"
    let line = store.captureParse(input)
    try #require(line.listID == studio.id && line.recurrence != nil)
    store.captureDraft.title = input
    store.captureDraft.chooseList(id: home.id, name: home.displayName, for: line)
    store.captureDraft.chooseDay(nil, for: line, logicalDay: store.logicalTodayString)
    let preview = store.capturePreview(input)
    #expect(preview.words.first { $0.id == "list" }?.label == home.displayName)
    #expect(store.captureDraft.corrections.day == nil)
    await store.submitCaptureDraft()
    let rows = try await core.listTasks(
      status: "open", listID: home.id, priority: nil, text: nil, limit: 10, offset: 0
    ).tasks
    let saved = try #require(rows.first { $0.rawInput == input })
    #expect(saved.title == preview.title && saved.listID == home.id)
    #expect(saved.plannedTime == 540..<570)
    // The core persists the implicit interval of one explicitly.
    let weekly = TaskRecurrenceRule(freq: .weekly, interval: 1, byDay: ["WE"])
    #expect(saved.recurrence == weekly)
  }
}
