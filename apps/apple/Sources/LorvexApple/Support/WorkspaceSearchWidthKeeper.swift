import AppKit
import LorvexCore

/// The width of the main window's toolbar search field, kept for as long as
/// the window.
///
/// The field is fitted beside the selected workspace's mode control after the
/// toolbar has laid out (``WorkspaceToolbarBoundary``), by a view that SwiftUI
/// builds anew with each workspace. SwiftUI also takes the field out of the
/// toolbar for a workspace without search and puts it back for one with
/// search, and AppKit draws a field put back at a width of its own, wider
/// than the fit allows, until the next fit narrows it and moves the items
/// beside it. The keeper holds the field's own width (the most it is given),
/// the cap that holds it to its fitted width, and the width last fitted for
/// each workspace; as AppKit adds the field back, the keeper caps it at that
/// workspace's width at once.
@MainActor
final class WorkspaceSearchWidthKeeper: NSObject {
  /// The workspace the window shows, read as the field is added.
  var currentSelection: () -> SidebarSelection? = { nil }
  private weak var toolbar: NSToolbar?
  private weak var search: NSSearchToolbarItem?
  private var limit: NSLayoutConstraint?
  private var ownWidth: CGFloat = 0
  private var fittedWidths: [SidebarSelection: CGFloat] = [:]

  /// Watches `toolbar` for the search field being added. AppKit removes the
  /// observation when the keeper goes.
  func watch(_ toolbar: NSToolbar) {
    guard toolbar !== self.toolbar else { return }
    NotificationCenter.default.removeObserver(self, name: NSToolbar.willAddItemNotification, object: nil)
    self.toolbar = toolbar
    NotificationCenter.default.addObserver(
      self, selector: #selector(toolbarWillAddItem(_:)), name: NSToolbar.willAddItemNotification,
      object: toolbar)
  }

  /// The most width `search` is given: its own preferred width, read when the
  /// keeper first meets it.
  func ownWidth(of search: NSSearchToolbarItem) -> CGFloat {
    adopt(search)
    return ownWidth
  }

  /// Holds `search` to `width`, the width fitted for `workspace`, and keeps
  /// that width for the workspace's next visit.
  func fit(_ search: NSSearchToolbarItem, to width: CGFloat, for workspace: SidebarSelection) {
    adopt(search)
    fittedWidths[workspace] = width
    hold(search, at: width)
  }

  /// The width last fitted for `workspace`, if it has been fitted.
  func fittedWidth(for workspace: SidebarSelection) -> CGFloat? { fittedWidths[workspace] }

  @objc private func toolbarWillAddItem(_ notification: Notification) {
    guard let search = notification.userInfo?["item"] as? NSSearchToolbarItem else { return }
    adopt(search)
    // A field put back has lost its cap; give it one at once.
    limit?.isActive = false
    limit = search.searchField.widthAnchor.constraint(lessThanOrEqualToConstant: ownWidth)
    limit?.isActive = true
    hold(search, at: currentSelection().flatMap { fittedWidths[$0] } ?? ownWidth)
  }

  private func adopt(_ search: NSSearchToolbarItem) {
    guard search !== self.search || limit?.isActive != true else { return }
    if search !== self.search { ownWidth = search.preferredWidthForSearchField }
    self.search = search
    limit?.isActive = false
    limit = search.searchField.widthAnchor.constraint(lessThanOrEqualToConstant: ownWidth)
    limit?.isActive = true
  }

  private func hold(_ search: NSSearchToolbarItem, at width: CGFloat) {
    if limit?.constant != width { limit?.constant = width }
    if search.preferredWidthForSearchField != width { search.preferredWidthForSearchField = width }
  }
}
