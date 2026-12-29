import LorvexCore
import SwiftUI

/// Both entry points open the same review queue. No new destination or
/// empty state for someone who never connects an assistant.
struct TaskSuggestionsEntry: View {
  let store: AppStore
  @Bindable var session: SuggestionReviewSession

  var followsBriefing = false

  @State private var opening: LorvexTask.ID?

  var body: some View {
    VStack(spacing: LorvexDesign.Spacing.s) {
      if let first = store.today.suggestions.first { entry(first) }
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

  private func entry(_ first: TaskSuggestion) -> some View {
    Button {
      session.begin()
    } label: {
      HStack(spacing: WorkspaceTaskColumns.markerSpacing) {
        Image(systemName: "sparkles")
          .foregroundStyle(LorvexDesign.Palette.accent)
          .frame(width: WorkspaceTaskColumns.markerWidth)
          .opacity(followsBriefing ? 0 : 1)
          .accessibilityHidden(true)
        LorvexSuggestionPreview(
          label: TodayCalmCopy.suggestions, count: store.today.suggestions.count,
          first: first, deadlineLabel: DeadlineCopy.apply)
      }
      .padding(.horizontal, LorvexDesign.Spacing.s)
      .padding(.vertical, LorvexDesign.Spacing.xs)
      .frame(minHeight: 28)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("today.suggestions.toggle")
  }
}
