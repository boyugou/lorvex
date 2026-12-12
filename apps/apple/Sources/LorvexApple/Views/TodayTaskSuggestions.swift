import LorvexCore
import SwiftUI

/// Below the user's own work. Never present a checkbox for something that
/// isn't a task, or bind Return to accepting an inferred commitment.
struct TodayTaskSuggestions: View {
  let cards: [TaskSuggestion]
  let resolve: (String, Bool) async -> Void
  @State var expanded = false
  @State private var busy = false

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      Button {
        lorvexAnimated(LorvexDesign.Motion.quick) { expanded.toggle() }
      } label: {
        HStack(spacing: LorvexDesign.Spacing.s) {
          Image(systemName: "sparkles")
            .foregroundStyle(LorvexDesign.Palette.accent)
            .accessibilityHidden(true)
          Text(TodayCalmCopy.suggestions).fontWeight(.medium).layoutPriority(1)
          Text(cards.count, format: .number).monospacedDigit()
          if !expanded, let first = cards.first {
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
          LorvexDisclosureChevron(isExpanded: expanded).imageScale(.small)
        }
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.secondary)
        .padding(.vertical, LorvexDesign.Spacing.xs)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .lorvexFoldState(isExpanded: expanded)
      .accessibilityIdentifier("today.suggestions.toggle")
      if expanded {
        ForEach(cards) { card in
          if card.id != cards.first?.id { Divider() }
          ViewThatFits(in: .horizontal) {
            HStack(spacing: LorvexDesign.Spacing.m) {
              explanation(card).frame(minWidth: 230, maxWidth: .infinity, alignment: .leading)
              actions(card).fixedSize()
            }
            VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
              explanation(card)
              actions(card)
            }
          }
          .padding(.vertical, LorvexDesign.Spacing.xs)
          .accessibilityElement(children: .contain)
        }
      }
    }
    .padding(.horizontal, LorvexDesign.Spacing.m)
    .padding(.vertical, LorvexDesign.Spacing.s)
    .background(LorvexDesign.Palette.insetFill, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card))
    .reduceMotionAnimation(LorvexDesign.Motion.quick, value: cards)
  }

  private func explanation(_ card: TaskSuggestion) -> some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      Text(userContent: card.title).font(LorvexDesign.Typography.primaryEmphasis)
      Text(userContent: card.reason)
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.secondary)
    }
    .fixedSize(horizontal: false, vertical: true)
  }

  private func actions(_ card: TaskSuggestion) -> some View {
    HStack(spacing: LorvexDesign.Spacing.m) {
      Button(TodayCalmCopy.addToday) { decide(card, accept: true) }
        .accessibilityIdentifier("today.suggestions.add")
      Button {
        decide(card, accept: false)
      } label: {
        Text(TodayCalmCopy.dismissSuggestion)
          .foregroundStyle(.secondary)
          .padding(.vertical, LorvexDesign.Spacing.xs)
          .contentShape(Rectangle())
      }
        .buttonStyle(.plain)
        .accessibilityIdentifier("today.suggestions.dismiss")
    }
    .disabled(busy)
  }

  private func decide(_ card: TaskSuggestion, accept: Bool) {
    guard !busy else { return }
    busy = true
    Task { @MainActor in
      defer { busy = false }
      await resolve(card.id, accept)
    }
  }
}
