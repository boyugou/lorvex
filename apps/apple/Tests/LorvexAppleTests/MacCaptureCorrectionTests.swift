import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

@MainActor
struct MacCaptureCorrectionTests {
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
