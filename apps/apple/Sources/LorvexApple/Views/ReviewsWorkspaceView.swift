import LorvexCore
import SwiftUI

/// Which reflection the Reviews workspace is focused on: the day's calm review
/// page, or the week's digest beside its evidence.
enum ReviewMode: String, CaseIterable, Hashable {
  case daily
  case weekly
}

struct ReviewsWorkspaceView: View {
  @Bindable var store: AppStore
  @Environment(WorkspaceToolbarContext.self) private var toolbarContext: WorkspaceToolbarContext?
  var windowQuery: Binding<String>?
  @Binding var mode: ReviewMode
  @State private var dailyReviewEditorFocused = false
  @State private var toolbarLayout = WorkspaceToolbarLayout(workspace: .reviews)

  private struct WeekVisit: Equatable {
    let day: String
    let week: String
  }
  @State private var weekVisit: WeekVisit?
  @State private var dayToLeave: String?

  /// Retires the toolbar layout; in the main window, where its toolbar
  /// settled is kept for the next one (``WorkspaceToolbarContext/retire(_:)``).
  private func retireToolbarLayout() {
    if let toolbarContext { toolbarContext.retire(toolbarLayout) } else { toolbarLayout.retire() }
  }

  var body: some View {
    VStack(spacing: 0) {
      if query.isEmpty {
        ZStack {
          // Keep the originating week mounted during a visit so its scroll
          // position, filter, and expanded task lists survive the round trip.
          if mode == .weekly || hasWeekOrigin {
            WeeklyReviewPage(store: store) { day in
              weekVisit = WeekVisit(day: day, week: weekEnding)
            }
            .opacity(mode == .weekly ? 1 : 0)
            .accessibilityHidden(mode != .weekly)
            .disabled(mode != .weekly)
            .allowsHitTesting(mode == .weekly)
            .task(id: weekVisit) {
              guard let visit = weekVisit, mode == .weekly else { return }
              await store.selectReviewDay(visit.day) {
                guard weekVisit == visit, visit.week == weekEnding, mode == .weekly,
                  windowQuery != nil || store.selection == .reviews
                else { return }
                mode = .daily
              }
              if !Task.isCancelled, mode == .weekly, weekVisit == visit { weekVisit = nil }
            }
          }
          if mode == .daily {
            DailyReviewForm(
              store: store,
              date: store.selectedReviewDate,
              isReadOnly: !store.selectedReviewDayIsEditable,
              returnToWeek: hasWeekOrigin ? { chooseMode(.weekly) } : nil,
              onEditorFocusChange: { dailyReviewEditorFocused = $0 }
            )
            .id(store.selectedReviewDate)
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ReviewJournalBrowser(
          store: store, query: query, clearSearch: clearSearch, opened: { mode = .daily },
          editorFocus: { dailyReviewEditorFocused = $0 }
        )
        .id(query)
      }
    }
    .background(WorkspaceToolbarOwner(layout: toolbarLayout, isPresented: query.isEmpty))
    .onAppear {
      if toolbarLayout.isRetired { toolbarLayout = WorkspaceToolbarLayout(workspace: .reviews) }
      toolbarLayout.reviewMode = Binding(get: { mode }, set: chooseMode)
      if query.isEmpty { toolbarContext?.prepare(toolbarLayout) }
    }
    .onChange(of: mode) {
      // The stored getter captures this view's Binding value at registration.
      toolbarLayout.reviewMode = Binding(get: { mode }, set: chooseMode)
    }
    .navigationTitle(
      String(localized: "sidebar.item.reviews", defaultValue: "Review", table: "Localizable", bundle: LorvexL10n.bundle)
    )
    .toolbar {
      // Removing the date controls must not move the field under the pointer.
      if #available(macOS 26, *), !query.isEmpty {
        ToolbarSpacer(.flexible)
      }
      if query.isEmpty {
        ReviewsWorkspaceToolbar(
          store: store,
          state: ReviewsNavigationState(store: store, mode: mode),
          mode: Binding(get: { mode }, set: chooseMode),
          dayStepShortcutsEnabled: !dailyReviewEditorFocused,
          toolbarLayout: toolbarLayout,
          showsModePicker: toolbarContext == nil
        )
      }
    }
    .lorvexOpenDestinationActivity(selection: .reviews, isActive: store.selection == .reviews)
    // Refresh the journal rows when returning to the viewed week.
    .task(id: mode) {
      if mode == .weekly {
        await store.loadWeekReviewDigest(weekOf: store.weeklyReviewAnchor)
      }
    }
    .modifier(DailyReviewAutosave(store: store, mode: mode))
    // The debounce above is cancelled when leaving the daily editor; flush the
    // pending draft on those exits so nothing is lost mid-edit.
    .onChange(of: mode) { _, newMode in
      if newMode != .daily {
        dailyReviewEditorFocused = false
        Task { await store.flushDailyReviewDraftIfNeeded() }
      }
    }
    .onChange(of: store.selectedReviewDate) {
      dailyReviewEditorFocused = false
      dayToLeave = nil
      if mode == .daily, !hasWeekOrigin { weekVisit = nil }
    }
    .onChange(of: weekEnding) { weekVisit = nil }
    .onChange(of: query) {
      if query.isEmpty {
        toolbarLayout = WorkspaceToolbarLayout(workspace: .reviews)
        toolbarLayout.reviewMode = Binding(get: { mode }, set: chooseMode)
        toolbarContext?.prepare(toolbarLayout)
      } else {
        retireToolbarLayout()
      }
      weekVisit = nil
      dayToLeave = nil
    }
    .task(id: dayToLeave) {
      guard let date = dayToLeave else { return }
      await store.flushDailyReviewDraftIfNeeded()
      guard !Task.isCancelled else { return }
      dayToLeave = nil
      if store.selectedReviewDate == date, store.dailyReviewDraftMatchesLoaded, mode == .daily, query.isEmpty {
        chooseMode(.weekly)
      }
    }
    .onDisappear {
      retireToolbarLayout()
      dayToLeave = nil
      weekVisit = nil
      dailyReviewEditorFocused = false
      Task { await store.flushDailyReviewDraftIfNeeded() }
    }
  }

  private var weekEnding: String { store.weeklyReviewAnchor ?? store.logicalTodayDateString }

  private var hasWeekOrigin: Bool {
    weekVisit == WeekVisit(day: store.selectedReviewDate, week: weekEnding)
  }

  private func chooseMode(_ destination: ReviewMode) {
    guard destination != mode else { return }
    if destination == .weekly, !store.dailyReviewDraftMatchesLoaded {
      dayToLeave = store.selectedReviewDate
      return
    }
    dayToLeave = nil
    weekVisit = nil
    mode = destination
  }

  func clearSearch() {
    if let windowQuery {
      windowQuery.wrappedValue = ""
    } else {
      store.searchText = ""
    }
  }

  private var query: String {
    (windowQuery?.wrappedValue ?? store.searchText).split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
}

/// Observe the draft here so a letter in the journal leaves the workspace
/// and date navigation alone. Switching modes or dates cancels the wait.
private struct DailyReviewAutosave: ViewModifier {
  let store: AppStore
  let mode: ReviewMode

  private struct DraftKey: Equatable {
    let day: String
    let values: DailyReviewDraftValues
  }

  func body(content: Content) -> some View {
    let key =
      mode == .daily
      ? DraftKey(day: store.dailyReviewEditorDate, values: store.dailyReviewDraftValues)
      : nil
    content.task(id: key) {
      guard let key, store.selectedReviewDayIsEditable else { return }
      try? await Task.sleep(for: .milliseconds(1200))
      guard !Task.isCancelled, store.dailyReviewEditorDate == key.day, store.selectedReviewDayIsEditable,
        !store.dailyReviewDraftMatchesLoaded
      else { return }
      await store.saveDailyReviewDraft()
    }
  }
}
