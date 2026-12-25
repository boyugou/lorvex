import Foundation
import Testing

@testable import LorvexApple
@testable import LorvexCore

@Suite("The values in an assistant's edit")
struct AssistantEditFieldsTests {
  private func titles(from before: String, to after: String) -> [String] {
    let versions = [before, after].map {
      UndoAIChangeResult.Subject.memory(MemoryEntry(key: $0, content: "Nine to five.", updatedAt: ""))
    }
    let edit = AssistantEdit(
      id: "change", before: versions[0], after: versions[1], current: versions[1], fields: ["key"], protected: [],
      version: "")
    let fields = AssistantEditFields(edit: edit, timeZone: .gmt)
    return versions.map { fields.text("key", of: $0) }
  }

  @Test("name a memory as its page does")
  func memoryTitle() {
    #expect(titles(from: "routines", to: "work_hours") == ["Routines", "Work hours"])
  }

  @Test("tell two titles apart that would read alike")
  func alikeMemoryTitles() {
    #expect(titles(from: "work-hours", to: "work_hours") == ["work-hours", "work_hours"])
  }
}
