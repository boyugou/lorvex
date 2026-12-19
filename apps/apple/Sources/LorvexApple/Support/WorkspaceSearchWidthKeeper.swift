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
/// the cap that holds it to its fitted width, and the width each workspace
/// was last fitted to as a visit starts: beside its mode control, with the
/// inspector closed. As AppKit adds the field back, or the window turns to
/// another workspace with the field still in place, the keeper caps it at
/// that workspace's width at once.
@MainActor
final class WorkspaceSearchWidthKeeper: NSObject {
  /// The workspace the window shows, read as the field is added.
  var currentSelection: () -> SidebarSelection? = { nil }
  weak var context: WorkspaceToolbarContext?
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

  /// Holds `search` to `width`. When `workspace` is given, the width was
  /// fitted beside its mode control with the inspector closed, as a visit to
  /// it starts, and is kept for its next visit.
  func fit(_ search: NSSearchToolbarItem, to width: CGFloat, for workspace: SidebarSelection?) {
    adopt(search)
    if let workspace { fittedWidths[workspace] = width }
    hold(search, at: width)
  }

  func prepare(_ workspace: SidebarSelection, width: CGFloat) {
    fittedWidths[workspace] = width
    workspaceDidChange(to: workspace)
  }

  private func preferredWidth(for workspace: SidebarSelection?) -> CGFloat {
    // AppKit can add the search field before SwiftUI calls onAppear.
    let cap =
      workspace.flatMap { page in
        context?.arrivalSizing(for: page)?.searchLimit(for: page) ?? fittedWidths[page]
      } ?? ownWidth
    return min(ownWidth, max(search?.searchField.bounds.height ?? 0, cap))
  }

  /// Caps a field that stays in the toolbar as the window turns to
  /// `workspace` at that workspace's width; a field put back is capped as
  /// AppKit adds it.
  func workspaceDidChange(to workspace: SidebarSelection) {
    guard let search, toolbar?.items.contains(where: { $0 === search }) == true else { return }
    adopt(search)
    hold(search, at: preferredWidth(for: workspace))
  }

  @objc private func toolbarWillAddItem(_ notification: Notification) {
    guard let item = notification.userInfo?["item"] as? NSToolbarItem else { return }
    // Establish the compression order before AppKit allocates search.
    switch item.itemIdentifier.rawValue {
    case "calendar.planRail.toggle", "calendar.create", "calendar.viewmode", "reviews.mode":
      item.visibilityPriority = .high
    default: break
    }
    guard let search = item as? NSSearchToolbarItem else { return }
    adopt(search)
    // A field put back has lost its cap; give it one at once.
    limit?.isActive = false
    limit = search.searchField.widthAnchor.constraint(lessThanOrEqualToConstant: ownWidth)
    limit?.isActive = true
    hold(search, at: preferredWidth(for: currentSelection()))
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
