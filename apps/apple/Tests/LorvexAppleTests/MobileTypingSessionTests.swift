import Testing

@testable import LorvexMobile

@Suite("What a text view with the keyboard shows")
struct MobileTypingSessionTests {
  @Test("An older draft cannot interrupt typing, even after a change from elsewhere")
  func olderDraft() {
    var session = MobileTypingSession()
    let initial = session.takes(revision: 0, focused: false)
    let delayed = session.takes(revision: 0, focused: true)
    let changed = session.takes(revision: 1, focused: true)
    let repeated = session.takes(revision: 1, focused: true)
    let stale = session.takes(revision: 0, focused: true)
    #expect(initial && !delayed && changed && !repeated && !stale)
  }

  @Test("A change from elsewhere can return to earlier words")
  func changeElsewhere() {
    var session = MobileTypingSession()
    var draft = MobileInlineText("Bring")
    let answers = ["Bring the blue folder", "Bring the blue folder", "Bring"].map { newText in
      draft.follow(newText)
      return session.takes(revision: draft.externalRevision, focused: true)
    }
    #expect(answers == [true, false, true])
  }

  @Test("An unfinished local edit keeps the field even after a refresh")
  func dirtyDraft() {
    var draft = MobileInlineText("Bring")
    draft.text = "Bring a pen"
    draft.follow("Bring a pencil")
    #expect(draft.externalRevision == 0)
    #expect(draft.text == "Bring a pen")
  }

  @Test("Typing keeps the incoming words even when the person typed and undid them earlier", arguments: [true, false])
  func typingAfterChange(undid: Bool) {
    var draft = MobileInlineText("Bring")
    var session = MobileTypingSession()
    let incoming = "Bring\nThe room is 204"
    if undid {
      draft.text = incoming
      draft.text = "Bring"
    }
    var shown = draft.text
    draft.follow(incoming)
    if session.takes(revision: draft.externalRevision, focused: true) { shown = draft.text }
    draft.text = shown + "!"
    #expect(draft.finish(allowsEmpty: true) == incoming + "!")
  }
}
