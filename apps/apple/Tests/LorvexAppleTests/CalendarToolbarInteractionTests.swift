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
    @Published var rangeTitle = "Nov 29 – Dec 5"
    @Published var isViewingCurrent = false
    let layout = WorkspaceToolbarLayout(workspace: .calendar)
    var steps: [Int] = []
    var currentJumps = 0
  }

  private struct ToolbarHost: View {
    @ObservedObject var fixture: ToolbarFixture

    var body: some View {
      Color(nsColor: .windowBackgroundColor)
        .toolbar {
          CalendarWorkspaceToolbar(
            anchorDate: $fixture.date, mode: $fixture.mode, showsPlanRail: $fixture.showsRail,
            rangeTitle: fixture.rangeTitle, isViewingCurrent: fixture.isViewingCurrent,
            step: { fixture.steps.append($0) },
            jumpToCurrent: { fixture.currentJumps += 1 }, createEvent: {}, toolbarLayout: fixture.layout)
        }
    }
  }

  /// Sends clicks directly to an isolated window. No desktop mouse events, live store, or iCloud account.
  @MainActor
  struct CalendarToolbarInteractionTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LORVEX_TEST_CALENDAR_TOOLBAR"] == "1"))
    func calendarControlsOperateFromTheWindowToolbar() async throws {
      let fixture = ToolbarFixture()
      fixture.layout.navigationWidth = 400
      let content = NSHostingView(rootView: ToolbarHost(fixture: fixture).environment(\.layoutDirection, .leftToRight))
      content.sceneBridgingOptions = [.toolbars]
      let window = NSWindow(
        contentRect: NSRect(x: -20000, y: -20000, width: 1180, height: 320),
        styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.titleVisibility = .hidden
      window.appearance = NSAppearance(named: .aqua)
      window.toolbarStyle = .unified
      window.contentView = content
      window.orderBack(nil)
      defer { window.close() }
      try await Task.sleep(for: .milliseconds(900))

      func click(_ view: NSView, at fraction: CGFloat = 0.5) async throws {
        try await clickWindow(at: view.convert(NSPoint(x: view.bounds.width * fraction, y: view.bounds.midY), to: nil))
      }

      func clickWindow(at point: NSPoint) async throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
          let event = try #require(
            NSEvent.mouseEvent(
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
      let key = try #require(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: [.function, .numericPad],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
          context: nil, characters: rightArrow, charactersIgnoringModifiers: rightArrow, isARepeat: false, keyCode: 124)
      )
      // Give this background window the same first responder that Tab reaches.
      let focusTarget = ([modeControl] + modeControl.subviews).first(where: \.acceptsFirstResponder)
      let responder = try #require(focusTarget)
      #expect(window.makeFirstResponder(responder))
      window.sendEvent(key)
      try await Task.sleep(for: .milliseconds(200))
      #expect(fixture.mode == .week)
      try await click(modeControl, at: 0.83)
      #expect(fixture.mode == .month)
      fixture.mode = .week
      try await Task.sleep(for: .milliseconds(250))

      let navigation = try #require(
        toolbar.visibleItems?.first {
          $0.itemIdentifier.rawValue == "calendar.periodNavigation"
        }?.view)
      let initialFrame = navigation.convert(navigation.bounds, to: nil)
      let previous = NSPoint(x: initialFrame.minX + 14, y: initialFrame.midY)
      let next = NSPoint(x: initialFrame.minX + 44, y: initialFrame.midY)
      let current = NSPoint(x: initialFrame.minX + 108, y: initialFrame.midY)

      let ranges = ["Dec 13–19", "Dec 27, 2026 – Jan 2, 2027", "27. Dezember 2026 bis 2. Januar 2027"]
      for (index, title) in ranges.enumerated() {
        fixture.rangeTitle = title
        try await Task.sleep(for: .milliseconds(250))
        #expect(navigation.convert(navigation.bounds, to: nil) == initialFrame)
        try capture(window, name: "wide-\(index)")
        try await clickWindow(at: previous)
        try await clickWindow(at: next)
        try await clickWindow(at: current)
      }
      #expect(fixture.steps == [-1, 1, -1, 1, -1, 1])
      #expect(fixture.currentJumps == 3)

      fixture.isViewingCurrent = true
      try await Task.sleep(for: .milliseconds(250))
      #expect(navigation.convert(navigation.bounds, to: nil) == initialFrame)
      try await clickWindow(at: current)
      #expect(fixture.currentJumps == 3)
      try await clickWindow(at: next)
      #expect(fixture.steps.last == 1)

      let rail = try #require(toolbar.items.first { $0.label == CalendarPlanRailCopy.title }?.view)
      try await click(rail)
      #expect(fixture.showsRail)
      try await click(rail)
      #expect(!fixture.showsRail)

      let visible = Set(NSApp.windows.filter(\.isVisible).map(\.windowNumber))
      try await clickWindow(at: NSPoint(x: initialFrame.minX + 192, y: initialFrame.midY))
      #expect(NSApp.windows.contains { $0.isVisible && !visible.contains($0.windowNumber) })
      window.sendEvent(
        try #require(
          NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
            charactersIgnoringModifiers: "\u{1b}",
            isARepeat: false, keyCode: 53)))

      fixture.isViewingCurrent = false
      fixture.layout.navigationWidth = 148
      try await Task.sleep(for: .milliseconds(400))
      let compactFrame = navigation.convert(navigation.bounds, to: nil)
      #expect(compactFrame.width < initialFrame.width)
      try capture(window, name: "compact")
      let compactJump = NSPoint(x: compactFrame.minX + 77, y: compactFrame.midY)
      try await clickWindow(at: compactJump)
      #expect(fixture.currentJumps == 4)
    }

    private func capture(_ window: NSWindow, name: String) throws {
      guard let directory = ProcessInfo.processInfo.environment["LORVEX_TEST_TOOLBAR_CAPTURE_DIR"] else { return }
      let chrome = try #require(window.contentView?.superview)
      let bounds = chrome.bounds
      let band = NSRect(
        x: bounds.minX, y: chrome.isFlipped ? bounds.minY : bounds.maxY - 52,
        width: bounds.width, height: 52)
      let image = try #require(chrome.bitmapImageRepForCachingDisplay(in: band))
      chrome.cacheDisplay(in: band, to: image)
      let png = try #require(image.representation(using: .png, properties: [:]))
      try png.write(to: URL(fileURLWithPath: directory, isDirectory: true).appendingPathComponent(name + ".png"))
    }
  }
#endif
