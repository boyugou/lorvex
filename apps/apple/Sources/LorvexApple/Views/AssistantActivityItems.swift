import LorvexCore
import SwiftUI

/// The items of one batch. One whose change the log kept opens to its own comparison, and all of them
/// can be put back at once.
struct AssistantActivityItems<Action: View>: View {
  let store: AppStore
  let entry: AssistantActivity
  /// True while an undo is being saved.
  @Binding var isSaving: Bool
  @ViewBuilder let action: (AssistantActivity.Item) -> Action

  @State private var openedID: String?
  /// What "Undo All" did to each change.
  @State private var outcomes: [String: AppStore.AssistantUndoOutcome] = [:]

  private var changeIDs: [String] { entry.items.compactMap(\.changeID) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(entry.items) { item in
        HStack(spacing: LorvexDesign.Spacing.s) {
          if let changeID = item.changeID {
            disclosure(item, changeID)
          } else {
            name(item)
          }
          action(item)
        }
        .frame(minHeight: AssistantActivityLayout.trailingWidth)
        if let changeID = item.changeID, openedID == changeID {
          AssistantEditReview(store: store, entryID: changeID, isSaving: $isSaving)
            .padding(.vertical, LorvexDesign.Spacing.xs)
        }
      }
      if changeIDs.count > 1 && outcomes.isEmpty {
        Button(action: undoAll) {
          Label {
            Text(verbatim: "\(Self.undoAllTitle) (\(changeIDs.count.formatted()))").monospacedDigit()
          } icon: {
            Image(systemName: "arrow.uturn.backward")
          }
        }
        .disabled(isSaving)
        .padding(.top, LorvexDesign.Spacing.s)
        .accessibilityIdentifier("assistant.activity.undo_all")
      }
    }
  }

  private func disclosure(_ item: AssistantActivity.Item, _ changeID: String) -> some View {
    let isOpen = openedID == changeID
    return Button {
      lorvexAnimated(LorvexDesign.Motion.quick) { openedID = isOpen ? nil : changeID }
    } label: {
      HStack(spacing: LorvexDesign.Spacing.s) {
        Image(systemName: isOpen ? "chevron.down" : "chevron.forward")
          .imageScale(.small).foregroundStyle(.secondary)
          .frame(width: LorvexDesign.Spacing.m).accessibilityHidden(true)
        name(item)
        if let outcome = outcomes[changeID] { label(outcome) }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isOpen ? .isSelected : [])
    .accessibilityHint(Text(AssistantActivityLayout.disclosureHint))
    .accessibilityIdentifier("assistant.activity.item")
  }

  private func name(_ item: AssistantActivity.Item) -> some View {
    Text(userContent: item.name ?? AssistantEditCopy.unavailable)
      .font(LorvexDesign.Typography.secondaryText)
      .foregroundStyle(item.name == nil ? .secondary : .primary)
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// Both labels show where only a part could be put back.
  private func label(_ outcome: AppStore.AssistantUndoOutcome) -> some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      if outcome.restored {
        Label(AssistantEditCopy.undone, systemImage: "checkmark.circle")
          .foregroundStyle(LorvexDesign.Palette.accent)
      }
      if outcome.kept {
        Label(AssistantEditCopy.keep, systemImage: "lock.fill").foregroundStyle(.secondary)
      }
    }
    .font(LorvexDesign.Typography.secondaryText)
    .fixedSize()
  }

  private func undoAll() {
    guard !isSaving else { return }
    isSaving = true
    openedID = nil
    Task {
      outcomes = await store.undoAssistantChanges(changeIDs)
      isSaving = false
    }
  }

  private static var undoAllTitle: String {
    String(
      localized: "assistant.activity.undo_all", defaultValue: "Undo All", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }
}
