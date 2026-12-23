import AppKit
import SwiftUI
import Testing

@testable import LorvexApple
@testable import LorvexCore

/// The event sheet and the event preview are laid out in a real, offscreen
/// window and measured.
@Suite(.serialized)
@MainActor
struct CalendarEventEditorLayoutTests {
  @Test("a one-off event's fields, with the calendar picker, fit the New Event sheet without scrolling")
  func newEventFitsWithoutScrolling() async throws {
    let access = FakeEventKitAccess()
    await access.setWritableCalendars([
      EventKitCalendarDescriptor(id: "work", title: "Work", sourceTitle: "iCloud", colorHex: "#00FF00")
    ])
    let store = AppStore(
      core: try await makeSeededInMemoryCore(),
      eventKitCoordinator: EventKitCoordinator(
        access: access, provider: FakeEventKitProvider(), loadAccessMode: { .busyOnly },
        loadCalendarFilter: { .all }, isEnabled: { true }))
    let draft = store.newCalendarEventDraft()
    #expect(!draft.timing.allDay && draft.timing.hasEndTime && draft.recurrence == nil)

    let once = try await Hosted(CalendarEventSheet(store: store, draft: draft, dismiss: {}))
    #expect(once.size.height == CalendarEventSheet.height)
    #expect(try once.formOverflow() <= 0)

    // The same measurement sees a form that does scroll.
    draft.recurrence = CalendarEventRepeatField.ruleFor(
      frequency: .weekly, from: nil, referenceTiming: draft.recurrenceTiming, replacingCustomPattern: false)
    draft.notes = Array(repeating: "Bring the signed forms.", count: 20).joined(separator: "\n")
    let long = try await Hosted(CalendarEventSheet(store: store, draft: draft, dismiss: {}))
    #expect(try long.formOverflow() > 0)
  }

  @Test("the event preview is as tall as its facts, up to a cap")
  func previewHeightIsCapped() async throws {
    let brief = try await Hosted(preview(notes: nil))
    let long = try await Hosted(
      preview(notes: Array(repeating: "Bring the signed forms.", count: 80).joined(separator: "\n")))
    let longer = try await Hosted(
      preview(notes: Array(repeating: "Bring the signed forms.", count: 160).joined(separator: "\n")))
    #expect(brief.size.height < long.size.height)
    #expect(long.size.height == longer.size.height)
    #expect(long.size.height < 520)
  }

  @Test("every control keeps its own accessibility identifier inside the panels that hold it")
  func controlsKeepTheirIdentifiers() async throws {
    // SwiftUI builds its accessibility tree only while an assistive app asks
    // for it, which this attribute stands in for.
    setEnhancedAccessibility(true)
    defer { setEnhancedAccessibility(false) }

    let inspector = try await Hosted(
      CalendarEventInspector(
        event: event(url: "https://zoom.us/j/123"), actions: .manage(edit: {}, requestDelete: {}), close: {}
      )
      .frame(height: 500))
    let shown = inspector.accessibilityIdentifiers
    for name in ["title", "close", "edit", "more"] {
      #expect(shown.contains("calendar.event.inspector.\(name)"), "\(name) in \(shown.sorted())")
    }
    #expect(shown.contains("calendar.event.joinMeeting"))

    let readOnly = try await Hosted(
      CalendarEventInspector(
        event: event(editable: false), actions: .manage(edit: {}, requestDelete: {}), close: {}
      )
      .frame(height: 500))
    #expect(!readOnly.accessibilityIdentifiers.contains("calendar.event.inspector.edit"))

    let store = AppStore(core: try await makeSeededInMemoryCore())
    let sheet = try await Hosted(
      CalendarEventSheet(store: store, draft: store.newCalendarEventDraft(), dismiss: {}))
    let fields = sheet.accessibilityIdentifiers
    for name in ["title", "location", "allDay", "startDate", "endDate", "repeat", "notes", "cancel", "confirm"] {
      #expect(fields.contains("createCalendarEvent.\(name)"), "\(name) in \(fields.sorted())")
    }
  }

  private func setEnhancedAccessibility(_ isOn: Bool) {
    NSApplication.shared.perform(
      NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: isOn, with: "AXEnhancedUserInterface")
  }

  private func preview(notes: String?) -> some View {
    CalendarEventInspector(
      event: event(notes: notes), actions: .preview(openCalendar: { _ in }), close: {}, fixedWidth: 340)
  }

  private func event(editable: Bool = true, notes: String? = nil, url: String? = nil) -> CalendarTimelineEvent {
    CalendarTimelineEvent(
      id: "event", title: "Team sync", source: "canonical", editable: editable, startDate: "2026-10-05",
      startTime: "09:00", endDate: nil, endTime: "09:30", allDay: false, location: "Room 2", notes: notes,
      url: url, color: nil, eventType: "event", timezone: nil, isRecurring: false)
  }
}

/// `view` at its own size in a window that is never shown.
@MainActor
private final class Hosted {
  let window: NSWindow
  let hosting: NSView
  var size: CGSize { hosting.fittingSize }

  init(_ view: some View) async throws {
    let hosting = NSHostingView(rootView: view)
    self.hosting = hosting
    window = NSWindow(
      contentRect: NSRect(origin: CGPoint(x: -20_000, y: -20_000), size: hosting.fittingSize),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = hosting
    for _ in 0..<5 {
      hosting.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(100))
    }
    window.setContentSize(hosting.fittingSize)
    hosting.layoutSubtreeIfNeeded()
  }

  var accessibilityIdentifiers: Set<String> {
    func value(_ key: String, of element: NSObject) -> Any? {
      element.responds(to: NSSelectorFromString(key)) ? element.value(forKey: key) : nil
    }
    func identifiers(in element: Any, depth: Int) -> [String] {
      guard depth < 60, let element = element as? NSObject else { return [] }
      let children = value("accessibilityChildren", of: element) as? [Any] ?? []
      return [value("accessibilityIdentifier", of: element) as? String].compactMap(\.self)
        + children.flatMap { identifiers(in: $0, depth: depth + 1) }
    }
    return Set(identifiers(in: hosting, depth: 0))
  }

  /// How much taller the sheet's form is than the space it is shown in.
  func formOverflow() throws -> CGFloat {
    func scrollViews(in view: NSView) -> [NSScrollView] {
      view.subviews.flatMap { [$0 as? NSScrollView].compactMap(\.self) + scrollViews(in: $0) }
    }
    let form = try #require(scrollViews(in: hosting).max { $0.frame.height < $1.frame.height })
    let content = try #require(form.documentView).frame.height
    return content - (form.contentView.bounds.height - form.contentInsets.top - form.contentInsets.bottom)
  }
}
