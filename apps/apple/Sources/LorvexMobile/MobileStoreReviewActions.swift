import Foundation
import LorvexCore
import SwiftUI

extension MobileStore {
  func arrangeReviewTasks(
    _ tasks: [ReviewTaskSummary], reviewedOn day: String,
    destination: ReviewTaskDestination, tomorrow: String, onCommitted: @MainActor () -> Void = {}
  ) async {
    guard day == logicalTodayString, selectedReviewDate == day else { return }
    await performTaskArrangement(tasks, destination: destination, tomorrow: tomorrow, onCommitted: onCommitted) {
      try await self.core.arrangeReviewTasks(tasks, reviewedOn: day, destination: destination)
    }
  }

  func moveTodayOverflow(
    _ tasks: [ReviewTaskSummary], on day: String, tomorrow: String, onCommitted: @MainActor () -> Void = {}
  ) async {
    guard day == logicalTodayString else { return }
    await performTaskArrangement(tasks, destination: .day(tomorrow), tomorrow: tomorrow, onCommitted: onCommitted) {
      try await self.core.moveTodayOverflow(tasks, on: day)
    }
  }

  private func performTaskArrangement(
    _ tasks: [ReviewTaskSummary], destination: ReviewTaskDestination, tomorrow: String,
    onCommitted: @MainActor () -> Void, move: () async throws -> [ReviewTaskChange]
  ) async {
    _ = await mutateTaskReturningToday(affectedIDs: tasks.map(\.id)) {
      let changes = try await move()
      if !changes.isEmpty {
        offerPlanUndo(changes, message: MobileReviewCalmCopy.moved(to: destination, tomorrow: tomorrow))
        feedbackProvider.playFeedback(.taskDeferred)
      }
      onCommitted()
      if let skipped = ReviewTaskChange.unmovedNotice(for: tasks, changes: changes) { errorMessage = skipped }
      return await todayAfterCommittedMutation(source: "review.plan.today")
    }
  }

  func offerPlanUndo(_ changes: [ReviewTaskChange], message: String, isSchedule: Bool = false) {
    offerUndo(message, isSchedule: isSchedule) { [weak self] in
      guard let self else { return }
      _ = await self.mutateTaskReturningToday(affectedIDs: changes.map(\.id)) {
        try await self.core.restoreReviewTasks(changes, undo: true)
        return await self.todayAfterCommittedMutation(source: "review.plan.today")
      }
    }
  }

  public var selectedReviewDayIsEditable: Bool {
    selectedReviewDate == logicalTodayString
      || (editingPastReviewDate == selectedReviewDate
        && DailyReviewEntry.canEdit(on: selectedReviewDate, today: logicalTodayString))
  }

  /// A tap belongs to the day the habit was drawn for, even if navigation
  /// changes the selection before the button's task runs.
  func checkInReviewHabit(_ habit: LorvexHabit, on date: String) async -> Bool {
    guard date == selectedReviewDate, selectedReviewDayIsEditable, reviewDraftDate == date else { return false }
    return await checkInHabit(habit, on: date)
  }

  /// Share precisely the fields on screen, even before the next autosave.
  var selectedDailyReviewShareText: String? {
    guard !isLoadingDailyReviewDraft, reviewDraftDate == selectedReviewDate else { return nil }
    let fields =
      selectedReviewDayIsEditable
      ? dailyReviewDraft
      : MobileDailyReviewDraft(
        review: dailyReview.flatMap { $0.date == selectedReviewDate ? $0 : nil })
    return MobileShareText.dailyReview(date: selectedReviewDate, fields: fields)
  }

  var recentReviewDates: [String] { DailyReviewEntry.recentDates(through: logicalTodayString) }

  /// Loads the selected day's review and evidence for the page. A day the page
  /// has nothing for yet shows the loading state until its read commits, and the
  /// fields then take exactly what the review holds. A reload of the day the page
  /// already shows, as when the Review tab is entered again, keeps the fields on
  /// screen and adopts the read the way a refresh does: no loading skeleton, the
  /// scroll position survives, and text typed during the read stays. A newer
  /// load supersedes an older one.
  public func loadDailyReviewDraft() async {
    reviewDraftLoadToken &+= 1
    let token = reviewDraftLoadToken
    let loadingDate = selectedReviewDate
    let reviewBeforeRead = dailyReview
    let hadDraftForDate = reviewDraftDate == loadingDate
    if !hadDraftForDate { isLoadingDailyReviewDraft = true }
    defer {
      if token == reviewDraftLoadToken { isLoadingDailyReviewDraft = false }
    }
    do {
      let loadedReview = try await core.loadDailyReview(date: loadingDate)
      guard token == reviewDraftLoadToken, selectedReviewDate == loadingDate else { return }
      if hadDraftForDate {
        if DailyReviewEntry.canAdoptRead(loadedReview, over: dailyReview, startedFrom: reviewBeforeRead) {
          adoptLoadedDailyReview(loadedReview, readFor: loadingDate)
        }
      } else if reviewDraftDate != loadingDate {
        // A sync that already installed this day's entry has a newer read.
        dailyReview = loadedReview
        dailyReviewDraft = MobileDailyReviewDraft(review: loadedReview)
      }
      reviewDraftDate = loadingDate
      isLoadingDailyReviewDraft = false

      // Writing can start as soon as the entry arrives. A later task read
      // only owns the activity list, including if the user has already typed.
      let loadedEvidence = try await core.loadDaySummary(date: loadingDate)
      guard token == reviewDraftLoadToken, selectedReviewDate == loadingDate else { return }
      dayReviewEvidence = loadedEvidence
    } catch {
      guard token == reviewDraftLoadToken, selectedReviewDate == loadingDate else { return }
      await presentUserFacingError(error)
    }
  }

  /// Re-read the review's task lists once a task changed: the day's done and
  /// still-open tasks and the week's overdue and pushed ones, so both review
  /// pages follow a change made anywhere, their own rows included. A list the
  /// review has not loaded yet stays unloaded; a read that fails, or lands
  /// after the review moved to another day or week, keeps what is shown.
  func reloadReviewEvidenceAfterTaskMutation() async {
    if dayReviewEvidence != nil {
      let loadingDate = selectedReviewDate
      if let loaded = try? await core.loadDaySummary(date: loadingDate),
        selectedReviewDate == loadingDate
      {
        lorvexAnimated(LorvexDesign.Motion.quick) { dayReviewEvidence = loaded }
      }
    }
    if snapshot.weeklyReview != nil {
      let loadingAnchor = weeklyReviewAnchor
      if let loaded = try? await core.getWeeklyReviewSnapshot(weekOf: loadingAnchor),
        weeklyReviewAnchor == loadingAnchor
      {
        lorvexAnimated(LorvexDesign.Motion.quick) { snapshot.weeklyReview = loaded }
      }
    }
  }

  public func selectReviewDay(_ date: String, forEditing: Bool = false, onSelect: () -> Void = {}) async {
    if forEditing, !DailyReviewEntry.canEdit(on: date, today: logicalTodayString) { return }
    reviewDaySelectionID &+= 1
    let request = reviewDaySelectionID
    pendingReviewDate = date
    defer { if request == reviewDaySelectionID { pendingReviewDate = nil } }
    // A body-only edit (mood / energy / wins / blockers / learnings with no
    // summary) is a valid, savable review, so it never holds the user on the
    // current day. A write that fails does: the review stays on its day with the
    // text intact and the error shown, instead of the next day's load replacing
    // text that was never saved.
    guard await finishDailyReviewEdits(), request == reviewDaySelectionID, !Task.isCancelled else { return }
    editingPastReviewDate = forEditing && date != logicalTodayString ? date : nil
    selectedReviewDate = date
    pendingReviewDate = nil
    // The destination owns its loading and retry UI. Move there once the previous
    // draft is safe, even while the new day's entry and activity are still on disk.
    onSelect()
    await loadDailyReviewDraft()
  }

  /// Repeated taps during a save advance from the requested day, while the
  /// editor stays on the original date until the save succeeds.
  func stepReviewDay(by days: Int) async {
    let start = pendingReviewDate ?? selectedReviewDate
    guard let day = LorvexDateFormatters.ymdUTCAddingDays(start, days: days) else { return }
    let target = min(day, logicalTodayString)
    guard target != start else { return }
    let edit = selectedReviewDayIsEditable && DailyReviewEntry.canEdit(on: target, today: logicalTodayString)
    await selectReviewDay(target, forEditing: edit)
  }

  public func returnReviewToToday() async {
    await selectReviewDay(logicalTodayString)
  }

  /// A task mutation or an inbound change can deliver tomorrow's Today
  /// snapshot ahead of the midnight refresh. Keep the journal on its source
  /// day until the last edit to that day has reached storage.
  func adoptToday(_ updated: TodaySnapshot, reloadingJournal: Bool = false) async {
    let previous = logicalTodayString
    let next = updated.logicalDay ?? todayString()
    let source = selectedReviewDate
    let followsToday = source == previous || (snapshot.today.logicalDay == nil && reviewDaySelectionID == 0)
    let movesReview = source != next && (followsToday || source > next)
    if movesReview, source == previous { editingPastReviewDate = source }
    snapshot.today = updated
    if let proposal = proposedDayTimes, proposal.date != updated.logicalDay {
      clearDayTimesProposal()
    }
    guard movesReview else { return }

    // Another refresh or a date pick may arrive while the write is pending.
    // Publish Today before that await so an older snapshot cannot replace it.
    guard await finishDailyReviewEdits(), dailyReviewDraftMatchesLoaded,
      selectedReviewDate == source, logicalTodayString == next
    else { return }
    // Midnight must not take the keyboard away or send the rest of a
    // sentence to tomorrow. Keep this entry open like a manually selected
    // past day, after saving it. The rest of the app already has the new day.
    if focusedJournalDate == source, selectedReviewDayIsEditable { return }
    selectedReviewDate = next
    editingPastReviewDate = nil
    dailyReview = nil
    dailyReviewDraft = MobileDailyReviewDraft()
    dayReviewEvidence = nil
    if !reloadingJournal { await loadDailyReviewDraft() }
  }

  /// Opening Week can recover a missing activity snapshot independently of a
  /// journal save. Once loaded, task mutations and sync keep it current.
  func openWeeklyReview() async {
    let anchor = weeklyReviewAnchor
    async let journal: Void = loadWeekReviewDigest(weekOf: anchor)
    if snapshot.weeklyReview == nil {
      do {
        let activity = try await core.getWeeklyReviewSnapshot(weekOf: anchor)
        if !Task.isCancelled, weeklyReviewAnchor == anchor, snapshot.weeklyReview == nil {
          snapshot.weeklyReview = activity
        }
      } catch {
        if !Task.isCancelled, weeklyReviewAnchor == anchor, snapshot.weeklyReview == nil {
          await presentUserFacingError(error)
        }
      }
    }
    await journal
  }

  func stepReviewWeek(by weeks: Int) async {
    let today = logicalTodayString
    let viewedDay = weeklyReviewAnchor ?? today
    guard !isNavigatingReviewWeek,
      let target = LorvexDateFormatters.ymdUTCAddingDays(viewedDay, days: weeks * 7)
    else { return }
    await selectReviewWeek(endingOn: target)
  }

  /// Moving back to today must restore the rolling window, not pin it to
  /// today's date. Never show future days when advancing a partial week.
  func selectReviewWeek(endingOn target: String) async {
    guard !isNavigatingReviewWeek, LorvexDateFormatters.ymdUTC.date(from: target) != nil else { return }
    let anchor = target < logicalTodayString ? target : nil
    guard anchor != weeklyReviewAnchor else { return }
    isNavigatingReviewWeek = true
    defer { isNavigatingReviewWeek = false }
    do {
      let activity = try await core.getWeeklyReviewSnapshot(weekOf: anchor)
      guard !Task.isCancelled else { return }
      weeklyReviewAnchor = anchor
      snapshot.weeklyReview = activity
      await loadWeekReviewDigest(weekOf: anchor)
    } catch {
      if !Task.isCancelled { await presentUserFacingError(error) }
    }
  }

  public func loadWeekReviewDigest(weekOf anchor: String?) async {
    guard weeklyReviewAnchor == anchor else { return }
    let read = weekJournal.beginRead(endingOn: anchor ?? logicalTodayString)
    do {
      let rows = try await read.load(from: core)
      weekJournal.finish(read, with: rows)
    } catch {
      if weekJournal.finish(read, with: nil), !Task.isCancelled { await presentUserFacingError(error) }
    }
  }

  /// Explicit Save: requires a non-empty summary and valid ratings (the manual
  /// save rule), then commits. Body-only edits reach the store only through the
  /// ``flushDailyReviewDraftIfNeeded()`` auto-flush.
  @discardableResult
  public func saveDailyReviewDraft() async -> Bool {
    guard selectedReviewDayIsEditable, dailyReviewDraft.canSave, !isSavingReview,
      reviewDraftDate == selectedReviewDate, !isLoadingDailyReviewDraft
    else {
      return false
    }
    return await commitDailyReviewDraft(playsFeedback: true)
  }

  /// Upsert the current draft for the selected day. Callers gate editability /
  /// in-flight state; this performs the write, pins the day across its awaits,
  /// and commits day-scoped state only if the day hasn't moved. `playsFeedback`
  /// is on for an explicit Save, off for a silent auto-flush.
  ///
  /// The fields stay live while the write is in flight, so they are read once,
  /// before it starts. They keep the text the user typed: it already says what
  /// the saved entry holds, and text typed while the write ran is not in the
  /// entry, so it stays an unsaved edit for the next save.
  @discardableResult
  private func commitDailyReviewDraft(playsFeedback: Bool) async -> Bool {
    // Pin the day being saved: a background refresh can move `selectedReviewDate`
    // across the awaits below, which would otherwise mix the saved day's review
    // with a different day's evidence.
    let edit = DailyReviewDraftWrite(
      date: selectedReviewDate, base: .init(review: dailyReview), submitted: dailyReviewDraft)
    let save = Task {
      defer { dailyReviewSave = nil }
      return await writeDailyReview(edit, playsFeedback: playsFeedback)
    }
    dailyReviewSave = (edit, save)
    return await save.value
  }

  private func writeDailyReview(_ edit: DailyReviewDraftWrite, playsFeedback: Bool) async -> Bool {
    do {
      let saved = try await core.saveDailyReviewEdits(date: edit.date, base: edit.base, draft: edit.submitted)
      let latest = saved.preferringNewerVersion(dailyReview)
      if selectedReviewDate == edit.date {
        dailyReviewDraft = dailyReviewDraft.rebased(
          from: edit.expectedDraft(over: dailyReview), onto: .init(review: latest))
        dailyReview = latest
      }
      weekJournal.record(latest, weekEnding: weeklyReviewAnchor ?? logicalTodayString)
      if playsFeedback { feedbackProvider.playFeedback(.contentSaved) }
      return true
    } catch {
      await presentUserFacingError(error)
      return false
    }
  }

  /// The week review's decision: park a task that keeps getting pushed in
  /// Someday. The task mutation's review reload then drops it from the
  /// viewed week's pushed list.
  public func parkReviewTaskInSomeday(_ id: LorvexTask.ID) async {
    var changes: [ReviewTaskChange]?
    _ = await mutateTaskReturningToday(id: id) {
      let parked = try await core.parkReviewTaskInSomeday(id: id)
      changes = parked?.planChanges
      return parked?.snapshot
    }
    guard let changes else { return }
    feedbackProvider.playFeedback(.taskDeferred)
    if !changes.isEmpty {
      offerPlanUndo(changes, message: MobileReviewCalmCopy.moved(to: .someday, tomorrow: ""))
    }
  }

  /// True when the daily-review fields hold no unsaved edit: saving them would
  /// leave the loaded review as it is. Whitespace around a section is not an
  /// edit, since a save trims it away.
  public var dailyReviewDraftMatchesLoaded: Bool {
    dailyReviewDraft.isStored(as: dailyReview)
  }

  /// Adopts a review that a refresh read for `date`, the review's day when the
  /// read started. A result for a day the review has left is dropped: the
  /// selection that moved it loads its own day. Each untouched field follows
  /// the incoming review while the field being edited keeps the user’s text.
  func adoptLoadedDailyReview(_ loaded: DailyReviewEntry?, readFor date: String) {
    guard selectedReviewDate == date else { return }
    let latest = loaded?.preferringNewerVersion(dailyReview)
    dailyReviewDraft = dailyReviewDraft.adopting(
      latest, replacing: dailyReview, on: date, pending: dailyReviewSave?.edit)
    dailyReview = latest
    reviewDraftDate = date
  }

  /// Adopts a day's evidence that was read for `date`, unless the review moved to
  /// another day while the read ran: the selection that moved it loads its own
  /// day, and this older result must not replace it. A `nil` read clears the
  /// evidence.
  func adoptDayReviewEvidence(_ loaded: DayReviewSummary?, readFor date: String) {
    guard selectedReviewDate == date else { return }
    dayReviewEvidence = loaded
  }

  /// Persist the draft when it differs from the loaded entry, regardless of
  /// whether a summary was written — the core accepts a summary-less review, so a
  /// body-only edit (mood / energy / wins / blockers / learnings) must not be
  /// lost when the editor switches day or view. A flush that overlaps a previous write waits
  /// for its result before comparing the current draft to storage.
  @discardableResult
  public func flushDailyReviewDraftIfNeeded() async -> Bool {
    let date = selectedReviewDate
    while let pending = dailyReviewSave {
      guard await pending.task.value else { return false }
    }
    guard selectedReviewDate == date, !dailyReviewDraftMatchesLoaded, selectedReviewDayIsEditable,
      reviewDraftDate == date, !isLoadingDailyReviewDraft
    else { return true }
    return await commitDailyReviewDraft(playsFeedback: false)
  }

  /// The editor can accept another change while its snapshot is being saved.
  /// Finish that change too before replacing the draft or suspending the app.
  func finishDailyReviewEdits() async -> Bool {
    let day = selectedReviewDate
    repeat {
      guard await flushDailyReviewDraftIfNeeded() else { return false }
    } while selectedReviewDate == day && reviewDraftDate == day && selectedReviewDayIsEditable
      && !isLoadingDailyReviewDraft
      && !dailyReviewDraftMatchesLoaded
    // A failed write can leave a draft on a date outside the current edit
    // window (for example after a time zone change). Keep its original day.
    return selectedReviewDate == day && (reviewDraftDate != day || dailyReviewDraftMatchesLoaded)
  }

  /// Flush the current field as the scene becomes inactive, even when its
  /// typing debounce hasn't fired. A second flush on background entry joins
  /// an in-flight save and persists any newer text before syncing.
  public func flushAutosaveDraftsBeforeSuspension() async {
    await openWriting.save()
    _ = await finishDailyReviewEdits()
  }

  /// Whether ``flushAutosaveDraftsBeforeSuspension()`` has something to save.
  public var hasUnsavedDrafts: Bool { !dailyReviewDraftMatchesLoaded || openWriting.hasEdits }
}
