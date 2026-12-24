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
  /// People reach that search only by leaving the app. So this runs as the app leaves the
  /// foreground, and after a sync or a write in the background. It also runs once soon after the app
  /// opened, because the first pass may have to write everything and the system is slow at times: by
  /// the time the app is left, only what changed since is still to be written. Nothing on screen
  /// waits for it. A read that fails keeps what was findable before.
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

  enum SearchCleanupFailure: Error { case unresponsive }

  /// A previous publication or a system deletion can stop answering. Bound the
  /// entire preflight, including the wait for old work. Only the caller can
  /// erase storage, so a late reply cannot turn a refusal into an erase.
  ///
  /// A busy system has taken half a minute for one answer, and the erase is
  /// refused at the deadline, so it leaves room for that.
  func clearSystemSearch(deadline: Duration = .seconds(90)) async throws {
    let (result, completion) = AsyncThrowingStream<Void, Error>.makeStream()
    let cleanup = Task {
      do {
        await searchUpdates.waitForCurrentUpdates()
        try Task.checkCancellation()
        // The four domains have independent system indexes. Once prior work
        // has drained, one slow response needn't postpone the other requests.
        // The wipe waits until nothing of the four can be found.
        async let tasks: Void = taskSearchIndexer.replaceIndexedTasks([])
        async let lists: Void = contentSearchIndexer.replaceIndexedLists([])
        async let habits: Void = contentSearchIndexer.replaceIndexedHabits([])
        async let events: Void = contentSearchIndexer.replaceIndexedCalendarEvents([])
        _ = try await (tasks, lists, habits, events)
        try Task.checkCancellation()
        try await taskSearchIndexer.waitUntilErased()
        try await contentSearchIndexer.waitUntilErased()
        completion.finish()
      } catch {
        completion.finish(throwing: error)
      }
    }
    let timer = Task {
      do { try await Task.sleep(for: deadline) } catch { return }
      completion.finish(throwing: SearchCleanupFailure.unresponsive)
    }
    defer {
      timer.cancel()
      cleanup.cancel()
    }
    var iterator = result.makeAsyncIterator()
    _ = try await iterator.next()
    try Task.checkCancellation()
  }
}
