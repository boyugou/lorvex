import LorvexCore
import SwiftUI

/// Both entry points open the same review queue. No new destination or
/// empty state for someone who never connects an assistant.
struct TaskSuggestionsEntry: View {
  let store: AppStore
  @Bindable var session: SuggestionReviewSession

  @State private var opening: LorvexTask.ID?

  var body: some View {
    VStack(spacing: LorvexDesign.Spacing.s) {
      if session.presented || !store.today.suggestions.isEmpty { entry }
      if !session.presented && !session.added.isEmpty {
        SuggestionReceipt(tasks: session.added, lists: store.orderedLists, open: { opening = $0 }, close: session.clear)
      }
    }
    .onDisappear {
      opening = nil
      if !session.presented { session.clear() }
    }
    .task(id: opening) {
      guard let id = opening else { return }
      defer { if opening == id { opening = nil } }
      let selection = store.selectedTaskID
      do {
        let task = try await store.core.loadTask(id: id)
        guard !Task.isCancelled, opening == id, store.selectedTaskID == selection,
          !session.presented, session.added.contains(where: { $0.id == id })
        else { return }
        session.clear()
        if id != selection || !store.selectedTaskHasUnsavedEditorState { store.replaceTask(task) }
        store.inspectRelatedTask(task)
      } catch {
        guard !Task.isCancelled, opening == id, !session.added.isEmpty else { return }
        await store.presentUserFacingError(error)
      }
    }
    .sheet(
      isPresented: $session.presented,
      onDismiss: {
        opening = session.openOnDismiss
        session.openOnDismiss = nil
      }
    ) {
      TaskSuggestionsReview(
        cards: store.today.suggestions,
        lists: (store.lists?.lists ?? []).filter { !$0.isArchived },
        day: store.today.logicalDay, timezone: store.today.timezone, session: session,
        commitDismissals: store.dismissTaskSuggestions, resolve: store.resolveTaskSuggestion
      )
      .suggestionSheetSize()
      .presentationSizing(.fitted)
      .lorvexSheetErrorAlert(store)
    }
  }

  private var entry: some View {
    let cards = store.today.suggestions
    return Button {
      session.begin()
    } label: {
      HStack(spacing: LorvexDesign.Spacing.s) {
        Image(systemName: "sparkles")
          .foregroundStyle(LorvexDesign.Palette.accent)
          .frame(width: WorkspaceTaskColumns.markerWidth)
          .padding(.trailing, WorkspaceTaskColumns.markerSpacing - LorvexDesign.Spacing.s)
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
      .padding(.horizontal, LorvexDesign.Spacing.s)
      .padding(.vertical, LorvexDesign.Spacing.s)
      .background(LorvexDesign.Palette.insetFill, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("today.suggestions.toggle")
  }
}
