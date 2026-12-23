import LorvexCore

extension MobileStore {
  /// The reloads after which something findable may read differently.
  private static let searchedDomains: Set<InboundReloadDomain> = [.tasks, .lists, .habits, .calendar]

  /// Brings the system's search up to date with this device's tasks, lists, habits and events.
  ///
  /// People reach that search only by leaving the app. So this runs as the app leaves the
  /// foreground, and after a sync or a write in the background, instead of after every change. A
  /// read that fails keeps what was findable before.
  public func updateSystemSearch() async {
    await updateSystemSearch(after: Self.searchedDomains)
  }

  func updateSystemSearch(after domains: Set<InboundReloadDomain>) async {
    let searched = domains.intersection(Self.searchedDomains)
    guard !searched.isEmpty else { return }
    staleSearchDomains.formUnion(searched)
    await systemSearchFlight.run {
      let signpost = LorvexSignpost.begin(.spotlightReplace)
      defer { LorvexSignpost.end(signpost) }
      let domains = staleSearchDomains
      staleSearchDomains = []
      if domains.contains(.tasks), let tasks = try? await core.loadSearchIndexTasks() {
        try? await taskSearchIndexer.replaceIndexedTasks(tasks)
      }
      if domains.contains(.lists) {
        // A launch in the background has loaded neither the lists nor the habits.
        var catalog = lists
        if catalog == nil { catalog = try? await core.loadLists() }
        if let catalog { try? await contentSearchIndexer.replaceIndexedLists(catalog.lists) }
      }
      if domains.contains(.habits) {
        var tracked = habits
        if tracked == nil { tracked = try? await core.loadHabits(date: logicalTodayString) }
        if let tracked {
          try? await contentSearchIndexer.replaceIndexedHabits(tracked.habits.filter { !$0.archived })
        }
      }
      if domains.contains(.calendar), let events = try? await core.findableEvents(today: logicalTodayString) {
        try? await contentSearchIndexer.replaceIndexedCalendarEvents(events)
      }
    }
  }

  /// Removes everything the app wrote to the system's search, before its data is erased.
  func clearSystemSearch() async {
    try? await taskSearchIndexer.replaceIndexedTasks([])
    try? await contentSearchIndexer.replaceIndexedLists([])
    try? await contentSearchIndexer.replaceIndexedHabits([])
    try? await contentSearchIndexer.replaceIndexedCalendarEvents([])
  }
}
