import Foundation
import LorvexCore

extension AppStore {
  /// Creates the habit `draft` holds and shows the Habits workspace. Returns
  /// whether it created one: not when the draft was not `.editing`, its
  /// per-day count blocks the save, or the write failed (the error is then
  /// in `errorMessage` and the draft is `.editing` again).
  @discardableResult
  func createHabit(from draft: HabitDraft) async -> Bool {
    guard draft.saveState == .editing, !draft.targetCountBlocksConfirm else { return false }
    draft.saveState = .saving
    let reminderTimes = draft.reminderTimes
    let rhythm = draft.cadenceInput()
    guard
      await performCanonicalMutation({
        try await core.createHabit(
          name: draft.trimmedName,
          cue: draft.cue.trimmedNilIfEmpty,
          icon: draft.icon,
          color: draft.color,
          targetCount: rhythm.targetCount,
          cadence: rhythm.cadence,
          milestoneTarget: draft.parsedMilestoneTarget,
          reminderTimes: reminderTimes
        )
      }) != nil
    else {
      draft.saveState = .editing
      return false
    }

    draft.saveState = .saved
    selection = .habits
    await reconcileAfterCommittedMutation(source: "macos.habit.create.reconcile") {
      habits = try await core.loadHabits(date: logicalTodayDateString)
    }
    await loadAllHabitStats()
    if !reminderTimes.isEmpty { await rescheduleHabitReminders() }
    return true
  }

  /// Archived habits (hidden from the active catalog), surfaced by the Habits
  /// workspace's restore section.
  var archivedHabits: [LorvexHabit] {
    habitsStorage.archivedHabits
  }

  /// Load the archived-habit list for the restore surface. Called when the
  /// Habits workspace appears and refreshed after any archive/restore/delete.
  func loadArchivedHabits() async {
    await perform {
      habitsStorage.archivedHabits =
        try await core.loadArchivedHabits(date: logicalTodayDateString).habits
      habitsStorage.archivedHabitsLoaded = true
    }
  }

  /// ``loadArchivedHabits()`` after a habit write that committed: a failed
  /// read is logged rather than presented, and the list keeps what it shows.
  func loadArchivedHabitsAfterCommittedMutation() async {
    await reconcileAfterCommittedMutation(source: "macos.habit.archived.reconcile") {
      habitsStorage.archivedHabits =
        try await core.loadArchivedHabits(date: logicalTodayDateString).habits
      habitsStorage.archivedHabitsLoaded = true
    }
  }

  /// Re-reads the archived habits once the Habits workspace has loaded them, so an
  /// archive, restore, rename, or deletion made elsewhere (the assistant, another
  /// device) shows in the restore section while the workspace is open. The
  /// workspace itself reads them only when it appears. Before the first load the
  /// list stays unread. A failed read keeps the list shown.
  func reloadArchivedHabitsIfLoaded() async {
    guard habitsStorage.archivedHabitsLoaded,
      let loaded = try? await core.loadArchivedHabits(date: logicalTodayDateString)
    else { return }
    habitsStorage.archivedHabits = loaded.habits
  }

  /// Real stats for a habit's card (nil until `loadAllHabitStats` runs).
  func habitStats(for id: LorvexHabit.ID) -> HabitStats? {
    habitsStorage.habitStatsByID[id]
  }

  /// Load real per-habit stats for every active habit so cards show real streaks
  /// and recent activity rather than estimates. Sequential (habits are few) and
  /// MainActor-safe; a per-habit failure just leaves that card without stats.
  func loadAllHabitStats() async {
    guard let habits = habits?.habits else { return }
    var stats: [LorvexHabit.ID: HabitStats] = [:]
    for habit in habits {
      if let entry = try? await core.getHabitStats(id: habit.id) {
        stats[habit.id] = entry
      }
    }
    habitsStorage.habitStatsByID = stats
  }

  func deleteHabit(_ habit: LorvexHabit) async {
    await perform {
      habits = try await core.deleteHabit(id: habit.id)
      await loadAllHabitStats()
      // A delete can target an archived habit (from the restore section), so keep
      // that list in sync too.
      await loadArchivedHabitsAfterCommittedMutation()
      // Close the inspector if it was showing the deleted habit, so it doesn't
      // linger on a "Habit Not Found" placeholder.
      if selectedHabitID == habit.id {
        selectedHabitID = nil
      }
    }
  }

  /// Archive (hide, preserving history) or restore a habit. Archived habits drop
  /// out of the active catalog, so the inspector closes if it was showing one.
  func setHabitArchived(_ habit: LorvexHabit, archived: Bool) async {
    await perform {
      _ = try await core.updateHabit(
        id: habit.id, name: nil, cue: .unset, color: nil, icon: nil, targetCount: nil,
        archived: archived)
      await reconcileAfterCommittedMutation(source: "macos.habit.archive.reconcile") {
        habits = try await core.loadHabits(date: logicalTodayDateString)
      }
      await loadAllHabitStats()
      // The habit moved between the active and archived lists; refresh the latter
      // so the restore section reflects it.
      await loadArchivedHabitsAfterCommittedMutation()
      if archived, selectedHabitID == habit.id {
        selectedHabitID = nil
      }
    }
  }

  func completeHabit(_ habit: LorvexHabit) async {
    do {
      let updatedHabits = try await core.completeHabit(id: habit.id, date: logicalTodayDateString)
      lorvexAnimated(LorvexDesign.Motion.quick) {
        habits = updatedHabits
      }
      feedbackProvider.playFeedback(.habitCompleted)
      celebrateMilestoneIfReached(habit, updated: updatedHabits)
      await refreshHabitDetailIfLoaded(id: habit.id)
      await loadAllHabitStats()
      await republishSurfacesAfterLocalMutation()
    } catch {
      await presentUserFacingError(error)
    }
  }

  func uncompleteHabit(_ habit: LorvexHabit) async {
    do {
      let updatedHabits = try await core.uncompleteHabit(id: habit.id, date: logicalTodayDateString)
      lorvexAnimated(LorvexDesign.Motion.quick) {
        habits = updatedHabits
      }
      feedbackProvider.playFeedback(.habitReset)
      await refreshHabitDetailIfLoaded(id: habit.id)
      await loadAllHabitStats()
      await republishSurfacesAfterLocalMutation()
    } catch {
      await presentUserFacingError(error)
    }
  }

  /// Sets `habit` aside for today (a skip): an excused day, neither done nor
  /// missed. A day that already has a check-in cannot be skipped.
  func skipHabit(_ habit: LorvexHabit) async {
    await setHabitSkip(habit, skipped: true)
  }

  /// Takes today's skip of `habit` back, returning the day to an ordinary open
  /// day.
  func unskipHabit(_ habit: LorvexHabit) async {
    await setHabitSkip(habit, skipped: false)
  }

  /// The skip command the habit's menus offer (``LorvexHabitSkip``): Skip Today
  /// or Undo Skip. Nothing is written when today holds a check-in.
  func toggleHabitSkip(_ habit: LorvexHabit) async {
    switch LorvexHabitSkip.action(for: habit) {
    case .skip: await skipHabit(habit)
    case .unskip: await unskipHabit(habit)
    case nil: break
    }
  }

  private func setHabitSkip(_ habit: LorvexHabit, skipped: Bool) async {
    do {
      let updatedHabits =
        skipped
        ? try await core.skipHabit(id: habit.id, date: logicalTodayDateString)
        : try await core.unskipHabit(id: habit.id, date: logicalTodayDateString)
      lorvexAnimated(LorvexDesign.Motion.quick) {
        habits = updatedHabits
      }
      feedbackProvider.playFeedback(skipped ? .habitSkipped : .habitReset)
      await refreshHabitDetailIfLoaded(id: habit.id)
      await loadAllHabitStats()
      await republishSurfacesAfterLocalMutation()
    } catch {
      await presentUserFacingError(error)
    }
  }

  /// Bump today's completion count for a habit by `delta` (e.g. +1/−1 on the
  /// accumulative stepper). The core stops additions at the target. `delta
  /// == 0` toggles the day. Backs the card's per-step controls so an
  /// accumulative habit can be corrected down without wiping the whole day.
  func adjustHabitCompletion(_ habit: LorvexHabit, delta: Int) async {
    do {
      let updatedHabits = try await core.adjustHabitCompletion(
        id: habit.id, date: logicalTodayDateString, delta: delta)
      lorvexAnimated(LorvexDesign.Motion.quick) {
        habits = updatedHabits
      }
      // The card ring / stepper checks a habit in through the adjust path, which
      // the core does not stamp with `justReached`; the helper falls back to a
      // currentMilestone increase so crossing a milestone here still celebrates.
      celebrateMilestoneIfReached(habit, updated: updatedHabits)
      await refreshHabitDetailIfLoaded(id: habit.id)
      await loadAllHabitStats()
      await republishSurfacesAfterLocalMutation()
    } catch {
      await presentUserFacingError(error)
    }
  }

  /// Check `habit` in on `date` (`YYYY-MM-DD`) by the shared rule
  /// (``LorvexHabitCheckIn``): today goes through the ordinary check-in, with
  /// its feedback and milestone celebration; an earlier day, which the day
  /// review writes, goes to the core for that day, after which today's habits
  /// and stats reload, since a past day moves streaks. Both then reload an
  /// open review's evidence, whose sentence counts habits kept.
  func checkInHabit(_ habit: LorvexHabit, on date: String) async {
    let action = LorvexHabitCheckIn.action(for: habit)
    guard action != .none else { return }
    if date == logicalTodayDateString {
      switch action {
      case .complete: await completeHabit(habit)
      case .uncomplete: await uncompleteHabit(habit)
      case .addOne: await adjustHabitCompletion(habit, delta: 1)
      case .none: break
      }
    } else {
      do {
        switch action {
        case .complete: _ = try await core.completeHabit(id: habit.id, date: date)
        case .uncomplete: _ = try await core.uncompleteHabit(id: habit.id, date: date)
        case .addOne: _ = try await core.adjustHabitCompletion(id: habit.id, date: date, delta: 1)
        case .none: break
        }
        feedbackProvider.playFeedback(action == .uncomplete ? .habitReset : .habitCompleted)
        await reconcileAfterCommittedMutation(source: "macos.habit.checkIn.reconcile") {
          habits = try await core.loadHabits(date: logicalTodayDateString)
        }
        await refreshHabitDetailIfLoaded(id: habit.id)
        await loadAllHabitStats()
        await republishSurfacesAfterLocalMutation()
      } catch {
        await presentUserFacingError(error)
      }
    }
    await reloadReviewEvidenceIfShown()
  }

  /// Load completion history + stats for a habit and cache it for the heatmap.
  /// Composes the existing `getHabitCompletions` and `getHabitStats` servicing
  /// reads; a year of history is requested so the heatmap window is fully
  /// covered. No-ops the cache on error and surfaces the message.
  func loadHabitDetail(id: LorvexHabit.ID) async {
    await perform {
      let readNumber = startHabitDetailRead(id: id)
      let detail = try await readHabitDetail(id: id)
      adoptHabitDetail(detail, id: id, readNumber: readNumber)
    }
  }

  /// Numbers a detail read of `id`. Only the latest read of a habit adopts its result
  /// (``adoptHabitDetail(_:id:readNumber:)``), so a read that began before a write cannot
  /// replace the detail a later read already loaded.
  private func startHabitDetailRead(id: LorvexHabit.ID) -> Int {
    habitsStorage.detailReadSerial += 1
    habitsStorage.latestDetailRead[id] = habitsStorage.detailReadSerial
    return habitsStorage.detailReadSerial
  }

  private func adoptHabitDetail(_ detail: HabitDetail, id: LorvexHabit.ID, readNumber: Int) {
    guard habitsStorage.latestDetailRead[id] == readNumber else { return }
    habitsStorage.detailsByHabitID[id] = detail
  }

  private func readHabitDetail(id: LorvexHabit.ID) async throws -> HabitDetail {
    let to = logicalTodayDateString
    let from = HabitHistoryWindow(today: to)?.first ?? to
    // A year-plus window has at most ~371 daily rows; the bound guards against
    // pathological data while covering the full heatmap window.
    async let completions = core.getHabitCompletions(
      id: id, from: from, to: to, limit: 400)
    async let stats = core.getHabitStats(id: id)
    async let policies = core.getHabitReminderPolicies(id: id)
    return HabitDetail(
      completions: try await completions,
      stats: try await stats,
      reminderPolicies: try await policies
    )
  }

  /// Re-reads the selected habit's cached detail (its history, stats, and
  /// reminder policies) once the inspector has loaded it, so a change made
  /// elsewhere (the assistant, another device) reaches an inspector that is
  /// already open. The inspector loads the detail only when its habit changes.
  /// Quiet: a habit that no longer exists, or a failed read, keeps what is shown.
  func reloadSelectedHabitDetailIfLoaded() async {
    guard let id = selectedHabitID, habitsStorage.detailsByHabitID[id] != nil,
      habits?.habits.contains(where: { $0.id == id }) == true
    else { return }
    let readNumber = startHabitDetailRead(id: id)
    guard let detail = try? await readHabitDetail(id: id) else { return }
    adoptHabitDetail(detail, id: id, readNumber: readNumber)
  }

  /// Closes the habit inspector once the loaded catalog no longer holds its habit
  /// (another device or the assistant archived or deleted it), so the inspector
  /// does not hang on a "Habit Not Found" placeholder. The store's own archive and
  /// delete actions close it directly.
  func closeHabitInspectorIfHabitIsGone() {
    guard let id = selectedHabitID,
      (habits?.habits ?? []).contains(where: { $0.id == id }) != true
    else { return }
    selectedHabitID = nil
  }

  /// Rereads habit `id`'s detail after a write to it committed, when the
  /// detail is loaded (``reloadHabitDetailAfterCommittedMutation(id:)``).
  func refreshHabitDetailIfLoaded(id: LorvexHabit.ID) async {
    guard habitsStorage.detailsByHabitID[id] != nil else { return }
    await reloadHabitDetailAfterCommittedMutation(id: id)
  }

  /// Reads habit `id`'s detail after a write to it committed. A failed read
  /// is logged, not presented: the write is stored, and the detail is read
  /// again when it is next opened.
  func reloadHabitDetailAfterCommittedMutation(id: LorvexHabit.ID) async {
    await reconcileAfterCommittedMutation(source: "macos.habit.detail.reconcile") {
      let readNumber = startHabitDetailRead(id: id)
      let detail = try await readHabitDetail(id: id)
      adoptHabitDetail(detail, id: id, readNumber: readNumber)
    }
  }

  // MARK: - Reminder policies

  /// Add a reminder time ("HH:mm") to a habit. Creates a new enabled policy via
  /// the core's upsert (each `(habit, time)` pair is one policy), reloads the
  /// habit's detail so the editor reflects the new chip, and re-plans the
  /// notification schedule. A duplicate time is a no-op the core upsert dedupes.
  func addHabitReminder(habitID: LorvexHabit.ID, time: String) async {
    await perform {
      _ = try await core.upsertHabitReminderPolicy(
        id: habitID, policy: Self.newReminderPolicy(habitID: habitID, time: time))
      await reloadHabitDetailAfterCommittedMutation(id: habitID)
      await rescheduleHabitReminders()
    }
  }

  /// Remove a single reminder policy, reload its habit's detail, and re-plan the
  /// schedule. `habitID` lets the reload target the right habit without a lookup.
  func removeHabitReminder(habitID: LorvexHabit.ID, policyID: String) async {
    await perform {
      _ = try await core.deleteHabitReminderPolicy(policyID: policyID)
      await reloadHabitDetailAfterCommittedMutation(id: habitID)
      await rescheduleHabitReminders()
    }
  }

  /// Retime an existing reminder policy in place, keeping its enabled flag. Skips
  /// the write when `time` collides with another of the habit's reminders (the
  /// core would reject the duplicate slot), so retiming onto a taken time is a
  /// no-op rather than a surfaced error. Reloads detail + reschedules.
  func setHabitReminderTime(
    policy: HabitReminderPolicy, to time: String, in policies: [HabitReminderPolicy]
  ) async {
    guard time != policy.reminderTime else { return }
    guard !policies.contains(where: { $0.id != policy.id && $0.reminderTime == time }) else {
      return
    }
    await perform {
      var retimed = policy
      retimed.reminderTime = time
      _ = try await core.upsertHabitReminderPolicy(id: policy.habitID, policy: retimed)
      await reloadHabitDetailAfterCommittedMutation(id: policy.habitID)
      await rescheduleHabitReminders()
    }
  }

  /// Flip a reminder policy's enabled flag (a disabled policy stays set but is
  /// skipped by the scheduler), keeping the same time. Reloads detail + reschedules.
  func toggleHabitReminderEnabled(policy: HabitReminderPolicy) async {
    await perform {
      var flipped = policy
      flipped.enabled.toggle()
      _ = try await core.upsertHabitReminderPolicy(id: policy.habitID, policy: flipped)
      await reloadHabitDetailAfterCommittedMutation(id: policy.habitID)
      await rescheduleHabitReminders()
    }
  }

  /// Reconcile a habit's reminder policies to exactly `times` ("HH:mm"): delete
  /// policies whose time is no longer wanted and add an enabled policy for each
  /// new time, leaving unchanged times (and their enabled flag) intact. Backs the
  /// "throughout the day" generator, which rewrites the whole set at once.
  func setHabitReminderTimes(habitID: LorvexHabit.ID, times: [String]) async {
    await perform {
      let existing = try await core.getHabitReminderPolicies(id: habitID)
      let target = Set(times)
      let current = Set(existing.map(\.reminderTime))
      for policy in existing where !target.contains(policy.reminderTime) {
        _ = try await core.deleteHabitReminderPolicy(policyID: policy.id)
      }
      for time in target.subtracting(current) {
        _ = try await core.upsertHabitReminderPolicy(
          id: habitID, policy: Self.newReminderPolicy(habitID: habitID, time: time))
      }
      await reloadHabitDetailAfterCommittedMutation(id: habitID)
      await rescheduleHabitReminders()
    }
  }

  /// A fresh enabled policy for `time`; the core fills `id`/`habitName`/timestamps.
  private static func newReminderPolicy(habitID: LorvexHabit.ID, time: String)
    -> HabitReminderPolicy
  {
    HabitReminderPolicy(
      id: "", habitID: habitID, habitName: "", reminderTime: time, enabled: true,
      createdAt: "", updatedAt: "")
  }
}
