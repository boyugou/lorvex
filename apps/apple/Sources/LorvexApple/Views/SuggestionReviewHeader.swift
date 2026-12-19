import LorvexCore
import SwiftUI

struct SuggestionReviewHeader: View {
  let total: Int
  let count: Int
  let saving: Bool
  let close: () -> Void
  let cancel: () -> Void
  let commit: () -> Void

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack {
        heading.fixedSize()
        Spacer()
        actions.fixedSize()
      }
      VStack(alignment: .leading) {
        heading
        HStack {
          Spacer(); actions
        }
      }
    }
    .frame(minHeight: 28)
    .padding(.horizontal, LorvexDesign.Spacing.l)
    .padding(.vertical, LorvexDesign.Spacing.m)
  }

  private var heading: some View {
    HStack {
      Image(systemName: "sparkles").foregroundStyle(LorvexDesign.Palette.accent).accessibilityHidden(true)
      Text(TodayCalmCopy.suggestions).font(LorvexDesign.Typography.sectionHeader)
      Text(total, format: .number).monospacedDigit().foregroundStyle(.secondary)
      if saving { ProgressView().controlSize(.small) }
    }
  }

  @ViewBuilder private var actions: some View {
    if count > 0 {
      Button(
        String(
          localized: "common.cancel", defaultValue: "Cancel", table: "Localizable",
          bundle: LorvexL10n.bundle), action: cancel
      )
      .buttonStyle(WorkspaceToolbarButtonStyle())
      .keyboardShortcut(.cancelAction)
      .accessibilityIdentifier("today.suggestions.cancelDismissals")
      Button(action: commit) {
        InspectorActionChip(
          systemImage: "minus.circle",
          title: "\(TodayCalmCopy.dismissSuggestion) (\(count.formatted()))", isPrimary: true)
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("today.suggestions.confirmDismissals")
    } else {
      Button(
        String(
          localized: "common.done", defaultValue: "Done", table: "Localizable",
          bundle: LorvexL10n.bundle), action: close
      )
      .buttonStyle(WorkspaceToolbarButtonStyle())
      .keyboardShortcut(.cancelAction)
    }
  }
}

/// Keep each decision next to its title until the person confirms the batch.
/// Don't advance the next Add button under the pointer after a dismissal.
struct MarkedSuggestionRow: View {
  let title: String
  let undo: () -> Void

  var body: some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      Image(systemName: "minus.circle").accessibilityHidden(true)
      Text(userContent: title)
        .font(LorvexDesign.Typography.primaryText)
        .strikethrough()
        .lineLimit(2)
      Spacer(minLength: 0)
      Button(action: undo) {
        InspectorActionChip(
          systemImage: "arrow.uturn.backward",
          title: String(
            localized: "habit_detail.history.undo", defaultValue: "Undo",
            table: "Localizable", bundle: LorvexL10n.bundle))
      }
      .buttonStyle(.plain)
      .fixedSize()
      .accessibilityValue(Text(userContent: title))
      .accessibilityIdentifier("today.suggestions.undoDismissal")
    }
    .foregroundStyle(.secondary)
    .accessibilityElement(children: .contain)
  }
}
