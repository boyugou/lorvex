import LorvexCore

extension MobileStore {
  /// Brings the system's search up to date with this device's tasks, lists, habits and events.
  ///
  /// People reach that search only by leaving the app. So this runs as the app leaves the
  /// foreground, and after a sync or a write in the background. Nothing on screen waits for it: the
  /// system can take many seconds to answer. A read that fails keeps what was findable before.
  public func updateSystemSearch() async {
    await systemSearchFlight.run {
      let signpost = LorvexSignpost.begin(.spotlightReplace)
      defer { LorvexSignpost.end(signpost) }
      if let tasks = try? await core.loadSearchIndexTasks() {
        try? await taskSearchIndexer.replaceIndexedTasks(tasks)
      }
      // A launch in the background has loaded neither the lists nor the habits.
      var catalog = lists
      if catalog == nil { catalog = try? await core.loadLists() }
      if let catalog { try? await contentSearchIndexer.replaceIndexedLists(catalog.lists) }
      var tracked = habits
      if tracked == nil { tracked = try? await core.loadHabits(date: logicalTodayString) }
      if let tracked {
        try? await contentSearchIndexer.replaceIndexedHabits(tracked.habits.filter { !$0.archived })
      }
      if let events = try? await core.findableEvents(today: logicalTodayString) {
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
