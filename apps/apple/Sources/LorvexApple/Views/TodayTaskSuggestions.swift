import LorvexCore
import SwiftUI

/// Both entry points open the same review queue. No new destination or
/// empty state for someone who never connects an assistant.
struct TaskSuggestionsEntry: View {
  let store: AppStore
  @State private var reviewing = false

  var body: some View {
    let cards = store.today.suggestions
    Button { reviewing = true } label: {
      HStack(spacing: LorvexDesign.Spacing.s) {
        Image(systemName: "sparkles")
          .foregroundStyle(LorvexDesign.Palette.accent)
          .accessibilityHidden(true)
        Text(TodayCalmCopy.suggestions).fontWeight(.medium).layoutPriority(1)
        Text(cards.count, format: .number).monospacedDigit()
        if let first = cards.first {
          ViewThatFits(in: .horizontal) {
            Text(userContent: first.title)
              .foregroundStyle(.primary)
              .lineLimit(1)
              .padding(.leading, LorvexDesign.Spacing.xs)
            Color.clear.frame(width: 0, height: 0)
          }
          .layoutPriority(-1)
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.forward").imageScale(.small).accessibilityHidden(true)
      }
      .font(LorvexDesign.Typography.secondaryText)
      .foregroundStyle(.secondary)
      .padding(.horizontal, LorvexDesign.Spacing.m)
      .padding(.vertical, LorvexDesign.Spacing.s)
      .background(LorvexDesign.Palette.insetFill, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("today.suggestions.toggle")
    .sheet(isPresented: $reviewing) {
      TaskSuggestionsReview(
        cards: store.today.suggestions,
        lists: (store.lists?.lists ?? []).filter { !$0.isArchived },
        day: store.today.logicalDay, timezone: store.today.timezone
      ) { id, decision in
        await store.resolveTaskSuggestion(id: id, decision: decision)
      }
      .frame(width: 540, height: 520)
    }
  }
}
