import AppKit
import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

/// The dynamic window-width floor, tested against a real (never-shown)
/// NSWindow. These pin the behavior end to end at the AppKit level —
/// deliberately not through SwiftUI, whose resizability plumbing does not
/// re-clamp open windows when the content minimum changes.
@MainActor
private func makeWindow(width: CGFloat) -> NSWindow {
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: width, height: 600),
    styleMask: [.titled, .resizable],
    backing: .buffered,
    defer: true
  )
  window.isReleasedWhenClosed = false
  return window
}

@MainActor
private func makeStore(_ suiteName: String) async throws -> AppStore {
  let defaults = try #require(UserDefaults(suiteName: suiteName))
  defaults.removePersistentDomain(forName: suiteName)
  return AppStore(core: try await makeSeededInMemoryCore(), defaults: defaults)
}

/// A screen wide enough for the sidebar, the workspace, and the inspector.
private let wideScreenWidth: CGFloat = 1920

/// The visible width of a 13-inch display at a larger text size, narrower than
/// the three columns' 1320pt.
private let narrowScreenWidth: CGFloat = 1147

/// A coordinator that sees every window on a screen `screenWidth` wide, so the
/// tests do not depend on the displays of the machine running them.
@MainActor
private func makeCoordinator(
  store: AppStore, layout: MainWindowLayout = MainWindowLayout(), screenWidth: CGFloat
) -> WindowMinWidthEnforcer.Coordinator {
  WindowMinWidthEnforcer.Coordinator(store: store, layout: layout, screenWidth: { _ in screenWidth })
}

private let sidebarFloor: CGFloat = 1000

/// Poll until `condition` holds (the Observation onChange hop is async).
@MainActor
private func eventually(
  _ condition: @MainActor () -> Bool, timeout: TimeInterval = 2
) async -> Bool {
  let deadline = Date().addingTimeInterval(timeout)
  while Date() < deadline {
    if condition() { return true }
    try? await Task.sleep(nanoseconds: 20_000_000)
  }
  return condition()
}

@MainActor
@Test
func enforcerKeepsTheChosenFrameWhenInspecting() async throws {
  let store = try await makeStore("WindowMinWidthEnforcer.grow.\(UUID().uuidString)")
  await store.refresh()
  store.selectedTaskID = nil
  let window = makeWindow(width: 1000)
  defer { window.close() }

  let layout = MainWindowLayout()
  let coordinator = makeCoordinator(store: store, layout: layout, screenWidth: wideScreenWidth)
  coordinator.attach(to: window)
  let frame = window.frame
  store.selectedTaskID = store.today.tasks.first?.id ?? "task-1"
  layout.inspectorDidChange(isOpen: true)
  coordinator.enforce()
  #expect(window.frame == frame)
  #expect(window.contentMinSize.width == sidebarFloor)
  #expect(layout.columnVisibility == .detailOnly)

  window.setContentSize(NSSize(width: 1440, height: 600))
  #expect(await eventually { layout.columnVisibility == .all })
  window.setContentSize(NSSize(width: 1000, height: 600))
  #expect(await eventually { layout.columnVisibility == .detailOnly })
  store.selectedTaskID = nil
  layout.inspectorDidChange(isOpen: false)
  coordinator.enforce()
  #expect(layout.columnVisibility == .all)
  #expect(window.frame.width == frame.width)
}

@MainActor
@Test
func enforcerSnapsBackAfterResizeBelowFloor() async throws {
  let store = try await makeStore("WindowMinWidthEnforcer.snap.\(UUID().uuidString)")
  await store.refresh()
  store.selectedTaskID = store.today.tasks.first?.id ?? "task-1"
  let window = makeWindow(width: 1400)
  defer { window.close() }

  let coordinator = makeCoordinator(store: store, screenWidth: wideScreenWidth)
  coordinator.attach(to: window)
  let expected = sidebarFloor
  _ = await eventually { window.contentMinSize.width == expected }

  // Programmatic resizes bypass contentMinSize; the resize hook must snap
  // the window back to the floor.
  window.setFrame(NSRect(x: 0, y: 0, width: 900, height: 600), display: false)
  let snapped = await eventually {
    window.contentRect(forFrameRect: window.frame).width >= expected
  }
  #expect(snapped, "a sub-floor resize must immediately grow back")
}

@MainActor
@Test
func enforcerTracksThePersonsSidebarPreference() async throws {
  let store = try await makeStore("WindowMinWidthEnforcer.lower.\(UUID().uuidString)")
  let window = makeWindow(width: 1400)
  defer { window.close() }
  let layout = MainWindowLayout()
  let coordinator = makeCoordinator(store: store, layout: layout, screenWidth: wideScreenWidth)
  coordinator.attach(to: window)
  layout.columnVisibility = .detailOnly
  #expect(await eventually { window.contentMinSize.width == 768 })
  #expect(window.frame.width == 1400)
  window.setContentSize(NSSize(width: 950, height: 600))
  layout.inspectorDidChange(isOpen: true)
  coordinator.enforce()
  #expect(window.frame.width == 950)
  layout.inspectorDidChange(isOpen: false)
  #expect(layout.columnVisibility == .detailOnly)
  layout.columnVisibility = .all
  #expect(await eventually { window.contentMinSize.width == sidebarFloor && window.frame.width == sidebarFloor })
}

@MainActor
@Test
func enforcerGivesTheSidebarsPlaceToTheInspectorOnANarrowScreen() async throws {
  let store = try await makeStore("WindowMinWidthEnforcer.narrow.\(UUID().uuidString)")
  await store.refresh()
  store.selectedTaskID = nil
  let window = makeWindow(width: 1000)
  defer { window.close() }

  let layout = MainWindowLayout()
  let coordinator = makeCoordinator(store: store, layout: layout, screenWidth: narrowScreenWidth)
  coordinator.attach(to: window)
  #expect(layout.screenWidth == narrowScreenWidth)

  store.selectedTaskID = store.today.tasks.first?.id ?? "task-1"
  layout.inspectorDidChange(isOpen: true)
  #expect(layout.columnVisibility == .detailOnly)
  coordinator.enforce()
  #expect(window.contentMinSize.width == sidebarFloor)
  #expect(window.frame.width == sidebarFloor)

  // Closing the inspector shows the sidebar again at the two-column floor.
  store.selectedTaskID = nil
  layout.inspectorDidChange(isOpen: false)
  #expect(layout.columnVisibility == .all)
  let restored = await eventually {
    window.contentMinSize.width == sidebarFloor
  }
  #expect(restored)
}

@MainActor
@Test
func enforcerReportsTheWindowsWidthWhenItAttachesAndWhenTheWindowIsResized() async throws {
  let store = try await makeStore("WindowMinWidthEnforcer.width.\(UUID().uuidString)")
  let layout = MainWindowLayout()
  let window = makeWindow(width: 1_440)
  let coordinator = makeCoordinator(store: store, layout: layout, screenWidth: wideScreenWidth)
  #expect(layout.windowWidth == nil)

  coordinator.attach(to: window)
  #expect(layout.windowWidth == 1_440)

  window.setContentSize(NSSize(width: 1_600, height: 600))
  #expect(await eventually { layout.windowWidth == 1_600 })
}

@MainActor
@Test
func aRotatedDisplayFitsTheOpenWindowAndKeepsItsHeight() async throws {
  let store = try await makeStore("WindowMinWidthEnforcer.rotate.\(UUID().uuidString)")
  let window = makeWindow(width: 1440)
  defer { window.close() }
  let height = window.frame.height
  let layout = MainWindowLayout()
  let screen = TestScreenWidth()
  let coordinator = WindowMinWidthEnforcer.Coordinator(store: store, layout: layout, screenWidth: { _ in screen.width })
  coordinator.attach(to: window)
  #expect(window.frame.width == 1440)
  screen.width = 900
  NotificationCenter.default.post(name: NSWindow.didChangeScreenNotification, object: window)
  #expect(window.frame.width == 900)
  #expect(window.frame.height == height)
  #expect(window.contentMinSize.width == 900)
  #expect(layout.windowWidth == 900)
  // A return to landscape needs only the normal two-column floor.
  screen.width = wideScreenWidth
  NotificationCenter.default.post(name: NSWindow.didChangeScreenNotification, object: window)
  #expect(await eventually { window.frame.width == sidebarFloor })
}

@MainActor
private final class TestScreenWidth {
  var width: CGFloat = wideScreenWidth
}
