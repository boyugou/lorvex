import SwiftUI

/// A copy button's title: `title`, or "Copied" for a moment after a copy, in
/// the width of the wider of the two, so the button keeps its size at the
/// row's trailing edge while its title changes.
struct CopyButtonTitle: View {
  var title = String(localized: "common.copy", defaultValue: "Copy", table: "Localizable", bundle: LorvexL10n.bundle)
  let copied: Bool

  var body: some View {
    let copiedTitle = String(
      localized: "common.copied", defaultValue: "Copied", table: "Localizable", bundle: LorvexL10n.bundle)
    ZStack {
      Text(title).hidden()
      Text(copiedTitle).hidden()
      Text(copied ? copiedTitle : title)
    }
  }
}
