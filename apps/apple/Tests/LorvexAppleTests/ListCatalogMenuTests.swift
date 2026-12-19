import AppKit
import SwiftUI
import Testing
@testable import LorvexApple
@testable import LorvexCore

@MainActor
@Test("Mac list commands edit the intended card and protect the Inbox", arguments: ["field", LorvexListNaming.inboxID])
func listCatalogMenuCommands(listID: String) throws {
  let list = LorvexList(
    id: listID, name: "Fieldwork", color: "#3975aa", icon: "map", description: nil,
    openCount: 3, totalCount: 5, updatedAt: "")
  var edits = 0
  var opens = 0
  let row = ListCatalogRow(
    list: list, select: { opens += 1 }, edit: { edits += 1 }, delete: {}, archive: {},
    canMoveUp: false, canMoveDown: true, moveUp: {}, moveDown: {})
  let host = NSHostingView(rootView: row.frame(width: 380, height: 102))
  let window = NSPanel(
    contentRect: NSRect(x: -16000, y: -16000, width: 380, height: 102),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  window.contentView = host
  defer { window.contentView = nil }
  host.layoutSubtreeIfNeeded()

  let click = try #require(
    NSEvent.mouseEvent(
      with: .rightMouseDown, location: NSPoint(x: 80, y: 50), modifierFlags: [],
      timestamp: 0, windowNumber: window.windowNumber, context: nil,
      eventNumber: 1, clickCount: 1, pressure: 1))
  let menu = try #require(host.menu(for: click))
  let commands = menu.items.filter { !$0.isSeparatorItem }
  let editTitle = String(
    localized: "list_row.edit.action", defaultValue: "Edit", table: "Localizable", bundle: LorvexL10n.bundle)
  let archiveTitle = String(
    localized: "list_row.archive.action", defaultValue: "Archive List", table: "Localizable", bundle: LorvexL10n.bundle)
  let deleteTitle = String(
    localized: "list_row.delete.action", defaultValue: "Delete", table: "Localizable", bundle: LorvexL10n.bundle)
  #expect(commands.contains { $0.title == archiveTitle } == !list.isInbox)
  #expect(commands.contains { $0.title == deleteTitle } == !list.isInbox)
  let index = try #require(menu.items.firstIndex { $0.title == editTitle })
  menu.performActionForItem(at: index)
  #expect(edits == 1)
  #expect(opens == 0)
}
