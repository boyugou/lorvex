#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import LorvexApple

@MainActor
private final class ToolbarFixture: ObservableObject {
  @Published var date = Date(timeIntervalSince1970: 1_800_000_000)
  @Published var mode = CalendarPresentationMode.week
  @Published var showsRail = false
  var steps: [Int] = []
}

private struct ToolbarHost: View {
  @ObservedObject var fixture: ToolbarFixture

  var body: some View {
    Color(nsColor: .windowBackgroundColor)
      .toolbar {
        CalendarWorkspaceToolbar(
          anchorDate: $fixture.date, mode: $fixture.mode, showsPlanRail: $fixture.showsRail,
          weekRangeTitle: "Nov 29 – Dec 5", monthRangeTitle: "December 2026", isViewingCurrent: true,
          step: { fixture.steps.append($0) }, jumpToCurrent: {}, createEvent: {})
      }
  }
}

/// Sends clicks directly to an isolated window. No desktop mouse events, live store, or iCloud account.
@MainActor
struct CalendarToolbarInteractionTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_TEST_CALENDAR_TOOLBAR"] == "1"))
  func calendarControlsOperateFromTheWindowToolbar() async throws {
    let fixture = ToolbarFixture()
    let content = NSHostingView(rootView: ToolbarHost(fixture: fixture).environment(\.layoutDirection, .leftToRight))
    content.sceneBridgingOptions = [.toolbars]
    let window = NSWindow(
      contentRect: NSRect(x: -20000, y: -20000, width: 1060, height: 320),
      styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.titleVisibility = .hidden
    window.toolbarStyle = .unified
    window.contentView = content
    window.orderBack(nil)
    defer { window.close() }
    try await Task.sleep(for: .milliseconds(900))

    func click(_ view: NSView, at fraction: CGFloat = 0.5) async throws {
      let point = view.convert(NSPoint(x: view.bounds.width * fraction, y: view.bounds.midY), to: nil)
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(NSEvent.mouseEvent(
          with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
        window.sendEvent(event)
      }
      try await Task.sleep(for: .milliseconds(200))
    }

    let toolbar = try #require(window.toolbar)
    let modeControl = try #require(toolbar.items.first { $0.itemIdentifier.rawValue == "calendar.viewmode" }?.view)
    try await click(modeControl, at: 0.14)
    #expect(fixture.mode == .day)
    let rightArrow = String(KeyEquivalent.rightArrow.character)
    let key = try #require(NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [.function, .numericPad],
      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
      context: nil, characters: rightArrow, charactersIgnoringModifiers: rightArrow, isARepeat: false, keyCode: 124))
    // Give this background window the same first responder that Tab reaches.
    let focusTarget = ([modeControl] + modeControl.subviews).first(where: \.acceptsFirstResponder)
    let responder = try #require(focusTarget)
    #expect(window.makeFirstResponder(responder))
    window.sendEvent(key)
    try await Task.sleep(for: .milliseconds(200))
    #expect(fixture.mode == .week)
    try await click(modeControl, at: 0.83)
    #expect(fixture.mode == .month)

    let next = String(localized: "calendar.nav.next_month", defaultValue: "Next month", table: "Localizable", bundle: LorvexL10n.bundle)
    let previous = String(localized: "calendar.nav.previous_month", defaultValue: "Previous month", table: "Localizable", bundle: LorvexL10n.bundle)
    try await click(try #require(toolbar.items.first { $0.label == next }?.view))
    try await click(try #require(toolbar.items.first { $0.label == previous }?.view))
    #expect(fixture.steps == [1, -1])

    let rail = try #require(toolbar.items.first { $0.label == CalendarPlanRailCopy.title }?.view)
    try await click(rail)
    #expect(fixture.showsRail)
    try await click(rail)
    #expect(!fixture.showsRail)

    let dateItem = try #require(toolbar.items.drop(while: { $0.label != previous }).dropFirst().first?.view)
    let visible = Set(NSApp.windows.filter(\.isVisible).map(\.windowNumber))
    try await click(dateItem)
    #expect(NSApp.windows.contains { $0.isVisible && !visible.contains($0.windowNumber) })
  }
}
#endif
