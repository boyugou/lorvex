import Foundation
import LorvexCore
import SwiftUI

enum MobileReviewMode: String, CaseIterable, Identifiable {
  case daily
  case weekly

  var id: String { rawValue }

  var title: String {
    switch self {
    case .daily:
      String(
        localized: "review.mode.daily", defaultValue: "Day", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .weekly:
      String(
        localized: "review.mode.weekly", defaultValue: "Week", table: "Localizable",
        bundle: MobileL10n.bundle)
    }
  }
}

extension View {
  /// Opens a review page at its top, except in DEBUG builds launched with
  /// `-lorvexScrollReviewToEnd`, which open it at its end for a screenshot of
  /// the sections below the fold. Offset and growth only: a page shorter than
  /// the screen still starts at the top.
  func mobileReviewScrollAnchor() -> some View {
    #if DEBUG
      let anchor: UnitPoint? = MobileStore.debugScrollReviewToEnd ? .bottom : nil
      return defaultScrollAnchor(anchor, for: .initialOffset).defaultScrollAnchor(anchor, for: .sizeChanges)
    #else
      self
    #endif
  }
}

/// The Day / Week switch. It is a view of its own so that it is drawn again only when the mode
/// changes. An update of a segmented control during a touch puts the selection back and the tap is
/// lost, and the page around it updates several times while it loads.
private struct MobileReviewModePicker: View, Equatable {
  let mode: MobileReviewMode
  let select: (MobileReviewMode) -> Void

  // As in Calendar, a fresh binding from the toolbar must not reset the
  // segmented control while a finger is down. The destination is the same
  // page's mode for the lifetime of this control.
  nonisolated static func == (lhs: Self, rhs: Self) -> Bool { lhs.mode == rhs.mode }

  var body: some View {
    Picker(
      String(
        localized: "review.mode.picker", defaultValue: "Review Mode", table: "Localizable",
        bundle: MobileL10n.bundle), selection: Binding(get: { mode }, set: select)
    ) {
      ForEach(MobileReviewMode.allCases) { mode in
        Text(mode.title).tag(mode)
      }
    }
    .pickerStyle(.segmented)
    .mobilePeriodWidth(MobileReviewMode.allCases.count, maximum: 280)
    .accessibilityIdentifier("review.mode.picker")
  }
}

/// A draft arriving during a touch must not replace the toolbar around
/// the Day / Week picker. Observe the share payload only inside this item.
private struct MobileReviewShare: View {
  let store: MobileStore
  let mode: MobileReviewMode

  var body: some View {
    if mode == .daily, let shareText = store.selectedDailyReviewShareText {
      ShareLink(item: shareText) {
        Label(
          String(
            localized: "review.share_daily", defaultValue: "Share Daily", table: "Localizable",
            bundle: MobileL10n.bundle),
          systemImage: "square.and.arrow.up"
        )
      }
      .accessibilityLabel(
        String(
          localized: "review.share_daily.a11y", defaultValue: "Share daily review",
          table: "Localizable", bundle: MobileL10n.bundle)
      )
      .lorvexToolbarHoverEffect()
      .accessibilityIdentifier("review.toolbar.shareDaily")
    } else if mode == .weekly, let review = store.snapshot.weeklyReview {
      ShareLink(item: MobileShareText.weeklyReview(review)) {
        Label(
          String(
            localized: "review.share_weekly", defaultValue: "Share Weekly",
            table: "Localizable", bundle: MobileL10n.bundle),
          systemImage: "square.and.arrow.up"
        )
      }
      .accessibilityLabel(
        String(
          localized: "review.share_weekly.a11y", defaultValue: "Share weekly review",
          table: "Localizable", bundle: MobileL10n.bundle)
      )
      .lorvexToolbarHoverEffect()
      .accessibilityIdentifier("review.toolbar.shareWeekly")
    }
  }
}

public struct MobileStoreReviewView: View {
  @Bindable private var store: MobileStore
  @State private var mode: MobileReviewMode = .daily
  @State private var searchText = ""
  @State private var searchPresented = false
  @State private var inspectedEvent: CalendarTimelineEvent?
  @State private var editingMatch: String?
  @FocusState private var searchFocused: Bool

  private var searchPrompt: String {
    String(
      localized: "review.journal.search", defaultValue: "Search Journal",
      table: "Localizable", bundle: MobileL10n.bundle)
  }

  private var phrase: String {
    searchText.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  private var showsMatches: Bool { searchPresented && !phrase.isEmpty && editingMatch == nil }

  public init(store: MobileStore) {
    self.store = store
  }

  private func openEvent(_ event: CalendarTimelineEvent) {
    if event.editable { store.prepareCalendarDraft(for: event) }
    inspectedEvent = event
  }

  public var body: some View {
    ZStack {
      switch mode {
      case .daily:
        MobileStoreReviewDayPage(store: store, openEvent: openEvent)
      case .weekly:
        MobileStoreReviewWeekPage(store: store, openEvent: openEvent) { date in
          Task {
            await store.selectReviewDay(date) { mode = .daily }
          }
        }
      }
    }
    .background(alignment: .top) {
      LinearGradient(
        colors: [LorvexDesign.Palette.Destination.review.opacity(0.10), .clear],
        startPoint: .top, endPoint: .bottom
      )
      .frame(height: 320)
      .ignoresSafeArea(edges: .top)
    }
    .background(LorvexDesign.Palette.groupedBackground)
    .safeAreaInset(edge: .top, alignment: .leading, spacing: 0) {
      if let day = editingMatch {
        Button {
          Task {
            guard await store.finishDailyReviewEdits(), editingMatch == day,
              store.selectedReviewDate == day
            else { return }
            editingMatch = nil
          }
        } label: {
          Label(
            String(
              localized: "review.journal.results", defaultValue: "Search Results",
              table: "Localizable", bundle: MobileL10n.bundle), systemImage: "chevron.backward"
          )
          .frame(minHeight: 44)
          .contentShape(Rectangle())
        }
        .labelStyle(.titleAndIcon)
        .buttonStyle(.borderless)
        .mobilePageMargins()
        .keyboardShortcut("f", modifiers: .command)
        .accessibilityIdentifier("review.search.back")
      }
    }
    .accessibilityHidden(showsMatches)
    .disabled(showsMatches)
    .allowsHitTesting(!showsMatches)
    .overlay {
      if !phrase.isEmpty {
        let query = phrase
        MobileReviewJournalResults(store: store, phrase: query, editingMatch: editingMatch) { day in
          await store.selectReviewDay(day, forEditing: true) {
            guard searchPresented, phrase == query else { return }
            editingMatch = day
            searchFocused = false
            mode = .daily
          }
        }
        .id(query)
        .opacity(showsMatches ? 1 : 0)
        .accessibilityHidden(!showsMatches)
        .allowsHitTesting(showsMatches)
      }
    }
    .onChange(of: store.reviewLinkPresentationID) {
      closeSearch()
      inspectedEvent = nil
      mode = .daily
    }
    .onChange(of: store.selectedReviewDate) {
      if let editingMatch, store.selectedReviewDate != editingMatch { closeSearch() }
    }
    .onChange(of: mode) {
      if mode != .daily, editingMatch != nil { closeSearch() }
    }
    .sheet(item: $inspectedEvent) { event in
      MobileStoreCalendarEventSheet(
        event: event, store: store,
        isPresented: Binding(get: { true }, set: { if !$0 { inspectedEvent = nil } }))
    }
    .navigationTitle(MobileTab.review.title)
    .task {
      await store.loadDailyReviewDraft()
    }
    .task(id: mode) {
      if mode == .weekly {
        await store.openWeeklyReview()
      }
    }
    #if DEBUG
      .onAppear {
        if let initial = MobileReviewDebugState.takeInitialMode() {
          mode = initial
        }
      }
    #endif
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar {
      // The Day / Week switch stands in for the title, as on Plan; the tab
      // bar already names the surface.
      ToolbarItem(placement: .principal) {
        if searchPresented && editingMatch == nil {
          journalSearchField
        } else {
          MobileReviewModePicker(mode: mode) { mode = $0 }.equatable()
        }
      }
      // Keep the period control between two independent actions, even
      // when the share payload appears after the journal loads.
      ToolbarItem(placement: searchPresented ? .automatic : .navigation) {
        if searchPresented && editingMatch == nil {
          Button(action: closeSearch) {
            Label(
              String(
                localized: "common.done", defaultValue: "Done",
                table: "Localizable", bundle: MobileL10n.bundle), systemImage: "xmark")
          }
          .accessibilityIdentifier("review.search.close")
        } else if !searchPresented {
          Button {
            searchPresented = true
          } label: {
            Label(searchPrompt, systemImage: "magnifyingglass")
          }
          .keyboardShortcut("f", modifiers: .command)
          .accessibilityIdentifier("review.search.open")
        }
      }
      if !searchPresented || (editingMatch != nil && mode == .daily) {
        ToolbarItem(placement: .automatic) {
          MobileReviewShare(store: store, mode: mode)
        }
      }
    }
  }

  private func closeSearch() {
    searchFocused = false
    editingMatch = nil
    searchText = ""
    searchPresented = false
  }

  private var journalSearchField: some View {
    HStack(spacing: LorvexDesign.Spacing.s) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
      TextField(searchPrompt, text: $searchText)
        .textFieldStyle(.plain)
        .autocorrectionDisabled()
        #if os(iOS)
          .textInputAutocapitalization(.never)
        #endif
        .focused($searchFocused)
        .submitLabel(.search)
        .onSubmit { searchFocused = false }
        .accessibilityAddTraits(.isSearchField)
        .accessibilityIdentifier("review.search.field")
      if !searchText.isEmpty {
        Button {
          searchText = ""
          searchFocused = true
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            .frame(minWidth: 36, minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
          String(
            localized: "common.clear_search", defaultValue: "Clear Search",
            table: "Localizable", bundle: MobileL10n.bundle)
        )
        .accessibilityIdentifier("review.search.clear")
      }
    }
    .padding(.leading, LorvexDesign.Spacing.m)
    .padding(.trailing, LorvexDesign.Spacing.xs)
    .frame(minWidth: 160, idealWidth: 340, maxWidth: 480, minHeight: 44)
    .background(.quaternary, in: Capsule())
    .onAppear { searchFocused = searchText.isEmpty }
  }
}
