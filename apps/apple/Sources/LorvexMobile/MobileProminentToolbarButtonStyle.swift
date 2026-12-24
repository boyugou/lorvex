import SwiftUI

extension View {
  /// The filled ("prominent") toolbar button style for the one action a bar
  /// exists to confirm: a sheet's Save / Create / Add / Import, or a detail's
  /// primary status action. Liquid Glass on iOS and macOS. A `ProgressView` shown inside such a button needs
  /// `.tint(.white)` to stay visible on the filled capsule. Command-Return on a hardware keyboard
  /// presses it.
  @ViewBuilder
  func mobileProminentToolbarButtonStyle() -> some View {
    if #available(iOS 26, macOS 26, *) {
      buttonStyle(.glassProminent).mobileConfirmShortcut()
    } else {
      buttonStyle(.borderedProminent).mobileConfirmShortcut()
    }
  }

  /// Return alone starts a new line in the text many sheets hold, so Command-Return confirms them.
  func mobileConfirmShortcut() -> some View {
    keyboardShortcut(.return, modifiers: .command)
  }
}
