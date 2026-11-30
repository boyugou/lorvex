import Foundation
import LorvexCore

extension AppStore {
  /// The day the daily editor reads and writes. Mirrors the strip's
  /// ``selectedReviewDate``: an editable day shows in the editor and is the
  /// autosave write target, while a read-only past day is loaded for display
  /// from this same day (`dailyReviewEditingDate` stays `nil` so the autosave
  /// never arms).
  var dailyReviewEditorDate: String {
    selectedReviewDate
  }

  func dailyReviewIsEditable(date: String) -> Bool {
    DailyReviewEntry.canEdit(on: date, today: logicalTodayDateString)
  }

  /// Anchor the daily editor to a past day inside the write window and load
  /// that day's entry into the drafts. No-op for dates the core would reject.
  /// Flushes the current day's unsaved edits first so switching days never
  /// silently drops them; when that write fails the editor stays on its day with
  /// the text intact and the error shown.
  @discardableResult
  func beginEditingDailyReview(date: String) async -> Bool {
    guard dailyReviewIsEditable(date: date) else { return false }
    return await openReviewEntry(date: date)
  }

  /// Return the editor to today's entry, flushing the current day's unsaved
  /// edits first. Today is selected like any other day, so the day's evidence
  /// moves with the entry.
  func endEditingDailyReview() async {
    await selectReviewDay(logicalTodayDateString)
  }

  /// Opens the entry and its evidence for the chosen date. Older entries use
  /// the same navigation and stay outside the interactive write window.
  @discardableResult
  func selectReviewDay(_ date: String, onOpen: () -> Void = {}) async -> Bool {
    guard date <= logicalTodayDateString, await openReviewEntry(date: date),
      !Task.isCancelled, selectedReviewDate == date, dailyNavigationDate == date
    else { return false }
    // The entry and its draft now agree. Present them while the task history loads.
    onOpen()
    await loadDayReviewEvidence(date: date)
    return selectedReviewDate == date
  }

  /// True when the Day scope is showing today, gating the nav's "Today" button.
  var isViewingCurrentDay: Bool {
    selectedReviewDate == logicalTodayDateString
  }

  /// Commands accumulate from the requested date while the visible editor
  /// stays on its original day until its draft is safe to leave.
  var dailyNavigationDate: String {
    dailyReviewStorage.pendingDay?.date ?? selectedReviewDate
  }

  /// Step the Day-scope selection by whole days from the latest request.
  /// A no-op when the adjacent day can't be derived. Routes through
  /// ``selectReviewDay`` so the editable/read-only gating and evidence reload
  /// match a direct pick.
  func stepReviewDay(by days: Int) async {
    guard let shifted = LorvexDateFormatters.ymdUTCAddingDays(dailyNavigationDate, days: days)
    else { return }
    await selectReviewDay(min(shifted, logicalTodayDateString))
  }

  /// Load the objective day evidence (completed / unfinished / habits / events /
  /// created) for the right-hand panel. Best-effort: a failed read leaves the
  /// previous evidence in place rather than aborting selection.
  func loadDayReviewEvidence(date: String) async {
    do {
      adoptDayReviewEvidence(try await core.loadDaySummary(date: date), readFor: date)
    } catch {
      if !Task.isCancelled, selectedReviewDate == date { await presentUserFacingError(error) }
    }
  }

  /// Adopts a day's evidence that was read for `date`, unless the page moved to
  /// another day while the read ran: the selection that moved it loads its own
  /// day, and this older result must not replace it. A `nil` read clears the
  /// evidence.
  func adoptDayReviewEvidence(_ loaded: DayReviewSummary?, readFor date: String) {
    guard selectedReviewDate == date else { return }
    dayReviewEvidence = loaded
  }

  /// Load the journal entries for the requested week. Report a failure only if
  /// this request still owns the list and the user opened it explicitly.
  func loadWeekReviewDigest(weekOf anchor: String?, reportsFailure: Bool = true) async {
    let read = dailyReviewStorage.weekJournal.beginRead(endingOn: anchor ?? logicalTodayDateString)
    do {
      let rows = try await read.load(from: core)
      dailyReviewStorage.weekJournal.finish(read, with: rows)
    } catch {
      if dailyReviewStorage.weekJournal.finish(read, with: nil), reportsFailure, !Task.isCancelled {
        await presentUserFacingError(error)
      }
    }
  }

  func reloadWeekReviewDigestKeepingOnFailure() async {
    await loadWeekReviewDigest(weekOf: weeklyReviewAnchor, reportsFailure: false)
  }

  /// Persist the daily-review draft when it differs from the loaded entry,
  /// regardless of whether a summary was written. The core accepts a
  /// summary-less review, so body-only edits (wins / blockers / learnings /
  /// mood / energy) must not be lost when the editor switches day, switches to
  /// the weekly view, or the workspace disappears.
  func flushDailyReviewDraftIfNeeded() async {
    let date = dailyReviewEditorDate
    while dailyReviewEditorDate == date, !dailyReviewDraftMatchesLoaded {
      guard await saveDailyReviewDraft() else { return }
    }
  }

  /// Writes the editor's unsaved edits before it moves to another day. False when
  /// they are still unsaved afterwards, because the write failed: the editor then
  /// stays on its day instead of reloading over text that was never saved.
  private func settleDailyReviewDraftBeforeMoving() async -> Bool {
    await flushDailyReviewDraftIfNeeded()
    return dailyReviewDraftMatchesLoaded
  }

  /// Writes a review typed on the day that is ending to that day, before the
  /// Today snapshot of `newDay` is adopted. A Day scope that follows today reads
  /// the new day as its editor date the moment the snapshot changes, so an
  /// unsaved draft would otherwise be saved onto the new day. A scope showing a
  /// chosen past day is unaffected and needs no write.
  func flushDailyReviewDraftBeforeLogicalDayChange(to newDay: String?) async {
    guard let newDay, newDay != logicalTodayDateString,
      dailyReviewStorage.selectedReviewDate == nil
    else { return }
    await flushDailyReviewDraftIfNeeded()
  }

  /// Keep the old editor on its own day while the destination is being read.
  /// Switching the date and its draft together prevents text typed during a
  /// slow read from landing on the destination or disappearing on arrival.
  private func openReviewEntry(date: String) async -> Bool {
    let request = UUID()
    dailyReviewStorage.pendingDay = (request, date)
    defer {
      if dailyReviewStorage.pendingDay?.request == request { dailyReviewStorage.pendingDay = nil }
    }
    let sourceDay = selectedReviewDate
    let entryBeforeRead = dailyReview
    do {
      let loaded = try await core.loadDailyReview(date: date)
      guard !Task.isCancelled, dailyReviewStorage.pendingDay?.request == request, selectedReviewDate == sourceDay else { return false }
      if date == sourceDay {
        // A peer update or an autosave may have advanced this entry during the read.
        if dailyReview == entryBeforeRead { adoptLoadedDailyReview(loaded, readFor: date) }
        return await settleDailyReviewDraftBeforeMoving()
      }
      guard await settleDailyReviewDraftBeforeMoving(), !Task.isCancelled,
        dailyReviewStorage.pendingDay?.request == request, selectedReviewDate == sourceDay
      else { return false }
      dailyReviewEditingDate = dailyReviewIsEditable(date: date) && date != logicalTodayDateString ? date : nil
      selectedReviewDate = date
      dailyReview = loaded
      syncDailyReviewDraft()
      return true
    } catch {
      if !Task.isCancelled, dailyReviewStorage.pendingDay?.request == request { await presentUserFacingError(error) }
      return false
    }
  }

  /// Saves the editor's fields to the day the editor is on.
  ///
  /// The editor stays live while the write is in flight, so its fields and its
  /// day are read once, before the write starts. The saved entry becomes the
  /// loaded one only if the editor is still on that day. The fields keep the
  /// text the user typed: it already says what the entry holds, and text typed
  /// while the write ran is not in the entry, so it stays an unsaved edit for
  /// the next save.
  @discardableResult
  func saveDailyReviewDraft() async -> Bool {
    let savingDate = dailyReviewEditorDate
    // A newer draft may undo the snapshot being written. Compare it to the
    // committed result before deciding whether another write is necessary.
    while let pending = dailyReviewStorage.pendingSave {
      guard await pending.task.value else { return false }
    }
    guard dailyReviewEditorDate == savingDate else { return false }
    guard !dailyReviewDraftMatchesLoaded else { return true }
    let submitted = dailyReviewDraftValues
    let base = DailyReviewDraftValues(review: dailyReview)
    let id = UUID()
    let write = Task { [core] in
      defer {
        if dailyReviewStorage.pendingSave?.id == id { dailyReviewStorage.pendingSave = nil }
      }
      do {
        let saved = try await core.saveDailyReviewEdits(date: savingDate, base: base, draft: submitted)
        guard dailyReviewStorage.pendingSave?.id == id else { return false }
        if dailyReviewEditorDate == savingDate {
          dailyReview = saved
          dailyReviewDraftValues = dailyReviewDraftValues.rebased(from: submitted, onto: .init(review: saved))
        }
        dailyReviewStorage.weekJournal.record(saved, weekEnding: weeklyReviewAnchor ?? logicalTodayDateString)
        return true
      } catch {
        if dailyReviewStorage.pendingSave?.id == id { await presentUserFacingError(error) }
        return false
      }
    }
    dailyReviewStorage.pendingSave = .init(id: id, date: savingDate, draft: submitted, task: write)
    return await write.value
  }

  /// True once every write has finished and the loaded entry agrees with the
  /// visible fields. Whitespace around a section is trimmed on save.
  var dailyReviewDraftMatchesLoaded: Bool {
    dailyReviewStorage.pendingSave == nil && dailyReviewDraftValues.isStored(as: dailyReview)
  }

  /// Makes the editor's fields say exactly what the loaded review holds
  /// (nothing, for a day with no entry), replacing whatever they hold.
  func syncDailyReviewDraft() {
    dailyReviewDraftValues = .init(review: dailyReview)
  }

  /// Adopts a review that a refresh read for `date`, the editor's day when the
  /// read started. A result for a day the editor has left is dropped: the
  /// selection that moved it loads its own day. Untouched fields follow the
  /// incoming review and the Mac field being edited keeps the user's text.
  func adoptLoadedDailyReview(_ loaded: DailyReviewEntry?, readFor date: String) {
    guard dailyReviewEditorDate == date else { return }
    let base = DailyReviewDraftValues(review: dailyReview)
    dailyReview = loaded
    let current = dailyReviewDraftValues
    let merged = current.rebased(from: base, onto: .init(review: loaded))
    if let saving = dailyReviewStorage.pendingSave, saving.date == date {
      // A refresh can see our write before the await returns. Preserve later
      // keystrokes even when they restored a field to its pre-save value.
      dailyReviewDraftValues = current.rebased(from: saving.draft, onto: merged)
    } else {
      dailyReviewDraftValues = merged
    }
  }
}
