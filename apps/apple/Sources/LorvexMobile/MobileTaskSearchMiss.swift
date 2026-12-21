import LorvexCore
import SwiftUI

struct MobileTaskSearchMiss: View {
  let query: String
  var broaden: (@MainActor (String) -> Void)?

  var body: some View {
    let copy = MobileEmptyState.search(text: query)
    VStack(spacing: LorvexDesign.Spacing.m) {
      LorvexSearchIllustration()
      Text(copy.title, serifVoice: .panelSentence)
        .lineLimit(3)
        .truncationMode(.middle)
        .accessibilityAddTraits(.isHeader)
      if let broaden {
        Button {
          broaden(query)
        } label: {
          Label(
            String(
              localized: "tasks.search.broaden", defaultValue: "Search All Lists and History",
              table: "Localizable", bundle: MobileL10n.bundle),
            systemImage: "magnifyingglass"
          )
          .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(LorvexWorkButtonStyle())
        .accessibilityIdentifier("mobileTasks.search.broaden")
      } else if let message = copy.message {
        Text(message)
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
      }
    }
    .multilineTextAlignment(.center)
    .padding(.vertical, LorvexDesign.Spacing.m)
    .frame(maxWidth: .infinity)
    .listRowBackground(Color.clear)
    .listRowSeparator(.hidden)
  }
}
