import LorvexCore
import Testing

/// How a list of calendars is told apart in a picker: grouped under the source
/// that keeps each, and titled with the source where two share a title.
struct EventKitCalendarDescriptorTests {
  private func calendar(_ id: String, _ title: String, source: String?) -> EventKitCalendarDescriptor {
    EventKitCalendarDescriptor(id: id, title: title, sourceTitle: source)
  }

  @Test("Calendars group under their source in the order each source first appears")
  func groupsBySource() {
    let calendars = [
      calendar("a", "Calendar", source: "iCloud"),
      calendar("b", "Work", source: "Exchange"),
      calendar("c", "Calendar", source: "Exchange"),
      calendar("d", "Local", source: nil),
      calendar("e", "Home", source: ""),
    ]
    let groups = calendars.groupedBySource()
    #expect(groups.map(\.source) == ["iCloud", "Exchange", nil])
    #expect(groups.map { $0.calendars.map(\.id) } == [["a"], ["b", "c"], ["d", "e"]])
  }

  @Test("A title shared by two calendars carries its source")
  func titlesSharedAcrossSources() {
    let calendars = [
      calendar("a", "Calendar", source: "iCloud"),
      calendar("b", "Calendar", source: "Exchange"),
      calendar("c", "Birthdays", source: "iCloud"),
      calendar("d", "Calendar", source: nil),
    ]
    #expect(calendars.displayTitle(of: calendars[0]) == "Calendar · iCloud")
    #expect(calendars.displayTitle(of: calendars[1]) == "Calendar · Exchange")
    // A unique title stands alone, and a shared one with no source cannot gain one.
    #expect(calendars.displayTitle(of: calendars[2]) == "Birthdays")
    #expect(calendars.displayTitle(of: calendars[3]) == "Calendar")
  }
}
