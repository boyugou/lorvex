import Foundation
import LorvexCore

extension AppStore {
  /// Keep a single request for the surface the dispatcher navigated to.
  /// A delayed mount or a later return to this page must not replay it.
  func requestQuickAddFocus() {
    pendingQuickAddFocus =
      selection == .today
      ? .today : taskWorkspaceListScopeID.map(InlineCaptureDestination.list) ?? .inbox
    quickAddFocusToken &+= 1
  }

  func claimQuickAddFocus(_ token: Int, draft: InlineCaptureDraft) -> Bool {
    guard token == quickAddFocusToken, let destination = pendingQuickAddFocus,
      inlineDraft(for: destination) === draft
    else { return false }
    pendingQuickAddFocus = nil
    return true
  }

  /// Global quick capture from the command palette and the menu bar: get the
  /// thought out of the user's head and into the default list (the Inbox unless
  /// the user chose another), then leave them exactly where they were.
  ///
  /// The line is read like every other capture line (``captureParse(_:)``): a
  /// day, a time, a length, `#list`, tags, a priority, or a repeat written in
  /// it becomes the task's field and leaves its title. A line that names no day
  /// stays undated, and one with only a clock time is planned for today at that
  /// time. A day surface only means something if everything on it was actually
  /// committed to, so stamping every stray thought with today's date would
  /// refill the day with untriaged noise; the Today quick-add row, which does
  /// mean "today", uses `createInlineTask(_:destination:)` with `.today`.
  ///
  /// Because the new row may be invisible from wherever capture fired, the toast
  /// is the confirmation — this path neither navigates nor selects.
  ///
  /// Lines captured back to back all land, in order, and never wait on the busy
  /// flag the list and habit sheets share, so a capture typed while one of
  /// those saves is not lost. The fan-out that follows (Spotlight, reminders,
  /// badge, widget, one sync cycle) runs after the confirmation; a slow cycle
  /// never holds the capture field.
  @discardableResult
  func captureLine(
    _ line: String, keepOriginalTitle: Bool = false,
    corrections: LorvexCaptureCorrections = .init()
  ) async -> Bool {
    switch await commitCapture(line, keepOriginalTitle: keepOriginalTitle, corrections: corrections) {
    case nil:
      return false
    case .failure(let error)?:
      await presentUserFacingError(error)
      return false
    case .success(let receipt)?:
      toastMessage = Self.captureToastMessage(count: 1, listName: receipt.listName)
      await publishAfterTaskCreate()
      return true
    }
  }

  /// Where a global capture landed.
  struct CaptureReceipt: Equatable {
    /// The shown name of the list the task was filed in.
    var listName: String
  }

  /// The write of ``captureLine(_:)``, without the toast and the
  /// fan-out: the line is read, the task is created and shown in the surfaces
  /// that list it, and the capture feedback plays. A caller with its own
  /// confirmation, such as the Quick Capture window, shows it as soon as this
  /// returns, then runs ``publishAfterTaskCreate()`` on its own time. Returns
  /// nil for a blank line, and otherwise where the task landed or why the
  /// write failed. A failure is not presented: the caller shows it, in the
  /// shared alert or in a window of its own.
  func commitCapture(
    _ line: String, keepOriginalTitle: Bool = false,
    corrections: LorvexCaptureCorrections = .init()
  ) async
    -> Result<CaptureReceipt, any Error>?
  {
    guard let trimmed = line.trimmedNilIfEmpty else { return nil }
    let result = await commitSerialized(
      trimmed, destination: .inbox, keepOriginalTitle: keepOriginalTitle, corrections: corrections)
    return result.map { task in
      feedbackProvider.playFeedback(.captureSubmitted)
      return CaptureReceipt(listName: listDisplayName(task.listID))
    }
  }

  /// Confirmation for a capture that lands out of sight: the created count and
  /// the shown name of the list it landed in, pluralized through the catalog
  /// rather than a call-site branch.
  static func captureToastMessage(count: Int, listName: String) -> String {
    String(
      localized: "capture.toast.list",
      defaultValue: "Captured \(count) tasks to \(listName).",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }

  /// Read a quick-add line against the user's lists and the logical today, the
  /// same parse the row previews while the user types and the one
  /// `createInlineTask(_:destination:)` and `captureLine(_:)` commit.
  func captureParse(_ text: String) -> LorvexCaptureParse {
    LorvexCaptureParser.parse(
      text,
      lists: orderedLists.map(LorvexCaptureParser.ListOption.init(list:)),
      today: logicalTodayDateString)
  }

  /// Create a task from an inline quick-add line without leaving the surface
  /// the user is typing in. Confirm inside the originating field because
  /// the new row may belong to another day, list or folded section.
  ///
  /// The line is parsed first ("Call the caterer tomorrow 3pm 20 min
  /// #offsite"). `destination` is where the task lands when the line names no
  /// place of its own: Today plans it for the logical today, a list files it
  /// there, the inbox leaves it undated. A day or `#list` written in the line
  /// overrides that default, a clock time with no day plans the task for
  /// today, and the typed line is kept as the task's raw input whenever
  /// it carried details.
  ///
  /// Lines typed back to back all land, in order: each commit (the write plus
  /// the reads that show the row) waits for the one before it instead of being
  /// dropped by a busy flag, so the row stays enabled and focused throughout. The fan-out (Spotlight, reminders, badge,
  /// widget, one sync cycle) runs after the commit and never gates the next
  /// line.
  ///
  /// Returns whether the task was created. `false` means a blank line or a
  /// failed write (the error has already been presented), so the row can put
  /// the line back instead of losing it.
  @discardableResult
  func createInlineTask(
    _ text: String, destination: InlineCaptureDestination, keepOriginalTitle: Bool = false,
    corrections: LorvexCaptureCorrections = .init()
  ) async -> Bool {
    guard let trimmed = text.trimmedNilIfEmpty else { return false }
    let draft = inlineDraft(for: destination)
    let id = draft.beginCapture()
    switch await commitSerialized(
      trimmed, destination: destination, keepOriginalTitle: keepOriginalTitle, corrections: corrections)
    {
    case .failure(let error):
      await presentUserFacingError(error)
      return false
    case .success(let task):
      // A stale list catalog must never turn an explicit destination into Inbox.
      let listName: String?
      if let list = taskOwningList(task) {
        listName = taskListDisplayName(list)
      } else if task.listID == nil || task.listID == LorvexListNaming.inboxID {
        listName = LorvexListNaming.localizedInboxName
      } else {
        listName = selectedListDetail?.list.id == task.listID ? selectedListDetail?.list.displayName : nil
      }
      draft.confirm(task, listName: listName, for: id)
    }
    feedbackProvider.playFeedback(.captureSubmitted)
    await publishAfterTaskCreate()
    return true
  }

  /// Commit `trimmed` after every capture line committed before it, so lines
  /// typed back to back land in the order they were entered. Returns the
  /// created task, or why the write failed, which it does not present.
  private func commitSerialized(
    _ trimmed: String, destination: InlineCaptureDestination, keepOriginalTitle: Bool,
    corrections: LorvexCaptureCorrections
  ) async -> Result<LorvexTask, any Error> {
    let previous = inlineCaptureCommitTail
    let commit = Task { @MainActor in
      await previous?.value
      return await self.commitInlineTask(
        trimmed, destination: destination, keepOriginalTitle: keepOriginalTitle, corrections: corrections)
    }
    inlineCaptureCommitTail = Task { @MainActor in _ = await commit.value }
    return await commit.value
  }

  /// Write one capture line and reload the surfaces that show it. Returns the
  /// created task, or why the write failed, which it does not present. The
  /// reload after the write is best effort. Parsing happens here, after any
  /// earlier commit, so a `#list` naming a list created a moment ago resolves.
  private func commitInlineTask(
    _ trimmed: String, destination: InlineCaptureDestination, keepOriginalTitle: Bool,
    corrections: LorvexCaptureCorrections
  ) async -> Result<LorvexTask, any Error> {
    let original = keepOriginalTitle ? LorvexCaptureParser.plainTitle(trimmed) : captureParse(trimmed)
    let parse = corrections.resolved(original, logicalDay: logicalTodayDateString)
    let result: Result<LorvexTask, any Error>
    do {
      var draft = TaskCreateDraft(title: parse.title)
      draft.priority = parse.priority ?? draft.priority
      draft.estimatedMinutes = parse.estimatedMinutes
      draft.tags = parse.tags.isEmpty ? nil : parse.tags
      draft.rawInput = parse.hasDetails ? trimmed : nil
      draft.listID = parse.listID
      if case .list(let listID) = destination, draft.listID == nil { draft.listID = listID }
      if let offset = parse.resolvedPlannedDayOffset {
        draft.plannedDate = try storageDate(daysFromLogicalToday: offset)
      } else if destination == .today, original.resolvedPlannedDayOffset == nil {
        draft.plannedDate = try storageDate(daysFromLogicalToday: 0)
      }
      draft.plannedTime = parse.plannedTime
      if let offset = parse.resolvedDueDayOffset {
        draft.dueDate = try storageDate(daysFromLogicalToday: offset)
      }
      draft.recurrence = parse.recurrence
      result = .success(try await core.createTask(draft))
    } catch {
      result = .failure(error)
    }
    if case .success = result { await reloadAfterTaskCreation() }
    return result
  }

  func addTaskForToday(_ title: String) async throws {
    _ = try await createPlannedTask(
      TaskCreateDraft(title: title, plannedDate: try storageDate(daysFromLogicalToday: 0)))
  }

  func createPlannedTask(_ draft: TaskCreateDraft) async throws -> LorvexTask {
    let task = try await core.createTask(draft)
    await reloadAfterTaskCreation()
    await reloadReviewEvidenceIfShown()
    feedbackProvider.playFeedback(.captureSubmitted)
    await publishAfterTaskCreate()
    return task
  }

  func dismissTaskSuggestions(ids: Set<String>) async -> Bool {
    do {
      try await core.dismissTaskSuggestions(ids: ids)
    } catch {
      await presentUserFacingError(error)
      return false
    }
    today.suggestions.removeAll { ids.contains($0.id) }
    await reconcileAfterCommittedMutation(source: "macos.suggestion.dismiss") {
      today = try await core.loadToday()
    }
    return true
  }

  enum SuggestionOutcome { case added(LorvexTask), resolved, stale, failed, compare(TaskSuggestionMatch) }

  func resolveTaskSuggestion(id: String, decision: TaskSuggestionDecision) async -> SuggestionOutcome {
    let detail = taskDetailReloadSnapshot()
    let created: LorvexTask?
    do {
      created = try await core.resolveTaskSuggestion(id: id, decision: decision)
    } catch let match as TaskSuggestionMatch {
      return .compare(match)
    } catch {
      await presentUserFacingError(error)
      return .failed
    }
    today.suggestions.removeAll { $0.id == id }
    guard let created else {
      await reconcileAfterCommittedMutation(source: "macos.suggestion.resolve") {
        today = try await core.loadToday()
      }
      return decision == .dismiss ? .resolved : .stale
    }
    if decision == .applyDeadline {
      let preserve = dirtyTaskIDToPreserve(after: detail)
      replaceTask(created)
      if selectedTaskID == created.id && preserve == nil { syncSelectedTaskDraft(force: true) }
    } else {
      feedbackProvider.playFeedback(.captureSubmitted)
    }
    await reloadAfterTaskCreation()
    await publishAfterTaskCreate()
    return decision == .applyDeadline ? .resolved : .added(created)
  }

  private func reloadAfterTaskCreation() async {
    await reconcileAfterCommittedMutation(source: "macos.task.create_inline.reconcile") {
      today = try await core.loadToday()
      lists = try await core.loadLists()
      // A planned task also lands in the calendar's scheduled lane.
      try await refreshCurrentCalendarTimeline()
      try await loadSelectedListDetail()
      try await reloadTaskWorkspaceIfLoadedReportingFailure()
    }
  }

  /// The fan-out a durable task create owes the rest of the system: the
  /// Spotlight index, reminders, the badge, the widget snapshot, and one sync
  /// cycle. Awaiting it means the local surfaces reflect the caller's write;
  /// the index write and the sync cycle it starts run on without being awaited
  /// (``republishSurfacesAfterLocalMutation()``). A create that lands while a
  /// pass is in flight coalesces into one trailing pass rather than running a
  /// second reminder re-plan against the same notification center.
  func publishAfterTaskCreate() async {
    await taskCreateFanOutFlight.run {
      updateSystemSearch([.tasks])
      await republishSurfacesAfterLocalMutation()
    }
  }
}

/// Where an inline quick-add line lands when the line itself names no day or
/// list: the surface the row sits on decides.
enum InlineCaptureDestination: Hashable {
  /// Planned for the logical today (the Today page).
  case today
  /// Filed in one list (a list page or a list-scoped task workspace).
  case list(LorvexList.ID)
  /// Undated, in the default list (the unscoped task workspace).
  case inbox
}
