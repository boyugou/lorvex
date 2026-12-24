import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

@MainActor
struct MacCaptureCorrectionTests {
  @Test(
    "An ordinary title can be planned and filed before Return. A clock respects the date and the next title starts clean"
  )
  func plainTitle() async throws {
    let core = try makeInMemoryCore()
    let studio = try await core.createList(name: "Studio", description: nil)
    let store = AppStore(core: core)
    await store.refresh()
    let model = QuickCaptureModel(store: store, confirmationHold: .milliseconds(1))
    model.text = "Call the caterer"
    let reading = store.captureReading(model.text, corrections: model.corrections)
    #expect(!reading.hasDetails && reading.canChooseDay && reading.day == nil)
    #expect(reading.lists.contains { $0.id == studio.id })
    let chosen = try store.storageDate(daysFromLogicalToday: 4)
    model.corrections.chooseDay(chosen, for: reading.original, logicalDay: reading.logicalDay)
    model.corrections.chooseList(id: studio.id, name: studio.displayName, for: reading.original)
    model.text += " 3pm"
    model.corrections.retainMatches(in: store.captureParse(model.text))
    let ready = store.captureReading(model.text, corrections: model.corrections)
    #expect(ready.day == chosen && ready.listTitle == studio.displayName)
    let write = try #require(model.submit())
    #expect(model.corrections == .init())
    model.text = "Review menu"
    let next = try #require(model.submit())
    await write.value
    await next.value
    let tasks = try await core.listTasks(
      status: "open", listID: nil, priority: nil, text: nil, limit: 10, offset: 0
    ).tasks
    let task = try #require(tasks.first { $0.title == "Call the caterer" })
    #expect(task.plannedDate == chosen && task.listID == studio.id && task.plannedTime == 900..<930)
    let second = try #require(tasks.first { $0.title == "Review menu" })
    #expect(second.plannedDate == nil && second.listID != studio.id)
  }

  @Test("The default list matches an unqualified write, including after a reorder")
  func configuredDefault() async throws {
    let core = try makeInMemoryCore()
    let studio = try await core.createList(name: "Studio", description: nil)
    _ = try await core.setPreference(key: "default_list_id", value: studio.id)
    let store = AppStore(core: core)
    await store.refresh()
    let reading = store.captureReading("Print", corrections: .init())
    #expect(reading.listTitle == studio.displayName)
    #expect(reading.selectedListID == studio.id)
    let reordered = try await core.reorderLists(orderedIDs: reading.lists.map(\.id).reversed())
    #expect(reordered.defaultListID == studio.id)
    let receipt = try await store.commitCapture("Print")?.get()
    #expect(receipt?.listName == reading.listTitle)
  }

  @Test("Today can be cleared without typing a phrase, and a scoped list can be overridden")
  func scope() async throws {
    let core = try makeInMemoryCore()
    let studio = try await core.createList(name: "Studio", description: nil)
    let store = AppStore(core: core)
    await store.refresh()
    let draft = store.inlineDraft(for: .today)
    draft.receiptLifetime = nil
    draft.title = "Order samples"
    let initial = store.captureReading(draft.title, corrections: draft.corrections, destination: draft.destination)
    #expect(initial.day == (try store.storageDate(daysFromLogicalToday: 0)))
    draft.corrections.chooseDay(nil, for: initial.original, logicalDay: initial.logicalDay)
    #expect(store.captureReading(draft.title, corrections: draft.corrections, destination: .today).day == nil)
    let line = try #require(draft.takeForSubmission())
    #expect(await store.createInlineTask(line.text, destination: .today, corrections: line.corrections))
    let receipt = try #require(draft.receipt)
    #expect(receipt.task.plannedDate == nil)
    let list = store.inlineDraft(for: .list(studio.id))
    list.receiptLifetime = nil
    list.title = "Read tomorrow"
    let scoped = store.captureReading(
      list.title, corrections: list.corrections, destination: list.destination, keepOriginalTitle: true)
    #expect(scoped.listTitle == studio.displayName && scoped.day == nil)
    list.corrections.chooseList(id: nil, name: LorvexListNaming.localizedInboxName, for: scoped.original)
    list.keepsOriginalTitle = true
    let literal = try #require(list.takeForSubmission())
    #expect(
      await store.createInlineTask(
        literal.text, destination: list.destination, keepOriginalTitle: literal.keepOriginal,
        corrections: literal.corrections))
    let saved = try #require(list.receipt).task
    #expect(saved.plannedDate == nil && saved.title == "Read tomorrow")
    #expect(saved.listID == LorvexListNaming.inboxID)
  }

  @Test("A written day takes precedence. Removing it restores the chosen date and repeats use their own schedule")
  func typedPlan() async throws {
    let store = AppStore(core: try makeInMemoryCore())
    await store.refresh()
    let draft = InlineCaptureDraft()
    draft.title = "Read"
    let chosen = try store.storageDate(daysFromLogicalToday: 5)
    draft.corrections.chooseDay(chosen, for: store.captureParse(draft.title), logicalDay: store.logicalTodayDateString)
    func edit(_ title: String) -> QuickAddReading {
      draft.title = title
      draft.corrections.retainMatches(in: store.captureParse(title))
      return store.captureReading(title, corrections: draft.corrections)
    }
    #expect(edit("Read tomorrow").day == (try store.storageDate(daysFromLogicalToday: 1)))
    let weekly = edit("Read every Wednesday")
    #expect(weekly.day == nil && !weekly.canChooseDay)
    #expect(edit("Read").day == chosen)
    _ = edit("   ")
    #expect(edit("New task").day == nil)
  }

  @Test("The floating panel corrects one day and keeps the clock, deadline, list and source through Return")
  func correctedDay() async throws {
    let core = try makeInMemoryCore()
    let studio = try await core.createList(name: "Studio", description: nil)
    let store = AppStore(core: core)
    await store.refresh()
    let model = QuickCaptureModel(store: store, confirmationHold: .milliseconds(1))
    model.text = "Review tomorrow 3pm 20 min by Friday #Studio"
    let line = store.captureParse(model.text)
    let deadline = try store.storageDate(daysFromLogicalToday: #require(line.dueDayOffset))
    let today = try store.storageDate(daysFromLogicalToday: 0)
    model.corrections.chooseDay(today, for: line, logicalDay: store.logicalTodayDateString)
    model.text += " urgent #paper"
    let source = model.text
    let preview = model.preview()
    #expect(
      preview.words.first?.label
        == LorvexDayPhrase.phrase(
          for: today, logicalDay: store.logicalTodayDateString, position: .leading))
    let first = try #require(model.submit())
    #expect(model.corrections == .init())
    model.text = "Print tomorrow"
    let second = try #require(model.submit())
    await first.value
    await second.value
    let rows = try await core.listTasks(
      status: "open", listID: nil, priority: nil, text: nil, limit: 10, offset: 0
    ).tasks
    let task = try #require(rows.first { $0.rawInput == source })
    #expect(task.title == preview.title && task.title == "Review")
    #expect(task.plannedDate == today && task.dueDate == deadline)
    #expect(task.listID == studio.id && task.plannedTime == 900..<920)
    #expect(task.tags == ["paper"] && task.priority == .p1)
    let other = try #require(rows.first { $0.title == "Print" })
    #expect(other.plannedDate == (try store.storageDate(daysFromLogicalToday: 1)))
  }

  @Test("No Date overrides Today, Inbox overrides a named list, and a failed line gets both edits back")
  func recoverAndRetry() async throws {
    let core = StubCoreService(preview: try await makeSeededInMemoryCore())
    let store = AppStore(core: core)
    await store.refresh()
    let list = try #require(store.orderedLists.first { !$0.isInbox })
    let hash = list.name.filter { $0.isLetter || $0.isNumber }
    let draft = store.inlineDraft(for: .today)
    draft.title = "Book tomorrow #\(hash)"
    let text = draft.title
    let original = store.captureParse(text)
    try #require(original.listID == list.id)
    draft.corrections.chooseDay(nil, for: original, logicalDay: store.logicalTodayDateString)
    draft.corrections.chooseList(id: nil, name: LorvexListNaming.localizedInboxName, for: original)
    let edits = draft.corrections
    let create: @MainActor (InlineCaptureDraft.Line) async -> Bool = { line in
      await store.createInlineTask(
        line.text, destination: .today,
        keepOriginalTitle: line.keepOriginal, corrections: line.corrections)
    }
    core.createTaskError = .validation(field: "title", message: "Temporary failure")
    let first = try #require(draft.submit(using: create))
    draft.title = "Next line"
    await first.value
    #expect(draft.corrections == .init())
    draft.resume(try #require(draft.unsent.first))
    #expect(draft.title == text && draft.corrections == edits)
    let reading = store.captureReading(draft.title, corrections: draft.corrections)
    #expect(reading.day == nil && reading.canChooseDay)
    #expect(reading.preview.words.map(\.label) == [LorvexListNaming.localizedInboxName])
    core.createTaskError = nil
    draft.receiptLifetime = nil
    let retry = try #require(draft.submit(using: create))
    await retry.value
    let receipt = try #require(draft.receipt)
    #expect(receipt.task.plannedDate == nil && receipt.task.rawInput == text)
    #expect(receipt.listName == LorvexListNaming.localizedInboxName)
  }

  @Test("Reselecting a value, changing the words and cancelling undo the appropriate corrections")
  func reset() async throws {
    let store = AppStore(core: try makeInMemoryCore())
    await store.refresh()
    let model = QuickCaptureModel(store: store)
    model.text = "Print tomorrow"
    let original = store.captureParse(model.text)
    let logicalDay = store.logicalTodayDateString
    model.corrections.chooseDay(nil, for: original, logicalDay: logicalDay)
    let cleared = store.captureReading(model.text, corrections: model.corrections)
    #expect(cleared.hasDetails && cleared.day == nil && cleared.canChooseDay)
    let tomorrow = try store.storageDate(daysFromLogicalToday: 1)
    model.corrections.chooseDay(tomorrow, for: original, logicalDay: logicalDay)
    #expect(model.corrections == .init())
    model.corrections.chooseDay(nil, for: original, logicalDay: logicalDay)
    let changed = store.captureReading("Print today", corrections: model.corrections)
    #expect(changed.day == (try store.storageDate(daysFromLogicalToday: 0)))
    #expect(!store.captureReading("Print every Wednesday 9am", corrections: model.corrections).canChooseDay)
    model.cancel()
    #expect(model.corrections == .init())
  }
}
