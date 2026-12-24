import LorvexCore

extension MobileStore {
  /// Re-read a routed task even when an older copy is already cached. A route
  /// refresh driven by ``taskWorkspaceRevision`` uses this to adopt peer/MCP
  /// edits; a confirmed deletion evicts every cached copy so the route can move
  /// to its not-found state. Transient failures keep the last-good UI and surface
  /// the error instead of masquerading as a deletion.
  @discardableResult
  public func refreshTaskForRoute(_ id: LorvexTask.ID) async -> Bool {
    let result = await readRoutedTask(id)
    return result == .loaded || resolveTask(id) != nil
  }

  enum TaskRouteRead { case loaded, missing, failed, interrupted }

  func readRoutedTask(_ id: LorvexTask.ID) async -> TaskRouteRead {
    guard !Task.isCancelled, !DatabaseSuspension.isSuspended else { return .interrupted }
    do {
      let current = try await core.loadTask(id: id)
      guard !Task.isCancelled else { return .interrupted }
      replaceKnownTask(current)
      return .loaded
    } catch {
      // A widget link can arrive while iOS is bringing the scene to the
      // foreground. A read interrupted by suspension or cancelled by a
      // newer route read does not describe a failure of the requested task.
      guard !Task.isCancelled, !DatabaseSuspension.isSuspended, !(error is CancellationError)
      else { return .interrupted }
      if case .taskNotFound? = error as? LorvexCoreError {
        evictKnownTask(id)
        return .missing
      }
      await presentUserFacingError(error)
      return .failed
    }
  }

  private func evictKnownTask(_ id: LorvexTask.ID) {
    taskCache[id] = nil
    snapshot.today.inProgressTasks.removeAll { $0.id == id }
    snapshot.today.tasks.removeAll { $0.id == id }
    calendarScheduledTasks.removeAll { $0.id == id }
    if selectedTaskID == id { selectedTaskID = nil }
  }
}
