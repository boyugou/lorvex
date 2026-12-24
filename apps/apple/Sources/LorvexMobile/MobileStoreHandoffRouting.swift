import Foundation
import LorvexCore

/// Routes incoming NSUserActivity continuations from Handoff to MobileStore navigation state.
extension MobileStore {
  /// Applies the navigation state described by an `openTask` activity.
  public func continueOpenTaskActivity(_ activity: NSUserActivity) {
    guard let taskID = parseOpenTaskActivity(activity) else { return }
    navigate(to: .task(taskID))
  }

  /// Applies the navigation state described by an `openDestination` activity.
  public func continueOpenDestinationActivity(_ activity: NSUserActivity) {
    guard let destination = parseOpenDestinationActivity(activity) else { return }
    navigate(to: .destination(destination))
  }

  /// Applies the navigation state described by an `openList` activity.
  /// Navigates to the Tasks tab and pushes the list's screen.
  public func continueOpenListActivity(_ activity: NSUserActivity) {
    guard let listID = parseOpenListActivity(activity) else { return }
    navigate(to: .list(listID))
  }

  /// Opens what the person chose in the system's search.
  func continueSearchResultActivity(_ activity: NSUserActivity) {
    guard let route = LorvexDeepLinkRoute(activity: activity) else { return }
    navigate(to: route)
  }

  /// Opens the Tasks home on its search for `words`, which the person typed in the system's search
  /// before choosing to go on in the app.
  func openTaskSearch(for words: String) {
    guard !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    openNavigationTarget(MobileNavigationTarget(destination: .tasks))
    pendingTaskSearch = words
  }

  /// Retire only the missing link. Leave the other tabs and their paths
  /// alone, and never guess a replacement from the previous task's title.
  func searchInsteadOfMissingTask(_ id: LorvexTask.ID, for words: String) {
    guard !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    switch selectedTab {
    case .today:
      if routePath.last == .task(id) { routePath.removeLast() }
    case .review:
      if reviewRoutePath.last == .task(id) { reviewRoutePath.removeLast() }
    case .calendar:
      if calendarRoutePath.last == .task(id) { calendarRoutePath.removeLast() }
    case .tasks: break
    }
    if selectedTaskID == id { selectedTaskID = nil }
    openTaskSearch(for: words)
  }

  /// Sets the synchronous navigation state for `route` and returns the async
  /// load the route still needs, or nil. Two routes need one: a review day,
  /// whose switch awaits the daily-review read, and an event, whose day and
  /// details are read first. Their tab is selected at once. Where each route lands is
  /// `MobileNavigationTarget.init(route:)`, so a URL (`openDeepLink`),
  /// Handoff, and Siri all open the identical entity, not just its workspace.
  /// Mirrors `AppStore.applyRouteNavigation` on macOS.
  @discardableResult
  func applyRouteNavigation(_ route: LorvexDeepLinkRoute) -> (() async -> Void)? {
    // The editor owns the shared draft until it closes. Opening a link
    // must not change either its fields or the event those fields save to.
    if case .event(let id) = route, calendarEditorOpen {
      deferredEventID = id
      return nil
    }
    if case .calendarDay(let day) = route { calendarPendingDayKey = day }
    openNavigationTarget(MobileNavigationTarget(route: route))
    switch route {
    case .review(let date):
      return { [weak self] in
        guard let self else { return }
        await self.selectReviewDay(date) { self.reviewLinkPresentationID &+= 1 }
      }
    case .event(let id):
      let request = UUID()
      calendarLinkRequest = request
      return { [weak self] in await self?.openFoundEvent(id, request: request) }
    default:
      return nil
    }
  }

  enum EventLinkFailure: Equatable {
    case missing
    case unavailable(String)
  }

  func beginCalendarEditing() {
    calendarEditorOpen = true
    calendarLinkRequest = nil
  }

  func endCalendarEditing() {
    calendarEditorOpen = false
    guard let id = deferredEventID else { return }
    deferredEventID = nil
    navigate(to: .event(id))
  }

  func clearEventLink() {
    deferredEventID = nil
    calendarLinkRequest = nil
    calendarLinkFailure = nil
    if !calendarEditorOpen { calendarLinkedEvent = nil }
  }

  private func openFoundEvent(_ id: String, request: UUID) async {
    // Two links can both lead to Calendar. Only the latest one gets to
    // choose a day, present an editor, or report a failed lookup.
    func current() -> Bool {
      calendarLinkRequest == request && selectedTab == .calendar && calendarRoutePath.isEmpty
        && !Task.isCancelled
    }
    defer { if calendarLinkRequest == request { calendarLinkRequest = nil } }
    do {
      // On a cold start the scene can still be waiting for database access.
      for _ in 0..<50 where DatabaseSuspension.isSuspended {
        guard current() else { return }
        try await Task.sleep(for: .milliseconds(100))
      }
      guard current() else { return }
      if DatabaseSuspension.isSuspended {
        calendarLinkFailure = .unavailable(id)
        return
      }
      let found = try await core.foundOccurrence(ofEvent: id, today: logicalTodayString)
      guard current() else { return }
      guard let event = found else {
        calendarLinkFailure = .missing
        return
      }
      calendarPendingDayKey = event.startDate
      prepareCalendarDraft(for: event)
      calendarLinkedEvent = event
    } catch {
      if current() { calendarLinkFailure = .unavailable(id) }
    }
  }

  /// Routes any shared `LorvexDeepLinkRoute` — URL or Handoff/Siri — through
  /// mobile navigation, running the async load `applyRouteNavigation` returns
  /// (if any) after the synchronous state change so the surface lands instantly.
  func navigate(to route: LorvexDeepLinkRoute) {
    if let load = applyRouteNavigation(route) {
      Task { await load() }
    }
  }
}
