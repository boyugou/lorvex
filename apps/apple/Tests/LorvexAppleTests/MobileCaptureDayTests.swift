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

@MainActor
@Test("A custom default appears in Capture and choosing Inbox still sends the task to Inbox")
func mobileCaptureRespectsDefaultAndExplicitInbox() async throws {
  let core = try makeInMemoryCore()
  let studio = try await core.createList(name: "Studio", description: nil)
  _ = try await core.completeSetup(workingHours: nil, defaultListID: studio.id, timezone: nil)
  let store = MobileStore(core: core, selectedTab: .tasks)
  await store.refresh()
  store.openCaptureFromCurrentScope()
  let title = "Reserve room"
  store.captureDraft.title = title
  func preview() -> String? {
    store.batchPreview(title, draft: store.captureDraft).words.first { $0.id == "list" }?.label
  }
  #expect(preview() == studio.displayName)
  #expect(try store.captureTaskDraft(line: title, notes: "").listID == studio.id)
  store.captureDraft.chooseList(id: nil, name: LorvexListNaming.localizedInboxName, for: store.captureParse(title))
  #expect(preview() == LorvexListNaming.localizedInboxName)
  await store.submitCaptureDraft()
  let open = try await core.listTasks(status: "open", listID: nil, priority: nil, text: nil, limit: 5, offset: 0)
  #expect(open.tasks.first { $0.title == title }?.listID == LorvexListNaming.inboxID)
}

@MainActor
@Test("Making a list in Capture preserves the draft and leaves the previous list open behind it")
func mobileNewListFromCapture() async throws {
  let core = try makeInMemoryCore()
  let work = try await core.createList(name: "Work", description: nil)
  let store = MobileStore(core: core, selectedTab: .tasks)
  await store.refresh()
  store.openListRouteOnCurrentStack(work.id)
  store.openCaptureFromCurrentScope()
  let title = "Sketch tomorrow #Work"
  store.captureDraft.title = title
  store.captureDraft.notes = "Use ink"
  let today = try store.captureStorageDate(daysFromLogicalToday: 0)
  store.captureDraft.chooseDay(today, for: store.captureParse(title), logicalDay: store.logicalTodayString)
  let before = store.captureDraft
  store.listDraft = MobileListDraft(name: "   ")
  let empty = await store.createDraftList(destination: .capture)
  #expect(!empty && store.captureDraft == before)
  store.listDraft = MobileListDraft(name: "Studio")
  let created = await store.createDraftList(destination: .capture)
  try #require(created)
  let studio = try #require(store.lists?.lists.first { $0.name == "Studio" })
  #expect(store.isPresentingCapture && store.captureDraft.title == title)
  #expect(store.tasksRoutePath == [.tasksScope(.list(work.id))])
  #expect(store.capturePreview(title).words.contains { $0.label == studio.displayName })
  let page = try await core.listTasks(status: "open", listID: nil, priority: nil, text: nil, limit: 5, offset: 0)
  #expect(page.tasks.isEmpty)
  await store.submitCaptureDraft()
  let saved = try await core.listTasks(status: "open", listID: studio.id, priority: nil, text: nil, limit: 5, offset: 0)
  let task = try #require(saved.tasks.first)
  #expect(task.title == "Sketch" && task.notes == "Use ink")
  #expect(task.plannedDate == today && task.rawInput == title)
  #expect(store.tasksRoutePath == [.tasksScope(.list(work.id))])
}

@MainActor
@Test("A new list is a batch default and never replaces a list named on another line")
func mobileNewListFromCaptureBatch() async throws {
  let core = try makeInMemoryCore()
  let work = try await core.createList(name: "Work", description: nil)
  let store = MobileStore(core: core)
  await store.refresh()
  store.openCaptureFromCurrentScope()
  store.captureDraft.title = "Sketch\nPrint #Work"
  store.listDraft = MobileListDraft(name: "Studio")
  let created = await store.createDraftList(destination: .capture)
  try #require(created)
  let studio = try #require(store.lists?.lists.first { $0.name == "Studio" })
  await store.submitCaptureDraft()
  let page = try await core.listTasks(status: "open", listID: nil, priority: nil, text: nil, limit: 5, offset: 0)
  #expect(page.tasks.count == 2)
  #expect(page.tasks.first { $0.title == "Sketch" }?.listID == studio.id)
  #expect(page.tasks.first { $0.title == "Print" }?.listID == work.id)
}

extension MobileCaptureDayTests {
  @Test("Correcting just the deadline preserves the typed sentence, work time and notes through storage")
  func correctDeadline() async throws {
    let core = try makeInMemoryCore()
    let store = MobileStore(core: core)
    await store.refresh()
    let input = "Review outline tomorrow 3pm 20 min due tomorrow"
    let parsed = store.captureParse(input)
    try #require(parsed.plannedDayOffset == 1 && parsed.dueDayOffset == 1)
    let planned = try store.captureStorageDate(daysFromLogicalToday: 1)
    let deadline = try store.captureStorageDate(daysFromLogicalToday: 4)
    store.captureDraft = MobileCaptureDraft(title: input, notes: "Notify the team")
    store.captureDraft.chooseDeadline(deadline, for: parsed, logicalDay: store.logicalTodayString)
    let preview = store.capturePreview(input)
    #expect(preview.words.map(\.id) == ["when", "time", "due"])
    #expect(store.captureDraft.title == input)
    await store.submitCaptureDraft()
    #expect(store.errorMessage == nil)
    let rows = try await core.listTasks(status: "open", listID: nil, priority: nil, text: nil, limit: 10, offset: 0)
    let saved = try #require(rows.tasks.first { $0.rawInput == input })
    #expect(saved.title == "Review outline" && saved.title == preview.title)
    #expect(saved.dueDate == deadline && saved.plannedDate == planned)
    #expect(saved.plannedTime == 900..<920 && saved.notes == "Notify the team")
    #expect(store.captureDraft == MobileCaptureDraft())
  }

  @Test("The end of a range can be cleared without clearing its start or restoring a sheet default")
  func deadlineRange() throws {
    let store = MobileStore(core: try makeInMemoryCore(), todayString: { "2026-12-31" })
    let line = "Trip May 3-5"
    let input = store.captureParse(line)
    try #require(input.dueDayOffset != nil && input.plannedDayOffset != nil)
    let chosen = try store.captureStorageDate(daysFromLogicalToday: 1)
    let today = store.logicalTodayString
    store.captureDraft.chooseDeadline(chosen, for: nil, logicalDay: today)
    #expect(store.captureDraft.requiresDiscardConfirmation && !store.captureDraft.canSubmit)
    store.captureDraft.title = line
    store.captureDraft.chooseDay(chosen, for: input, logicalDay: today)
    store.captureDraft.chooseDeadline(nil, for: input, logicalDay: today)
    let corrected = try store.captureTaskDraft(line: line, notes: "")
    #expect(corrected.plannedDate == chosen && corrected.dueDate == nil)
    let literal = try store.captureTaskDraft(line: line, notes: "", keepOriginalTitle: true)
    #expect(literal.title == line && literal.dueDate == chosen && literal.plannedDate == nil)
    let changed = "Trip May 3-6"
    store.captureDraft.corrections.retainMatches(in: store.captureParse(changed))
    #expect(store.captureDraft.corrections == .init())
    #expect(try store.captureTaskDraft(line: changed, notes: "").dueDate != chosen)
  }

  @Test("A pasted batch inherits only missing deadlines and leaves repeat anchors alone")
  func deadlinePerLine() async throws {
    let core = try makeInMemoryCore()
    let store = MobileStore(core: core)
    await store.refresh()
    let chosen = try store.captureStorageDate(daysFromLogicalToday: 10)
    let tomorrow = try store.captureStorageDate(daysFromLogicalToday: 1)
    let repeated = "Standup every Wednesday 9am"
    let anchor = try store.captureStorageDate(
      daysFromLogicalToday: #require(store.captureParse(repeated).resolvedDueDayOffset))
    let explicit = "Write due tomorrow"
    let today = store.logicalTodayString
    store.captureDraft.chooseDeadline(chosen, for: nil, logicalDay: today)
    store.captureDraft.title = [explicit, "Read", repeated].joined(separator: "\n")
    store.captureDraft.asOneTask = true
    store.captureDraft.chooseDeadline(nil, for: store.captureParse(explicit), logicalDay: today)
    #expect(try store.captureTaskDraft(line: explicit, notes: "").dueDate == nil)
    store.captureDraft.asOneTask = false
    let previews = store.captureDraft.parsedTitles.map { store.batchPreview($0, draft: store.captureDraft) }
    let explicitDue = try #require(previews[0].words.first { $0.id == "due" })
    let inheritedDue = try #require(previews[1].words.first { $0.id == "due" })
    #expect(explicitDue.label != inheritedDue.label)
    #expect(previews[2].words.contains { $0.id == "repeats" })
    store.captureDraft.asOneTask = true
    #expect(try store.captureTaskDraft(line: explicit, notes: "").dueDate == nil)
    store.captureDraft.asOneTask = false
    await store.submitCaptureDraft()
    let rows = try await core.listTasks(status: "open", listID: nil, priority: nil, text: nil, limit: 10, offset: 0)
      .tasks
    #expect(rows.first { $0.title == "Write" }?.dueDate == tomorrow)
    let read = try #require(rows.first { $0.title == "Read" })
    #expect(read.dueDate == chosen && read.plannedDate == nil)
    #expect(rows.first { $0.title == "Standup" }?.dueDate == anchor)
  }
}
