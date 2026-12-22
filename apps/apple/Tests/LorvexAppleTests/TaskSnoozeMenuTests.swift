import AppKit
import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

@MainActor
@Test("Custom Date in a task's context menu opens the window's day picker")
func customSnoozeDateOpensAPicker() async throws {
  let core = try makeInMemoryCore()
  let store = AppStore(core: core)
  let task = try await core.createTask(title: "Renew passport", notes: "")
  let row = Color.gray.contentShape(Rectangle())
    .contextMenu { WorkspaceTaskContextMenu(store: store, task: task) }
  let customTitle = String(
    localized: "task.snooze.custom", defaultValue: "Custom Date…", table: "Localizable", bundle: LorvexL10n.bundle)

  func command(in host: NSView, of window: NSWindow) throws -> (menu: NSMenu, index: Int)? {
    let click = try #require(
      NSEvent.mouseEvent(
        with: .rightMouseDown, location: NSPoint(x: 80, y: 50), modifierFlags: [],
        timestamp: 0, windowNumber: window.windowNumber, context: nil,
        eventNumber: 1, clickCount: 1, pressure: 1))
    for menu in try #require(host.menu(for: click)).items.compactMap(\.submenu) {
      menu.delegate?.menuNeedsUpdate?(menu)
      if let index = menu.items.firstIndex(where: { $0.title == customTitle }) { return (menu, index) }
    }
    return nil
  }
  func panel(_ view: some View) -> (NSPanel, NSView) {
    let host = NSHostingView(rootView: view.frame(width: 380, height: 102))
    let panel = NSPanel(
      contentRect: NSRect(x: -16000, y: -16000, width: 380, height: 102),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = host
    host.layoutSubtreeIfNeeded()
    return (panel, host)
  }

  // A window that could not show the picker does not offer it.
  let (plain, plainHost) = panel(row)
  defer { plain.contentView = nil }
  #expect(try command(in: plainHost, of: plain) == nil)

  let (window, host) = panel(row.lorvexSnoozeDaySheet(store))
  defer { window.orderOut(nil); window.contentView = nil }
  // A sheet attaches only to a window that is ordered in, here far offscreen.
  try #require(!NSScreen.screens.contains { $0.frame.intersects(window.frame) })
  window.orderBack(nil)
  let custom = try #require(try command(in: host, of: window))
  custom.menu.performActionForItem(at: custom.index)
  for _ in 0..<50 where window.attachedSheet == nil { try await Task.sleep(for: .milliseconds(20)) }
  let sheet = try #require(window.attachedSheet)
  window.endSheet(sheet)
}
