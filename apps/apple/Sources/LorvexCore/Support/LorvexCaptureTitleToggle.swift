import SwiftUI

/// Offers a per-draft choice when words in a task title look like scheduling
/// details. The choice exposes its selected state to VoiceOver.
public struct LorvexCaptureTitleToggle: View {
  @Binding private var keepsOriginalTitle: Bool

  public init(keepsOriginalTitle: Binding<Bool>) {
    _keepsOriginalTitle = keepsOriginalTitle
  }

  public nonisolated static var title: String {
    String(
      localized: "capture.keep_original_title", defaultValue: "Keep title as typed",
      table: "Localizable", bundle: CoreL10n.bundle)
  }

  public var body: some View {
    Toggle(isOn: $keepsOriginalTitle) {
      #if os(iOS)
        // In a Form the native switch responds at the trailing end. Give
        // the label the rest of the row without intercepting switch drags.
        Text(Self.title)
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
          .onTapGesture { keepsOriginalTitle.toggle() }
      #else
        Text(Self.title)
      #endif
    }
    .font(LorvexDesign.Typography.secondaryText)
    .accessibilityIdentifier("capture.keepOriginalTitle")
  }
}
