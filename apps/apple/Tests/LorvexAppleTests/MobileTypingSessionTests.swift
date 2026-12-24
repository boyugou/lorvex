import Testing

@testable import LorvexMobile

@Suite("What a text view with the keyboard shows")
struct MobileTypingSessionTests {
  @Test("An older draft is not shown again")
  func olderDraft() {
    var session = MobileTypingSession(showing: "Bring")
    session.typed("Bring ")
    session.typed("Bring t")
    for older in ["Bring", "Bring ", "Bring t"] {
      let takes = session.takes(older)
      #expect(!takes)
    }
  }

  @Test("A change made elsewhere is shown, also when it goes back to earlier words")
  func changeElsewhere() {
    var session = MobileTypingSession(showing: "Bring")
    let answers = ["Bring the blue folder", "Bring the blue folder", "Bring"].map { session.takes($0) }
    #expect(answers == [true, false, true])
  }

  /// The assistant adds a line after the person opened the notes and before they typed.
  @Test("Typing after a change made elsewhere keeps the change")
  func typingAfterChange() {
    var draft = MobileInlineText("Bring")
    var session = MobileTypingSession(showing: draft.text)
    var shown = draft.text
    draft.follow("Bring\nThe room is 204")
    if session.takes(draft.text) { shown = draft.text }
    shown += "!"
    session.typed(shown)
    draft.text = shown
    #expect(draft.finish(allowsEmpty: true) == "Bring\nThe room is 204!")
  }
}
