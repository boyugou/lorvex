import LorvexCore
import SwiftUI

/// A loaded, empty catalog has one action and nothing to select. Give it
/// the entire destination, including the unused detail area on iPad.
struct MobileCatalogInvitation: View {
  let minutes: Int
  let title: String
  let question: String
  let buttonTitle: String
  let identifier: String
  var canCreate = true
  let create: () -> Void

  var body: some View {
    GeometryReader { size in
      ScrollView {
        VStack(spacing: LorvexDesign.Spacing.l) {
          LorvexDayLandscape(minutes: minutes)
            .frame(width: 162, height: 62)
            .accessibilityHidden(true)
          VStack(spacing: LorvexDesign.Spacing.xs) {
            Text(title)
              .font(.subheadline)
              .foregroundStyle(.secondary)
            Text(question, serifVoice: .pageSentence)
              .fixedSize(horizontal: false, vertical: true)
              .accessibilityAddTraits(.isHeader)
          }
          Button(action: create) {
            Label(buttonTitle, systemImage: "plus")
              .fixedSize(horizontal: false, vertical: true)
          }
          .buttonStyle(LorvexWorkButtonStyle())
          .disabled(!canCreate)
          .accessibilityIdentifier(identifier)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 480)
        .padding(LorvexDesign.Spacing.l)
        .frame(maxWidth: .infinity, minHeight: size.size.height)
      }
    }
  }
}
