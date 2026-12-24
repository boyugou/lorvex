import Foundation
import Testing

@testable import LorvexApple

@Suite("The excerpt of a long text in an assistant's edit")
struct AssistantEditExcerptTests {
  private func excerpts(_ versions: [String]) -> [String] {
    versions.map { AssistantEditExcerpt.excerpt($0, among: versions) }
  }

  @Test("shows short texts whole")
  func shortTexts() {
    #expect(excerpts(["Bring forms", "Bring the forms"]) == ["Bring forms", "Bring the forms"])
  }

  @Test("emphasizes the edited occurrence and keeps words and emoji whole")
  func localChange() {
    func marked(_ text: String, _ other: String) -> String? {
      AssistantEditExcerpt.change(in: text, comparedWith: other).map { String(text[$0]) }
    }
    let morning = "Prefers mornings.\nPrefers mornings."
    let evening = "Prefers mornings.\nPrefers evenings."
    #expect(marked(morning, evening) == "mornings")
    #expect(marked(evening, morning) == "evenings")
    #expect(marked("Bring the forms", "Bring forms") == "the")
    #expect(marked("Bring forms", "Bring the forms") == nil)
    #expect(marked("出发 🇨🇦", "出发 🇨🇳") == "🇨🇦")
    #expect(marked("Keep this", "Keep this") == nil)
    #expect(marked("A rewrite", "") == nil)
  }

  @Test("starts at the line before an added one")
  func addedLine() {
    let notes = String(repeating: "An earlier line of the notes.\n", count: 60) + "Call Sam about the lease"
    #expect(
      excerpts([notes, notes + "\nSam agreed"])
        == [
          "…An earlier line of the notes.\nCall Sam about the lease",
          "…An earlier line of the notes.\nCall Sam about the lease\nSam agreed",
        ])
  }

  @Test("shows a change in the middle with the words around it")
  func changeInTheMiddle() {
    let start = String(repeating: "before ", count: 200)
    let end = String(repeating: " after", count: 200)
    let found = excerpts([start + "Monday" + end, start + "Friday" + end])
    #expect(found.map(\.count).allSatisfy { $0 < 140 })
    #expect(found[0].hasPrefix("…before ") && found[0].contains("before Monday after") && found[0].hasSuffix("…"))
    #expect(found[1].contains("before Friday after"))
  }

  @Test("leaves a dangling line number out of the context after an edit")
  func endsWithWholeLine() {
    let before = (1...40).map { "\($0). Prefers mornings for deep work." }.joined(separator: "\n")
    let after = before.replacingOccurrences(of: "20. Prefers mornings", with: "20. Prefers evenings")
    for passage in excerpts([before, after]) {
      #expect(passage.hasSuffix("21. Prefers mornings for deep work.…"))
    }
  }

  @Test("cuts a long text that was written over, by whole characters")
  func writtenOver() {
    let notes = String(repeating: "条👩‍👩‍👧", count: 20_000)
    let found = excerpts([notes, "Read it", "条👩‍👩‍👦"])
    #expect(found[0] == String(notes.prefix(AssistantEditExcerpt.maxCharacters)) + "…")
    #expect(found[1] == "Read it")
    #expect(found[2] == "条👩‍👩‍👦")
  }
}
