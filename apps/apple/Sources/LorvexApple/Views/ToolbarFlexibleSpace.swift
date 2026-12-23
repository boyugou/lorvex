import SwiftUI

/// The space that sends the toolbar items after it to the trailing edge. A
/// workspace shows no title in the toolbar, and without a title an item starts
/// beside the sidebar button. `ToolbarSpacer` begins with macOS 26; a spacer
/// in an item of its own does the same before it.
struct ToolbarFlexibleSpace: ToolbarContent {
  var body: some ToolbarContent {
    if #available(macOS 26, *) {
      ToolbarSpacer(.flexible)
    } else {
      ToolbarItem(placement: .primaryAction) { Spacer() }
    }
  }
}
