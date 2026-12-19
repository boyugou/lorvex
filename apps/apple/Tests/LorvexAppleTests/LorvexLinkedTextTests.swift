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
      "Docs https://example.com/a, mail mailto:team@example.com, call tel:+15550100, file file:///etc/hosts, share smb://host/share"
    )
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

@Test func eventConferenceLinksPreferTheEventURLAndOnlyPromoteMeetingDestinations() {
  var event = CalendarTimelineEvent(
    id: "sample", title: "Example call", source: "eventkit", editable: false,
    startDate: "2026-12-10", startTime: "09:00", endDate: nil, endTime: "10:00",
    allDay: false, location: nil, notes: "Join https://meet.google.com/abc-defg-hij",
    url: "https://example.com/agenda", color: nil, eventType: "default", timezone: "UTC", isRecurring: false)

  #expect(event.conferenceURL?.absoluteString == "https://meet.google.com/abc-defg-hij")
  event.url = "https://us02web.zoom.us/j/123456"
  #expect(event.conferenceURL?.absoluteString == event.url)
  event.notes = "Avoid https://meet.google.com.example.com/abc-defg-hij"
  event.url = "https://zoom.us/support"
  #expect(event.conferenceURL == nil)
}

@Test func taskLinksPreservePlainNotesAndOnlyOpenExplicitWebAddresses() {
  let source = """
    📚 参考（https://example.org/paper?id=3#results） and http://example.org/next.
    file:///tmp/file.txt shortcuts://run-shortcut?name=A ftp://example.net a@example.org
    https://name:secret@example.com/private
    """
  let marked = LorvexLinkedText.webAttributed(source)
  #expect(String(marked.characters) == source)
  #expect(
    marked.runs.compactMap { $0.link?.absoluteString } == [
      "https://example.org/paper?id=3#results", "http://example.org/next",
    ])
}
