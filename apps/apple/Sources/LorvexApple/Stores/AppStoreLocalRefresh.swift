import LorvexCore

/// What the next local pass reads: every surface, or those that show what
/// committed writes changed.
enum LocalRefresh: Equatable {
  case everything
  case changes(LocalChangeScope)

  func merged(with other: Self) -> Self {
    switch (self, other) {
    case (.everything, _), (_, .everything): .everything
    case (.changes(let scope), .changes(let added)): .changes(scope.merged(with: added))
    }
  }
}

extension AppStore {
  /// Reads again the surfaces that show a committed write, or every surface
  /// when `scope` is nil.
  func refreshAfterDatabaseChange(_ scope: LocalChangeScope?) async {
    guard !isLocalFactoryResetRunning else { return }
    // A failed refresh may have left any surface empty.
    if let scope, surfacedRefreshFailureMessage == nil {
      await runLocalPass(.changes(scope))
    } else {
      await runLocalPass(.everything)
    }
  }

  /// Runs `request` under the refresh single-flight. A request made while a
  /// pass runs joins the ones waiting for the trailing pass, so an older read
  /// never lands after a newer one.
  func runLocalPass(_ request: LocalRefresh) async {
    addToNextLocalPass(request)
    await refreshFlight.run(body: { await performNextLocalPass() })
  }

  /// Arms a trailing pass of the refresh that is running.
  func requestLocalPassRerun(_ request: LocalRefresh) {
    addToNextLocalPass(request)
    refreshFlight.requestRerun()
  }

  private func addToNextLocalPass(_ request: LocalRefresh) {
    nextLocalPass = nextLocalPass?.merged(with: request) ?? request
  }

  private func performNextLocalPass() async {
    let request = nextLocalPass ?? .everything
    nextLocalPass = nil
    switch request {
    case .everything:
      await performLocalRefresh()
    case .changes(let scope):
      await performSelectiveInboundReload(scope.domains)
      if scope.changesSearchedContent { await reindexContentForSpotlight() }
    }
  }

  /// Whether a committed write reaches this store again as a change signal,
  /// whose pass republishes the reminders, the widget and the badge.
  var receivesOwnWrites: Bool {
    !lifetimeObserverTasks.isEmpty && DatabaseChangeSignal.postsInProcessOnWrite
  }
}
