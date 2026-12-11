import Foundation
import LorvexCore
import Testing

/// Links in provider notes become links and nothing else about the text changes.
struct LorvexLinkedTextTests {
  private func links(in text: AttributedString) -> [(String, URL)] {
    text.runs.compactMap { run in
      run.link.map { (String(text[run.range].characters), $0) }
    }
  }

  @Test("A meeting link inside an invitation is a link, and the text around it is unchanged")
  func meetingLink() {
    let notes = """
      Join with Google Meet: https://meet.google.com/abc-defg-hij
      Or dial: +1 555-0100 PIN: 123 456 789#
      -::~:~::~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~::~:~::-
      """
    let attributed = LorvexLinkedText.attributed(notes)
    #expect(String(attributed.characters) == notes)
    let found = links(in: attributed)
    #expect(found.count == 1)
    #expect(found.first?.0 == "https://meet.google.com/abc-defg-hij")
    #expect(found.first?.1 == URL(string: "https://meet.google.com/abc-defg-hij"))
  }

  @Test("Web, mail, and phone links are links, and other schemes are not")
  func schemes() {
    let attributed = LorvexLinkedText.attributed(
      "Docs https://example.com/a, mail mailto:team@example.com, call tel:+15550100, file file:///etc/hosts, share smb://host/share")
    let schemes = links(in: attributed).compactMap { $0.1.scheme }
    #expect(schemes == ["https", "mailto", "tel"])
  }

  @Test("Text with no link, and empty text, come back as they were")
  func noLinks() {
    #expect(links(in: LorvexLinkedText.attributed("Bring the printed agenda.")).isEmpty)
    #expect(String(LorvexLinkedText.attributed("").characters).isEmpty)
    let accented = "Café à 9h — 会议 https://example.com/日本語"
    #expect(String(LorvexLinkedText.attributed(accented).characters) == accented)
    #expect(links(in: LorvexLinkedText.attributed(accented)).count == 1)
  }
}
