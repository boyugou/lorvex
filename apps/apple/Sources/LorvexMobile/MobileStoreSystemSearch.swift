import LorvexCore

extension MobileStore {
  /// Brings the system's search up to date with this device's tasks, lists, habits and events.
  ///
  /// People reach that search only by leaving the app. So this runs as the app leaves the
  /// foreground, and after a sync or a write in the background. It also runs once soon after the app
  /// opened, because the first pass may have to write everything and the system is slow at times: by
  /// the time the app is left, only what changed since is still to be written. Nothing on screen
  /// waits for it. A read that fails keeps what was findable before.
  public func updateSystemSearch() async {
    await systemSearchFlight.run {
      let signpost = LorvexSignpost.begin(.spotlightReplace)
      defer { LorvexSignpost.end(signpost) }
      // At once: the system can be slow to take each of them in, and the time after leaving is short.
      async let tasks: Void = indexTasks()
      async let lists: Void = indexLists()
      async let habits: Void = indexHabits()
      async let events: Void = indexEvents()
      _ = await (tasks, lists, habits, events)
    }
  }

  private func indexTasks() async {
    guard let tasks = try? await core.loadSearchIndexTasks() else { return }
    try? await taskSearchIndexer.replaceIndexedTasks(tasks)
  }

  private func indexLists() async {
    // A launch in the background has loaded neither the lists nor the habits.
    var catalog = lists
    if catalog == nil { catalog = try? await core.loadLists() }
    guard let catalog else { return }
    try? await contentSearchIndexer.replaceIndexedLists(catalog.lists)
  }

  private func indexHabits() async {
    var tracked = habits
    if tracked == nil { tracked = try? await core.loadHabits(date: logicalTodayString) }
    guard let tracked else { return }
    try? await contentSearchIndexer.replaceIndexedHabits(tracked.habits.filter { !$0.archived })
  }

  private func indexEvents() async {
    guard let events = try? await core.findableEvents(today: logicalTodayString) else { return }
    try? await contentSearchIndexer.replaceIndexedCalendarEvents(events)
  }

  /// Removes everything the app wrote to the system's search, before its data is erased.
  func clearSystemSearch() async {
    try? await taskSearchIndexer.replaceIndexedTasks([])
    try? await contentSearchIndexer.replaceIndexedLists([])
    try? await contentSearchIndexer.replaceIndexedHabits([])
    try? await contentSearchIndexer.replaceIndexedCalendarEvents([])
  }
}
