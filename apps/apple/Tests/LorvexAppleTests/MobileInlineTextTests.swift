import Foundation
import LorvexCore
import Testing

@testable import LorvexMobile

@Suite("Writing a task's title and notes in place")
struct MobileInlineTextTests {
  @Test("leaving the field saves the words once, however the page is left")
  func savesOnce() {
    var field = MobileInlineText("Call the venue")
    #expect(field.finish(allowsEmpty: false) == nil)
    field.text = "Call the venue about parking"
    #expect(field.finish(allowsEmpty: false) == "Call the venue about parking")
    // Focus leaves first, then the page closes before the save returns.
    #expect(field.finish(allowsEmpty: false) == nil)
    field.follow("Call the venue about parking")
    #expect(!field.hasEdit)
    #expect(field.finish(allowsEmpty: false) == nil)
  }

  @Test("a failed save keeps the words, and leaving again tries once more")
  func failedSaveKeepsTheWords() {
    var field = MobileInlineText("Draft")
    field.text = "Final"
    #expect(field.finish(allowsEmpty: true) == "Final")
    field.saveFailed()
    #expect(field.text == "Final")
    #expect(field.finish(allowsEmpty: true) == "Final")
  }

  @Test("a change from elsewhere shows unless the person is writing")
  func followsOtherEdits() {
    var idle = MobileInlineText("Old")
    idle.follow("From the assistant")
    #expect(idle.text == "From the assistant")

    var writing = MobileInlineText("Old")
    writing.text = "Mine"
    writing.follow("From the assistant")
    #expect(writing.text == "Mine")
    #expect(writing.finish(allowsEmpty: true) == "Mine")
  }

  @Test("an emptied title returns, emptied notes are saved, and blank space is no edit")
  func emptyAndBlank() {
    var title = MobileInlineText("Buy stamps")
    title.text = "  \n"
    #expect(title.finish(allowsEmpty: false) == nil)
    #expect(title.text == "Buy stamps")

    var notes = MobileInlineText("Two rolls")
    notes.text = ""
    #expect(notes.finish(allowsEmpty: true) == "")

    var padded = MobileInlineText("Two rolls")
    padded.text = "Two rolls \n"
    #expect(padded.finish(allowsEmpty: true) == nil)
    #expect(padded.text == "Two rolls")
  }

  @Test("Return ends the title anywhere in it, and a pasted break becomes a space")
  func returnAndPaste() {
    #expect(MobileInlineText.paragraph(from: "Buy stamps", to: "Buy stamps\n") == ("Buy stamps", true))
    #expect(MobileInlineText.paragraph(from: "Buy stamps", to: "Buy\n stamps") == ("Buy stamps", true))
    #expect(MobileInlineText.paragraph(from: "Buy", to: "Buy stamps\nand tape") == ("Buy stamps and tape", false))
    #expect(MobileInlineText.paragraph(from: "Buy", to: "Buy s") == ("Buy s", false))
    // A fast hand or a corrected word: letters and Return in one change.
    #expect(MobileInlineText.paragraph(from: "Buy ", to: "Buy stamps\n") == ("Buy stamps", true))
    #expect(MobileInlineText.paragraph(from: "Buy stmaps", to: "Buy stamps\n") == ("Buy stamps", true))
    #expect(MobileInlineText.paragraph(from: "Buy", to: "Buy stamps\nand tape\n") == ("Buy stamps and tape", false))
  }

  @MainActor
  @Test("saving the title leaves a field changed elsewhere meanwhile alone")
  func titleSaveKeepsOtherChanges() async throws {
    let core = try await makeSeededInMemoryCore()
    let created = try await core.createTask(title: "Book the room", notes: "Ask about the projector")
    let store = MobileStore(core: core)
    var draft = store.taskEditDraft(for: created)
    _ = try await core.updateTask(TaskUpdateDraft(id: created.id, notes: "The projector is free"))
    draft.title = "Book the large room"
    #expect(await store.saveTaskEditDraft(draft))
    let saved = try await core.loadTask(id: created.id)
    #expect(saved.title == "Book the large room")
    #expect(saved.notes == "The projector is free")
  }
}
