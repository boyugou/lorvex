import LorvexCore

/// A second pass should queue only behind writes to the same index. In
/// particular, the calendar may still be publishing at launch when a person
/// saves a task and leaves the app to look for it on the Home Screen.
@MainActor
struct MobileSearchUpdates {
  let tasks = RefreshSingleFlight<Void>()
  let lists = RefreshSingleFlight<Void>()
  let habits = RefreshSingleFlight<Void>()
  let events = RefreshSingleFlight<Void>()

  /// Reset has already stopped new publishers. Let all old writes finish
  /// before clearing even the first index.
  func waitForCurrentUpdates() async {
    for update in [tasks, lists, habits, events] {
      await update.waitForCurrentRun()
    }
  }
}

extension MobileStore {
  /// Brings the system's search up to date with this device's tasks, lists, habits and events.
  ///
  /// Launch, backgrounding and sync reconcile all four domains. A failed read
  /// keeps what was findable before.
  public func updateSystemSearch() async {
    guard !isLocalDataResetRunning else { return }
    let signpost = LorvexSignpost.begin(.spotlightReplace)
    defer { LorvexSignpost.end(signpost) }
    async let tasks: Void = publish(searchUpdates.tasks, indexTasks)
    async let lists: Void = publish(searchUpdates.lists, indexLists)
    async let habits: Void = publish(searchUpdates.habits, indexHabits)
    async let events: Void = publish(searchUpdates.events, indexEvents)
    _ = await (tasks, lists, habits, events)
  }

  /// Give Search a head start before someone goes Home. Use the same
  /// serialized, reset-aware writer as a full reconciliation. The caller
  /// never waits for Spotlight or for another write already in progress.
  func scheduleTaskSearchUpdate() {
    guard !isLocalDataResetRunning, !(taskSearchIndexer is NoopTaskSearchIndexer) else { return }
    if searchUpdates.tasks.isRunning {
      searchUpdates.tasks.requestRerun()
      return
    }
    Task { [weak self] in
      guard let self else { return }
      await self.publish(self.searchUpdates.tasks, self.indexTasks)
    }
  }

  private func publish(_ update: RefreshSingleFlight<Void>, _ write: @MainActor () async -> Void) async {
    await update.run {
      guard !isLocalDataResetRunning else { return }
      await write()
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

  /// Empties the system's search before an erase, and says whether nothing of it can be found any
  /// more. The wait for old work counts toward the deadline too.
  func clearSystemSearch(deadline: Duration = .seconds(20)) async -> Bool {
    await SystemSearchCleanup.run(deadline: deadline) { [self] in
      await searchUpdates.waitForCurrentUpdates()
      try Task.checkCancellation()
      // The four domains have independent system indexes. Once prior work
      // has drained, one slow response needn't postpone the other requests.
      async let tasks: Void = taskSearchIndexer.replaceIndexedTasks([])
      async let lists: Void = contentSearchIndexer.replaceIndexedLists([])
      async let habits: Void = contentSearchIndexer.replaceIndexedHabits([])
      async let events: Void = contentSearchIndexer.replaceIndexedCalendarEvents([])
      _ = try await (tasks, lists, habits, events)
      try Task.checkCancellation()
      try await taskSearchIndexer.waitUntilErased()
      try await contentSearchIndexer.waitUntilErased()
    }
  }
}
