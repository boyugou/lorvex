import Foundation
import LorvexCore

extension MobileStore {
  public func selectTask(_ id: LorvexTask.ID?) {
    selectedTaskID = id
  }

  public func selectHabit(_ id: LorvexHabit.ID?) {
    selectedHabitID = id
  }

  public func selectMemoryEntry(_ id: MemoryEntry.ID?) {
    selectedMemoryKey = id
  }

  /// The `.onOpenURL` entry point for every external / system-delivered URL
  /// (custom-scheme links, widgets, notification taps that ask the system to
  /// open a URL). Parses through the shared `LorvexDeepLinkRoute` resolver —
  /// the same parser Handoff and Spotlight use — so a task/list/habit/review
  /// URL reaches ``navigate(to:)`` regardless of which surface delivered it.
  public func openDeepLink(_ url: URL) {
    guard let route = LorvexDeepLinkRoute(url: url) else { return }
    navigate(to: route)
  }

  /// Opens capture from the visible list when the entry point belongs to the
  /// app's navigation. A retained draft keeps the destination it opened with.
  public func openCaptureFromCurrentScope() {
    guard !isPresentingCapture else { return }
    if !captureDraft.hasContent {
      let path = selectedTab == .tasks ? tasksRoutePath : selectedTab == .today ? routePath : []
      if case .tasksScope(let scope)? = path.last, let id = scope.listID,
        lists?.lists.contains(where: { $0.id == id && !$0.isArchived && !$0.isInbox }) == true
      {
        captureDraft.defaultListID = id
      } else {
        captureDraft.defaultListID = nil
      }
    }
    isPresentingCapture = true
  }

  /// A Today or list shortcut never redirects an unfinished draft.
  var canStartScopedCapture: Bool {
    !isPresentingCapture && !isCapturing && !captureDraft.hasContent
  }

  /// The Tasks invitation can also reopen a draft. Never fill in example
  /// text over notes, a retained list, or a date chosen in the sheet.
  func openFirstTaskCapture() {
    guard !isPresentingCapture, !isCapturing else { return }
    if captureDraft == MobileCaptureDraft() { captureDraft = .example }
    isPresentingCapture = true
  }

  func openCaptureForToday() {
    guard canStartScopedCapture,
      let day = PlannedDayBridge.storageDate(forLogicalDay: logicalTodayString)
    else { return }
    captureDraft = MobileCaptureDraft(forToday: day)
    isPresentingCapture = true
  }

  func openCapture(in list: LorvexList) {
    guard canStartScopedCapture,
      let destination = lists?.lists.first(where: { $0.id == list.id && !$0.isArchived })
    else { return }
    captureDraft.defaultListID = destination.isInbox ? nil : destination.id
    isPresentingCapture = true
  }

  /// Applies a Home Screen / Dock quick action to the running mobile UI.
  ///
  /// `.quickCapture` presents the capture sheet immediately — matching the
  /// action's label and the macOS Quick Capture window — rather than merely
  /// navigating. Every other action routes through its deep link to the
  /// corresponding tab or destination.
  public func performQuickAction(_ action: LorvexQuickAction) {
    switch action {
    case .quickCapture:
      guard !isPresentingCapture else { return }
      if !captureDraft.hasContent { captureDraft.defaultListID = nil }
      isPresentingCapture = true
    case .openToday:
      openDeepLink(action.deepLinkURL)
    }
  }

  /// A link owns its destination stack, including a jump to that tab's root.
  /// Keep other tabs where the user left them. The open list also determines
  /// where Capture will save a task when they return.
  public func openNavigationTarget(_ target: MobileNavigationTarget) {
    clearEventLink()
    selectedTab = target.selectedTab
    switch target.selectedTab {
    case .today: routePath = target.path
    case .tasks: tasksRoutePath = target.path
    case .calendar: calendarRoutePath = target.path
    case .review: reviewRoutePath = target.path
    }
    for route in target.path {
      switch route {
      case .task(let id): selectedTaskID = id
      case .habit(let id): selectedHabitID = id
      default: break
      }
    }
  }

  /// Opens a destination. Tab destinations select their tab (Lists is the
  /// Tasks home itself). Habits, Memory, and Settings are secondary workspaces
  /// pushed onto their hosting tab's stack (Habits and Memory on Tasks, where
  /// the Tasks home's rows lead; Settings on Today).
  public func openWorkspaceDestination(_ destination: MobileDestination) {
    switch destination {
    case .tasks, .lists:
      openPrimaryShortcutTab(.tasks)
    case .calendar:
      openPrimaryShortcutTab(.calendar)
    case .review:
      openPrimaryShortcutTab(.review)
    case .habits, .memory:
      openNavigationTarget(.init(selectedTab: .tasks, path: [.workspace(destination)]))
    case .settings:
      openNavigationTarget(.init(selectedTab: .today, path: [.workspace(destination)]))
    }
  }

  public func openTaskRouteOnCurrentStack(_ id: LorvexTask.ID) {
    selectedTaskID = id
    pushOnCurrentStack(.task(id))
  }

  func openCaptureReceipt(_ receipt: MobileCaptureReceipt) {
    guard captureReceipt?.id == receipt.id else { return }
    captureReceipt = nil
    if receipt.entries.count == 1 {
      openTaskRouteOnCurrentStack(receipt.id)
    } else {
      pushOnCurrentStack(.capturedTasks(receipt))
    }
  }

  /// The task list nearest the top of the visible stack. A list's page stays
  /// under the page of its completed tasks, and only one of them may show and
  /// change the task that is selected.
  var frontmostTasksScope: MobileTasksScope? {
    for case .tasksScope(let scope) in visiblePath.reversed() { return scope }
    return nil
  }

  /// Whether the visible stack ends in a task's own page. The selected task is
  /// the one of that page then, whatever lists lie under it or have just closed.
  var showsTaskPage: Bool {
    if case .task? = visiblePath.last { true } else { false }
  }

  private var visiblePath: [MobileRoute] {
    switch selectedTab {
    case .today: routePath
    case .tasks: tasksRoutePath
    case .calendar: calendarRoutePath
    case .review: reviewRoutePath
    }
  }

  private func pushOnCurrentStack(_ route: MobileRoute) {
    switch selectedTab {
    case .today: routePath.append(route)
    case .tasks: tasksRoutePath.append(route)
    case .calendar: calendarRoutePath.append(route)
    case .review: reviewRoutePath.append(route)
    }
  }

  /// Push a list's screen onto the active tab's stack rather than switching
  /// tabs.
  public func openListRouteOnCurrentStack(_ id: LorvexList.ID) {
    openTasksScopeOnCurrentStack(.list(id))
  }

  /// Push a page of tasks onto the active tab's stack. Only the Tasks and Today
  /// stacks show lists; on the other tabs the push is skipped.
  func openTasksScopeOnCurrentStack(_ scope: MobileTasksScope) {
    switch selectedTab {
    case .today, .tasks: pushOnCurrentStack(.tasksScope(scope))
    case .calendar, .review: break
    }
  }

  /// Applies the one request a system intent left for the app: a quick action
  /// (the Quick Capture control presents the capture sheet), a task, or a
  /// destination.
  public func applyPendingIntentHandoff() {
    if let action = MobileIntentHandoff.consumeQuickAction() {
      performQuickAction(action)
      return
    }
    guard let target = MobileIntentHandoff.consumeNavigationTarget() else { return }
    openNavigationTarget(target)
  }
}
