import LorvexCore
import SwiftUI

/// The items of one batch. One whose change the log kept opens to its own comparison, and all of them
/// can be put back at once. Tasks the batch finished can be reopened, one by one or together.
struct AssistantActivityItems<Action: View>: View {
  let store: AppStore
  let entry: AssistantActivity
  /// True while an undo is being saved.
  @Binding var isSaving: Bool
  let reopen: ([AssistantActivity.Item]) -> Void
  @ViewBuilder let action: (AssistantActivity.Item) -> Action

  @State private var openedID: String?
  @State private var undo = AssistantBatchUndo()
  /// Counts the changes to the store, each of which has the states read again.
  @State private var changes = 0

  private struct Reading: Equatable {
    var isSaving: Bool
    var changes: Int
  }

  private var changeIDs: [String] { entry.items.compactMap(\.changeID) }
  private var undoable: Int { undo.undoableCount(of: changeIDs) }
  private var finished: [AssistantActivity.Item] { entry.items.filter(entry.canReopen) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(entry.items) { item in
        HStack(spacing: LorvexDesign.Spacing.s) {
          if let changeID = item.changeID {
            disclosure(item, changeID)
          } else {
            name(item)
          }
          if entry.canReopen(item) {
            LorvexIconButton(
              systemImage: "arrow.counterclockwise", label: AssistantActivityRow.reopenLabel,
              accessibilityIdentifier: "assistant.activity.item.reopen"
            ) { reopen([item]) }
            .disabled(isSaving)
          } else if entry.wasReopened(item) {
            Text(AssistantActivity.Action.reopened.label)
              .font(LorvexDesign.Typography.secondaryText)
              .foregroundStyle(.secondary)
              .fixedSize()
          }
          action(item)
        }
        .frame(minHeight: AssistantActivityLayout.trailingWidth)
        if let changeID = item.changeID, openedID == changeID {
          AssistantEditReview(store: store, entryID: changeID, isSaving: $isSaving)
            .padding(.vertical, LorvexDesign.Spacing.xs)
        }
      }
      if changeIDs.count > 1 && undoable > 0 {
        Button(action: undoAll) {
          Label {
            Text(verbatim: "\(Self.undoAllTitle) (\(undoable.formatted()))").monospacedDigit()
          } icon: {
            Image(systemName: "arrow.uturn.backward")
          }
        }
        .disabled(isSaving || undo.states == nil)
        .padding(.top, LorvexDesign.Spacing.s)
        .accessibilityIdentifier("assistant.activity.undo_all")
      }
      if finished.count > 1 {
        Button {
          reopen(finished)
        } label: {
          Label {
            Text(verbatim: "\(AssistantActivityRow.reopenLabel) (\(finished.count.formatted()))").monospacedDigit()
          } icon: {
            Image(systemName: "arrow.counterclockwise")
          }
        }
        .disabled(isSaving)
        .padding(.top, LorvexDesign.Spacing.s)
        .accessibilityIdentifier("assistant.activity.reopen_all")
      }
    }
    .task(id: Reading(isSaving: isSaving, changes: changes)) { await readStates() }
    .task {
      for await _ in NotificationCenter.default.notifications(named: DatabaseChangeSignal.didChangeNotification)
        .map({ _ in () })
      {
        changes += 1
      }
    }
  }

  private func readStates() async {
    guard !isSaving else { return }
    // An assistant often writes several times in a row. One read covers them.
    if undo.states != nil { try? await Task.sleep(for: .milliseconds(250)) }
    let read = await store.core.assistantEditStates(ids: changeIDs)
    if !Task.isCancelled { undo.read(read) }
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
        if let outcome = undo.outcome(of: changeID) { label(outcome) }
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
      if outcome.failed {
        Label(AssistantEditCopy.failed, systemImage: "exclamationmark.circle").foregroundStyle(.secondary)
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
      let outcomes = await store.undoAssistantChanges(changeIDs)
      undo.finished(outcomes, leaving: await store.core.assistantEditStates(ids: changeIDs))
      isSaving = false
    }
  }

  private static var undoAllTitle: String {
    String(
      localized: "assistant.activity.undo_all", defaultValue: "Undo All", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }
}
