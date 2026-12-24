import LorvexCore
import SwiftUI

struct MobileTaskSearchMiss: View {
  let query: String
  var broaden: (() -> Void)?

  var body: some View {
    let copy = MobileEmptyState.search(text: query)
    VStack(spacing: LorvexDesign.Spacing.m) {
      LorvexSearchIllustration()
      Text(copy.title, serifVoice: .panelSentence)
        .lineLimit(3)
        .truncationMode(.middle)
        .accessibilityAddTraits(.isHeader)
      if let broaden {
        SearchAllListsButton(action: broaden)
          .buttonStyle(LorvexWorkButtonStyle())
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

/// Keep the scope and its count together. A longer translation or a large
/// text setting can move the action below them without losing either label.
struct MobileTaskSearchHeader: View {
  let scope: String
  let count: Int
  let broaden: () -> Void

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: LorvexDesign.Spacing.s) {
        summary
        Spacer(minLength: 0)
        action
      }
      VStack(alignment: .leading, spacing: 0) {
        summary
        action
      }
    }
    .textCase(nil)
  }

  private var summary: some View {
    HStack(spacing: LorvexDesign.Spacing.sm) {
      Text(verbatim: scope)
        .lineLimit(2)
      Text(count, format: .number)
        .monospacedDigit()
        .fixedSize()
    }
    .foregroundStyle(LorvexDesign.Palette.taskMetadata)
    .accessibilityElement(children: .combine)
  }

  private var action: some View {
    SearchAllListsButton(action: broaden)
      .buttonStyle(.borderless)
      .font(LorvexDesign.Typography.secondaryText.weight(.medium))
  }
}

private struct SearchAllListsButton: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label(
        String(
          localized: "tasks.search.broaden", defaultValue: "Search All Lists and History",
          table: "Localizable", bundle: MobileL10n.bundle),
        systemImage: "magnifyingglass"
      )
      .fixedSize(horizontal: false, vertical: true)
      .frame(minHeight: 44, alignment: .leading)
      .contentShape(Rectangle())
    }
    .accessibilityIdentifier("mobileTasks.search.broaden")
  }
}
