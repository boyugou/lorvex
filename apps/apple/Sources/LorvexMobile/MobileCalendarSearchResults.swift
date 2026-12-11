import LorvexCore
import SwiftUI

/// What the Calendar tab shows while its search field holds text: the events
/// the text finds on any date, in the agenda's list of days
/// (``MobileCalendarAgendaDay/searchResults(_:todayKey:calendar:)``), so a
/// match is found wherever it falls instead of on whichever day the grid
/// happens to show. An event row opens its editor, and its context menu edits
/// or deletes it, as in the agenda. The list covers the grid without replacing
/// it, so closing the search returns to the day, week, or month the person
/// left.
struct MobileCalendarSearchResults: View {
  @Bindable var store: MobileStore
  /// The search field's text.
  let query: String
  let calendar: Calendar

  @State private var showsPast = false
  @State private var pastPage = 0
  @State private var searchRevision = 0
  private static let pastPageSize = 90

  @State private var days: [MobileCalendarAgendaDay] = []
  @State private var isLoading = true
  @State private var editingEvent: CalendarTimelineEvent?

  private var pastWindow: CalendarTimelineWindow? {
    guard showsPast else { return nil }
    let today = store.logicalTodayString
    let offset = pastPage * Self.pastPageSize
    guard let to = LorvexDateFormatters.ymdUTCAddingDays(today, days: -offset - 1),
      let from = LorvexDateFormatters.ymdUTCAddingDays(today, days: -offset - Self.pastPageSize)
    else { return nil }
    return CalendarTimelineWindow(from: from, to: to)
  }

  private var loadKey: ReloadKey {
    ReloadKey(query: query, duplicates: store.calendarDuplicateGrouping.rawValue, window: pastWindow,
      revision: searchRevision)
  }

  private struct ReloadKey: Equatable {
    let query: String
    let duplicates: String
    let window: CalendarTimelineWindow?
    let revision: Int
  }

  var body: some View {
    VStack(spacing: 0) {
      scopeControls
      content
    }
      .mobileReadableWidth()
      // The agenda's plain list is clear so it can continue a grid's surface;
      // here it must hide the grid under it.
      .background(.background)
      .scrollDismissesKeyboard(.interactively)
      .accessibilityIdentifier("mobileCalendar.searchResults")
      .task(id: loadKey) {
        isLoading = true
        days = []
        guard await LorvexSearchDebounce.shouldSearch(query) else { return }
        await reload()
        // A newer query cancels this one without awaiting it; the flag then
        // belongs to the newer query.
        guard !Task.isCancelled else { return }
        isLoading = false
      }
      // An edit or delete from the list, or from the editor it opens, changes
      // what the query finds.
      .onChange(of: store.isMutatingCalendarEvent) { _, isMutating in
        if !isMutating { searchRevision &+= 1 }
      }
      .sheet(item: $editingEvent) { event in
        MobileStoreCalendarEventSheet(
          event: event,
          store: store,
          // A constant-true getter, as in the day view: deriving it from
          // `editingEvent`, which `.sheet(item:)` already owns, double-dismisses.
          isPresented: Binding(
            get: { true },
            set: { if !$0 { editingEvent = nil } }
          )
        )
      }
  }

  private var scopeControls: some View {
    VStack(spacing: LorvexDesign.Spacing.xs) {
      Picker(
        String(localized: "calendar.search.prompt", defaultValue: "Search events",
          table: "Localizable", bundle: MobileL10n.bundle),
        selection: $showsPast
      ) {
        Text(String(localized: "tasks.scope.all", defaultValue: "All",
          table: "Localizable", bundle: MobileL10n.bundle)).tag(false)
        Text(String(localized: "calendar.search.past", defaultValue: "Past Events",
          table: "Localizable", bundle: MobileL10n.bundle)).tag(true)
      }
      .pickerStyle(.segmented)
      .accessibilityIdentifier("mobileCalendar.searchScope")
      if let window = pastWindow {
        HStack {
          Button {
            pastPage += 1
          } label: {
            Image(systemName: "chevron.backward").frame(minWidth: 44, minHeight: 44)
          }
          .accessibilityLabel(String(localized: "calendar.search.older", defaultValue: "Earlier dates",
            table: "Localizable", bundle: MobileL10n.bundle))
          if let start = PlannedDayBridge.displayDate(forLogicalDay: window.from, timeZone: calendar.timeZone),
            let end = PlannedDayBridge.displayDate(forLogicalDay: window.to, timeZone: calendar.timeZone)
          {
            Text(LorvexDateFormatters.dayRange(from: start, to: end, now: Date(), calendar: calendar))
              .font(LorvexDesign.Typography.secondaryText)
              .multilineTextAlignment(.center)
              .frame(maxWidth: .infinity)
              .accessibilityAddTraits(.isHeader)
          }
          Button {
            pastPage -= 1
          } label: {
            Image(systemName: "chevron.forward").frame(minWidth: 44, minHeight: 44)
          }
          .disabled(pastPage == 0)
          .accessibilityLabel(String(localized: "calendar.search.newer", defaultValue: "More recent dates",
            table: "Localizable", bundle: MobileL10n.bundle))
        }
        .buttonStyle(.borderless)
      }
    }
    .padding(.horizontal, LorvexDesign.Spacing.m)
    .padding(.vertical, LorvexDesign.Spacing.xs)
  }

  @ViewBuilder
  private var content: some View {
    if days.isEmpty {
      List {
        if isLoading {
          MobileSkeletonRows(count: 5)
        } else {
          MobileEmptyState.search(text: query)
            .listRowSeparator(.hidden)
        }
      }
      .listStyle(.plain)
    } else {
      MobileStoreCalendarAgenda(
        store: store, days: days, calendar: calendar, placement: .under,
        editEvent: { editingEvent = $0 })
    }
  }

  /// Reads the results for the current `query` into `days`. A reply for a
  /// query the field has since moved past is dropped, so a slow search never
  /// overwrites a newer one.
  private func reload() async {
    let asked = loadKey
    let found = await store.searchCalendarAgenda(matching: asked.query, calendar: calendar, pastWindow: asked.window)
    guard !Task.isCancelled, asked == loadKey else { return }
    days = found
  }
}
