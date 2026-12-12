import LorvexCore

extension AppStore {
  /// The day's snapshot. Assigning one that differs from it only in
  /// `localChangeSequence` changes nothing and notifies no reader
  /// (``AppStoreTodayStorage/adopt(_:)``).
  var today: TodaySnapshot {
    get { todayStorage.today }
    set { adoptToday(newValue, reloadingJournal: false) }
  }

  /// Full refreshes already read the journal. A task or sync update can be
  /// the first snapshot of a new day and must also move a clean editor.
  func adoptToday(_ updated: TodaySnapshot, reloadingJournal: Bool) {
    let previous = logicalTodayDateString
    let timezoneChanged = todayStorage.timezone != updated.timezone
    todayStorage.adopt(updated)
    if let proposal = proposedDayTimes, proposal.date != updated.logicalDay {
      dismissSuggestedDayTimes()
    }
    if timezoneChanged { resetTaskDetailReminderDate() }

    if let pinned = dailyReviewStorage.selectedReviewDate {
      if pinned == updated.logicalDay {
        dailyReviewStorage.selectedReviewDate = nil
        dailyReviewEditingDate = nil
      }
      return
    }
    let next = logicalTodayDateString
    guard previous != next || updated.logicalDay == nil else { return }
    if !dailyReviewDraftMatchesLoaded {
      // A failed or unfinished write, including one overtaken by a task
      // mutation's Today snapshot, still belongs to the day on screen.
      dailyReviewStorage.selectedReviewDate = previous
      dailyReviewEditingDate = dailyReviewIsEditable(date: previous) ? previous : nil
      return
    }
    guard previous != next else { return }
    dailyReview = nil
    syncDailyReviewDraft()
    dayReviewEvidence = nil
    if !reloadingJournal, updated.logicalDay != nil {
      Task { await reloadJournalAfterDayChange(to: next) }
    }
  }

  private func reloadJournalAfterDayChange(to date: String) async {
    guard dailyReviewEditorDate == date else { return }
    let base = dailyReview
    do {
      let loaded = try await core.loadDailyReview(date: date)
      if DailyReviewEntry.canAdoptRead(loaded, over: dailyReview, startedFrom: base) {
        adoptLoadedDailyReview(loaded, readFor: date)
      }
      if dailyReviewEditorDate == date { await loadDayReviewEvidence(date: date) }
    } catch {
      if dailyReviewEditorDate == date { await presentUserFacingError(error) }
    }
  }

  /// Suggested times under review in Today's schedule, or nil.
  var proposedDayTimes: DayTimesProposal? {
    get { todayStorage.proposedDayTimes }
    set { todayStorage.proposedDayTimes = newValue }
  }
}
