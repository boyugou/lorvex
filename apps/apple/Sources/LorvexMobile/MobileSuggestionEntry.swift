import LorvexCore
import SwiftUI

struct MobileSuggestionEntry: View {
  let cards: [TaskSuggestion]
  @Binding var selection: TaskSuggestion?

  var body: some View {
    if let first = cards.first {
      Section {
        Button { selection = first } label: {
          HStack(spacing: LorvexDesign.Spacing.m) {
            Image(systemName: "sparkles").foregroundStyle(.tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
              HStack {
                Text(MobileSuggestionCopy.label)
                if cards.count > 1 { Text(cards.count, format: .number).monospacedDigit() }
              }
              .font(.subheadline).foregroundStyle(.secondary)
              Text(verbatim: first.title).font(.headline).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold))
              .foregroundStyle(.tertiary).accessibilityHidden(true)
          }
          .padding(.vertical, LorvexDesign.Spacing.s)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("suggestions.open")
      }
    }
  }
}

extension View {
  /// Present from the page, so removing a card while it is being edited
  /// does not also tear down the editor.
  func suggestionReview(store: MobileStore, selection: Binding<TaskSuggestion?>) -> some View {
    sheet(item: selection) { card in
      MobileSuggestionReview(store: store, card: card)
        #if os(iOS)
          .presentationSizing(.page)
        #endif
    }
  }
}
