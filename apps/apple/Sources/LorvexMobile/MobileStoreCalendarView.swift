import LorvexCore
import SwiftUI

/// Full-screen Calendar workspace for iPhone/iPad, in the mode the store
/// holds: the phone-native time-axis grid (`MobileCalendarDayView`) with
/// width-adaptive 1/2/3 days in Day mode, the seven-day grid or agenda in Week mode, or the
/// month grid over the chosen day's agenda (`MobileCalendarMonthView`). The
/// segmented mode picker lives in each mode's toolbar, and every mode reads
/// the same `store.calendarTimeline` fetch path. While the search field holds
/// text, the events it finds on any date list over the grid
/// (`MobileCalendarSearchResults`).
@MainActor
public struct MobileStoreCalendarView: View {
  @Bindable var store: MobileStore
  @State private var searchQuery = ""
  @AppStorage(LorvexCalendarOffer.dismissedKey) private var offerDismissed = false
  @State private var systemHasNotAsked = false

  public init(store: MobileStore) {
    self.store = store
  }

  private var isSearching: Bool {
    !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private var offersSystemCalendar: Bool {
    guard !offerDismissed, !isSearching else { return false }
    #if DEBUG
      if CommandLine.arguments.contains("-lorvexSeedSampleData") {
        return CommandLine.arguments.contains("-lorvexCalendarOffer")
      }
    #endif
    return systemHasNotAsked && store.eventKitCoordinator != nil && !store.eventKitEnabled
  }

  public var body: some View {
    Group {
      switch store.calendarPresentationMode {
      case .week:
        MobileCalendarDayView(store: store, weekMode: true)
      case .grid:
        MobileCalendarDayView(store: store)
      case .month:
        MobileCalendarMonthView(store: store)
      }
    }
    .safeAreaInset(edge: .bottom) {
      if offersSystemCalendar { offer }
    }
    .onAppear { systemHasNotAsked = LorvexCalendarOffer.systemHasNotAsked }
    // The grid stays in the hierarchy under the results, so the day it shows
    // and its scroll position are still there when the search closes; it is
    // hidden from VoiceOver while the results cover it.
    .accessibilityHidden(isSearching)
    .overlay {
      if isSearching {
        MobileCalendarSearchResults(store: store, query: searchQuery, calendar: .current)
      }
    }
    // Another mode, chosen from a link while results cover the grid, leaves the
    // search for that mode.
    .onChange(of: store.calendarPresentationMode) { searchQuery = "" }
    .onChange(of: store.calendarPendingDayKey) { _, day in
      if day != nil { searchQuery = "" }
    }
    .sheet(item: $store.calendarLinkedEvent) { event in
      MobileStoreCalendarEventSheet(
        event: event, store: store,
        // A constant-true getter, as in the day view: deriving it from the
        // event, which `.sheet(item:)` already owns, double-dismisses.
        isPresented: Binding(get: { true }, set: { if !$0 { store.calendarLinkedEvent = nil } }))
    }
    // Event search finds events by title, location, or notes on any date, as
    // the macOS Calendar workspace's search does.
    .searchable(
      text: $searchQuery,
      prompt: String(
        localized: "calendar.search.prompt", defaultValue: "Search events", table: "Localizable",
        bundle: MobileL10n.bundle)
    )
    // Folded into a toolbar glyph until tapped: the grid already stacks its
    // header row (and in Day mode a week strip, in Month mode the weekday
    // names) under the navigation bar, and a full search field on top of them
    // pushed the first hour of the day below the fold. The minimized behavior
    // exists on iOS only.
    #if os(iOS)
      .minimizeCalendarSearchToolbar()
    #endif
  }

  private var offer: some View {
    let shape = RoundedRectangle(cornerRadius: LorvexDesign.Radius.card, style: .continuous)
    return LorvexCalendarOffer(
      turnOn: {
        await store.setEventKitEnabledFromSettings(true)
        systemHasNotAsked = LorvexCalendarOffer.systemHasNotAsked
      },
      dismiss: { lorvexAnimated(LorvexDesign.Motion.quick) { offerDismissed = true } }
    )
    .padding(LorvexDesign.Spacing.l)
    .frame(maxWidth: 560)
    .background(.regularMaterial, in: shape)
    .overlay { shape.stroke(Color.primary.opacity(0.08), lineWidth: 1) }
    .padding(LorvexDesign.Spacing.m)
  }
}

#if os(iOS)
  private extension View {
    @ViewBuilder
    func minimizeCalendarSearchToolbar() -> some View {
      if #available(iOS 26, *) {
        searchToolbarBehavior(.minimize)
      } else {
        self
      }
    }
  }
#endif
