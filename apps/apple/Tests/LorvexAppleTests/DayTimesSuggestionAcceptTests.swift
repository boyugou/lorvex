import Foundation
import LorvexCore
import Observation
import Testing

@testable import LorvexApple
@testable import LorvexMobile

/// A suggestion is drawn against the day as it stood when it was asked for.
/// Accepting it stores times for the day as it stands at that moment.
@Suite("Accepting suggested times keeps what changed since they were suggested")
struct DayTimesSuggestionAcceptTests {
  private func task(_ id: String) -> LorvexTask {
    LorvexTask(
      id: id, title: id, notes: "", priority: .p2, status: .open,
      dueDate: nil, estimatedMinutes: nil, tags: [])
  }

  private func proposal(_ placements: [(String, Range<Int>)]) -> DayTimesProposal {
    DayTimesProposal(
      date: "2026-03-06", workingHours: 540..<1020, availableMinutes: 480,
      placements: placements.map { .init(task: task($0.0), time: $0.1) })
  }

  private func stored(_ times: [LorvexTaskTime]) -> [String: Range<Int>] {
    Dictionary(uniqueKeysWithValues: times.map { ($0.taskID, $0.time) })
  }

  @Test
  func anUntouchedDayTakesTheSuggestionWhole() {
    let suggestion = proposal([("a", 540..<570), ("b", 570..<600)])
    let times = suggestion.timesToStore(
      timedWhenSuggested: ["a": 600..<630], timedNow: ["a": 600..<630],
      unfinishedToday: ["a", "b"])
    #expect(times == suggestion.times)
  }

  @Test
  func aTimeSetSinceTheSuggestionIsKept() {
    let suggestion = proposal([("a", 540..<570), ("b", 570..<600)])
    let times = suggestion.timesToStore(
      timedWhenSuggested: [:], timedNow: ["b": 900..<930, "c": 960..<990],
      unfinishedToday: ["a", "b", "c"])
    // `b` was re-timed by hand and `c` was timed by hand; `a` takes its suggestion.
    #expect(stored(times) == ["a": 540..<570, "b": 900..<930, "c": 960..<990])
  }

  @Test
  func aTimeClearedSinceTheSuggestionStaysCleared() {
    let suggestion = proposal([("a", 540..<570)])
    let times = suggestion.timesToStore(
      timedWhenSuggested: ["a": 600..<630], timedNow: [:], unfinishedToday: ["a"])
    #expect(times.isEmpty)
  }

  @Test
  func aTaskThatLeftTheDayIsNotPulledBack() {
    let suggestion = proposal([("a", 540..<570), ("done", 570..<600)])
    let times = suggestion.timesToStore(
      timedWhenSuggested: [:], timedNow: [:], unfinishedToday: ["a"])
    #expect(stored(times) == ["a": 540..<570])
  }

  @Test
  func aTaskTheSuggestionLeftOutLosesAnUnchangedTime() {
    // Timed before the suggestion, not placed by it, and untouched since: the
    // suggestion replaces the day's times, as it always has.
    let suggestion = proposal([("a", 540..<570)])
    let times = suggestion.timesToStore(
      timedWhenSuggested: ["old": 600..<630], timedNow: ["old": 600..<630],
      unfinishedToday: ["a", "old"])
    #expect(stored(times) == ["a": 540..<570])
  }

  @MainActor
  @Test
  func theIPhoneKeepsATimeSetAfterSuggest() async throws {
    let core = try await makeSeededInMemoryCore()
    let today = try await core.loadToday()
    let date = try #require(today.logicalDay)
    let store = MobileStore(core: core, todayString: { date })
    await store.refresh()

    await store.suggestDayTimes()
    let suggestion = try #require(store.proposedDayTimes)
    let placed = try #require(suggestion.placements.first)

    // Another writer times that task for the evening after the suggestion.
    let evening = 1200..<1230
    _ = try await core.saveDayTimes(
      date: date, times: [LorvexTaskTime(taskID: placed.task.id, time: evening)])

    await store.useSuggestedDayTimes()

    #expect(store.proposedDayTimes == nil)
    #expect(try await core.loadTask(id: placed.task.id).plannedTime == evening)
    for other in suggestion.placements.dropFirst() {
      #expect(try await core.loadTask(id: other.task.id).plannedTime == other.time)
    }
    #expect(store.errorMessage == nil)
  }

  @MainActor
  @Test
  func theMacKeepsATimeSetAfterSuggest() async throws {
    let core = try await makeSeededInMemoryCore()
    let store = AppStore(core: core)
    await store.refresh()
    let date = store.logicalTodayDateString

    await store.suggestDayTimes()
    let suggestion = try #require(store.proposedDayTimes)
    let placed = try #require(suggestion.placements.first)

    let evening = 1200..<1230
    _ = try await core.saveDayTimes(
      date: date, times: [LorvexTaskTime(taskID: placed.task.id, time: evening)])

    await store.acceptSuggestedDayTimes(undoManager: nil)

    #expect(store.proposedDayTimes == nil)
    #expect(try await core.loadTask(id: placed.task.id).plannedTime == evening)
    for other in suggestion.placements.dropFirst() {
      #expect(try await core.loadTask(id: other.task.id).plannedTime == other.time)
    }
    #expect(store.errorMessage == nil)
  }

  @MainActor
  @Test(arguments: [false, true])
  func anOvernightSuggestionExpiresBeforeEitherButtonCanChangeTasks(moveRemainder: Bool) async throws {
    let preview = try await makeSeededInMemoryCore()
    let core = StubCoreService(preview: preview)
    let initial = try await preview.loadToday()
    let day = try #require(initial.logicalDay)
    let id = try #require(initial.tasks.first?.id)
    _ = try await preview.saveDayTimes(date: day, times: [.init(taskID: id, time: 600..<630)])
    let task = try await preview.loadTask(id: id)
    let original = try await preview.loadToday()
    var next = original
    let nextDay = try #require(LorvexDateFormatters.ymdUTCAddingDays(day, days: 1))
    next.logicalDay = nextDay
    let proposal = DayTimesProposal(
      date: day, workingHours: 540..<1020, availableMinutes: 480,
      placements: moveRemainder ? [] : [.init(task: task, time: 720..<750)],
      unscheduled: moveRemainder ? [task] : [])
    let mac = AppStore(core: core)
    mac.today = original
    mac.proposedDayTimes = proposal
    let phone = MobileStore(core: core, todayString: { day })
    await phone.adoptToday(original)
    phone.proposedDayTimes = proposal
    core.todayOverride = next

    if moveRemainder {
      await mac.moveUnscheduledSuggestionToTomorrow(from: proposal, selectedIDs: Set(proposal.unscheduled.map(\.id)))
      await phone.moveUnscheduledSuggestionToTomorrow(from: proposal, selectedIDs: Set(proposal.unscheduled.map(\.id)))
    } else {
      await mac.acceptSuggestedDayTimes(undoManager: nil)
      await phone.useSuggestedDayTimes()
    }

    #expect(mac.proposedDayTimes == nil)
    #expect(phone.proposedDayTimes == nil)
    #expect(mac.today.logicalDay == next.logicalDay)
    #expect(phone.snapshot.today.logicalDay == next.logicalDay)
    #expect(try await preview.loadTask(id: task.id) == task)
    #expect(mac.errorMessage == nil)
    #expect(phone.errorMessage == nil)
  }

  @MainActor
  @Test
  func aSuggestionForADayThatEndedIsDropped() async throws {
    let core = try await makeSeededInMemoryCore()
    let store = AppStore(core: core)
    await store.refresh()
    await store.suggestDayTimes()
    var suggestion = try #require(store.proposedDayTimes)
    let placed = try #require(suggestion.placements.first)
    suggestion.date = "2000-01-01"
    store.proposedDayTimes = suggestion

    await store.acceptSuggestedDayTimes(undoManager: nil)

    #expect(store.proposedDayTimes == nil)
    #expect(try await core.loadTask(id: placed.task.id).plannedTime == placed.task.plannedTime)
  }
}

@MainActor
@Suite("Moving the tasks that did not fit")
struct DayTimesRemainderTests {
  @Test
  func defaultSelectionProtectsDeadlinesActiveWorkAndFixedTimes() throws {
    let day = "2026-12-31"
    let date = try #require(PlannedDayBridge.storageDate(forLogicalDay: day))
    func task(_ id: String) -> LorvexTask {
      LorvexTask(
        id: id, title: id, notes: "", priority: .p2, status: .open,
        dueDate: nil, estimatedMinutes: nil, tags: [])
    }
    var due = task("due")
    due.dueDate = date
    var started = task("started")
    started.status = .inProgress
    var timed = task("timed")
    timed.plannedTime = 900..<930
    let offer = DayTimesProposal(
      date: day, workingHours: 540..<1020, availableMinutes: 0,
      placements: [], unscheduled: [due, started, timed, task("flexible")])
    let tomorrow = try #require(offer.tomorrowKey)
    #expect(tomorrow == "2027-01-01")
    let selection = ReviewTomorrowSelection(
      movingTo: tomorrow, tasks: offer.remainderRows,
      suggestedIDs: offer.suggestedMoveIDs)
    #expect(offer.remainderRows.filter { selection[$0] }.map(\.id) == ["flexible"])
    #expect(offer.selectingRemainder(["unrelated"]) == nil)
  }

  @Test(arguments: [false, true])
  func onlyConfirmedTasksMoveAndAcceptingTimesKeepsTheRest(mobile: Bool) async throws {
    let core = try await makeSeededInMemoryCore()
    let day = try #require(try await core.loadToday().logicalDay)
    let tasks = try await core.loadToday().tasks.filter { $0.status.isActionable && $0.delegation?.state != .assistant }
    try #require(tasks.count >= 3)
    _ = try await core.saveDayTimes(date: day, times: [.init(taskID: tasks[0].id, time: 900..<930)])
    let original = try await core.loadToday()
    let kept = try await core.loadTask(id: tasks[0].id)
    let moved = try await core.loadTask(id: tasks[1].id)
    let placed = try await core.loadTask(id: tasks[2].id)
    let proposal = DayTimesProposal(
      date: day, workingHours: 540..<1020, availableMinutes: 30,
      placements: [.init(task: placed, time: 720..<750)], unscheduled: [kept, moved])
    let phone = MobileStore(core: core, todayString: { day })
    let mac = AppStore(core: core)
    await phone.adoptToday(original)
    mac.today = original
    phone.proposedDayTimes = proposal
    mac.proposedDayTimes = proposal
    var stale = proposal
    stale.unscheduled.reverse()
    var commits = 0
    let manager = UndoManager()
    manager.groupsByEvent = false
    for offer in [stale, proposal] {
      let ids: Set<String> = [moved.id, placed.id]
      if mobile {
        await phone.moveUnscheduledSuggestionToTomorrow(from: offer, selectedIDs: ids) { commits += 1 }
      } else {
        manager.beginUndoGrouping()
        await mac.moveUnscheduledSuggestionToTomorrow(from: offer, selectedIDs: ids, undoManager: manager) {
          commits += 1
        }
        manager.endUndoGrouping()
      }
      if offer == stale { #expect(commits == 0) }
    }
    #expect(commits == 1)
    let remaining = try #require(mobile ? phone.proposedDayTimes : mac.proposedDayTimes)
    #expect(remaining.unscheduled.isEmpty)
    #expect(remaining.placements == proposal.placements)
    #expect(
      try await core.loadTask(id: moved.id).plannedDate
        == PlannedDayBridge.storageDate(forLogicalDay: day, addingDays: 1))
    #expect(try await core.loadTask(id: placed.id).plannedDate == placed.plannedDate)
    if mobile {
      #expect(phone.undoOffer?.isSchedule == true)
      await phone.performUndoOffer()
      await phone.useSuggestedDayTimes()
    } else {
      try #require(manager.canUndo)
      manager.undo()
      for _ in 0..<80 {
        if try await core.loadTask(id: moved.id).plannedDate == moved.plannedDate { break }
        try await Task.sleep(for: .milliseconds(25))
      }
      await mac.acceptSuggestedDayTimes(undoManager: nil)
    }
    let restored = try await core.loadTask(id: moved.id)
    #expect(restored.plannedDate == moved.plannedDate)
    #expect(restored.deferCount == moved.deferCount)
    #expect(try await core.loadTask(id: kept.id).plannedTime == 900..<930)
    #expect(try await core.loadTask(id: placed.id).plannedTime == 720..<750)
  }

  @Test
  func failedMoveLeavesBothPreviewsAvailableForRetry() async throws {
    let preview = try await makeSeededInMemoryCore()
    let core = StubCoreService(preview: preview)
    let original = try await preview.loadToday()
    let day = try #require(original.logicalDay)
    let task = try #require(original.tasks.first)
    let proposal = DayTimesProposal(
      date: day, workingHours: 540..<1020, availableMinutes: 0,
      placements: [], unscheduled: [task])
    core.deferUnscheduledError = .validation(field: "date", message: "Could not defer the task.")
    let mac = AppStore(core: core)
    mac.today = original
    mac.proposedDayTimes = proposal
    let phone = MobileStore(core: core, todayString: { day })
    await phone.adoptToday(original)
    phone.proposedDayTimes = proposal
    await mac.moveUnscheduledSuggestionToTomorrow(from: proposal, selectedIDs: Set(proposal.unscheduled.map(\.id)))
    await phone.moveUnscheduledSuggestionToTomorrow(from: proposal, selectedIDs: Set(proposal.unscheduled.map(\.id)))
    #expect(mac.proposedDayTimes == proposal)
    #expect(phone.proposedDayTimes == proposal)
    #expect(mac.errorMessage != nil)
    #expect(phone.errorMessage != nil)
    #expect(!phone.isSavingDayTimes)
    #expect(try await preview.loadTask(id: task.id).plannedTime == task.plannedTime)
  }

  @Test
  func aReplayedMoveCannotDeferTheSameTaskTwice() async throws {
    let core = try await makeSeededInMemoryCore()
    let original = try await core.loadToday()
    let day = try #require(original.logicalDay)
    let task = try #require(original.tasks.filter(\.status.isActionable).first)
    var proposal = DayTimesProposal(
      date: day, workingHours: 540..<1020, availableMinutes: 0,
      placements: [], unscheduled: [task])
    let moved = try await core.deferUnscheduledTasks(in: proposal)
    #expect(moved.changedIDs == [task.id])
    let retry = try await core.deferUnscheduledTasks(in: proposal)
    #expect(retry.changedIDs.isEmpty)
    #expect(retry.skipped == [task.id])
    proposal.date = try #require(LorvexDateFormatters.ymdUTCAddingDays(day, days: 1))
    proposal.unscheduled = moved.changedTasks
    let future = try await core.deferUnscheduledTasks(in: proposal)
    #expect(future.changedIDs.isEmpty)
    #expect(future.skipped == [task.id])
  }

  @Test(arguments: [false, true])
  func onlyUnchangedTasksMove(mobile: Bool) async throws {
    let core = try await makeSeededInMemoryCore()
    let original = try await core.loadToday()
    let day = try #require(original.logicalDay)
    let tasks = original.tasks.filter(\.status.isActionable)
    try #require(tasks.count >= 2)
    let retimed = tasks[0]
    let untouched = tasks[1]
    let proposal = DayTimesProposal(
      date: day, workingHours: 540..<1020, availableMinutes: 0,
      placements: [], unscheduled: [retimed, untouched])
    let time = retimed.plannedTime == 900..<930 ? 950..<980 : 900..<930
    _ = try await core.saveDayTimes(
      date: day,
      times: [
        .init(taskID: retimed.id, time: time)
      ]
        + tasks.dropFirst().compactMap { task in
          task.time(on: day).map { LorvexTaskTime(taskID: task.id, time: $0) }
        })
    let revised = try await core.loadTask(id: retimed.id)
    if mobile {
      let phone = MobileStore(core: core, todayString: { day })
      await phone.adoptToday(original)
      phone.proposedDayTimes = proposal
      await phone.moveUnscheduledSuggestionToTomorrow(from: proposal, selectedIDs: Set(proposal.unscheduled.map(\.id)))
      #expect(phone.proposedDayTimes == nil)
      #expect(phone.errorMessage == ReviewTaskChange.unmovedNotice(titles: [retimed.title]))
    } else {
      let mac = AppStore(core: core)
      mac.today = original
      mac.proposedDayTimes = proposal
      // Read the notice as the preview closes. Background reconciliation
      // can outlast the toast, whose expiry has separate coverage.
      @MainActor final class Notice {
        var text: String?
      }
      let notice = Notice()
      withObservationTracking {
        _ = mac.proposedDayTimes
      } onChange: {
        MainActor.assumeIsolated { notice.text = mac.toastMessage }
      }
      await mac.moveUnscheduledSuggestionToTomorrow(from: proposal, selectedIDs: Set(proposal.unscheduled.map(\.id)))
      #expect(mac.proposedDayTimes == nil)
      #expect(mac.errorMessage == nil)
      let expected = try #require(ReviewTaskChange.unmovedNotice(titles: [retimed.title]))
      #expect(notice.text == expected)
    }
    let kept = try await core.loadTask(id: retimed.id)
    #expect(kept.plannedTime == time)
    #expect(kept.plannedDate == revised.plannedDate)
    let moved = try await core.loadTask(id: untouched.id)
    #expect(moved.plannedDate == PlannedDayBridge.storageDate(forLogicalDay: day, addingDays: 1))
  }
}

@MainActor
@Suite("Committing changes to the schedule")
struct DayScheduleCommitTests {
  @Test(arguments: [false, true])
  func aWriteThatLandsWhileAcceptingWins(mobile: Bool) async throws {
    let preview = try await makeSeededInMemoryCore()
    let core = StubCoreService(preview: preview)
    let date = try #require(try await preview.loadToday().logicalDay)
    _ = try await preview.saveDayTimes(date: date, times: [])
    let store = AppStore(core: core)
    let phone = MobileStore(core: core, todayString: { date })
    if mobile { await phone.suggestDayTimes() } else { await store.suggestDayTimes() }
    let proposal = try #require(mobile ? phone.proposedDayTimes : store.proposedDayTimes)
    try #require(proposal.placements.count >= 2)
    let first = proposal.placements[0]
    let second = proposal.placements[1]
    let newTask = try await preview.createTask(title: "Confirm venue", notes: "")
    let edited = first.time == 1140..<1170 ? 1170..<1200 : 1140..<1170
    core.beforeDayTimesWrite = {
      _ = try await preview.saveDayTimes(
        date: date,
        times: [
          .init(taskID: first.id, time: edited), .init(taskID: newTask.id, time: 1200..<1210),
        ])
    }

    if mobile { await phone.useSuggestedDayTimes() } else { await store.acceptSuggestedDayTimes(undoManager: nil) }

    #expect(try await preview.loadTask(id: first.id).plannedTime == edited)
    #expect(try await preview.loadTask(id: newTask.id).plannedTime == 1200..<1210)
    #expect(try await preview.loadTask(id: second.id).plannedTime == second.time)
  }

  @Test("Mac and mobile fill gaps before offering to move personal time", arguments: [false, true])
  func keepAppointmentsByDefault(mobile: Bool) async throws {
    let core = try makeInMemoryCore()
    let day = try #require(try await core.loadToday().logicalDay)
    let today = try #require(PlannedDayBridge.storageDate(forLogicalDay: day))
    let fixed = try await core.createTask(
      .init(
        title: "Review with team", estimatedMinutes: 15, plannedDate: today, plannedTime: 900..<960))
    let flexible = try await core.createTask(.init(title: "Read", estimatedMinutes: 30, plannedDate: today))
    let mac = AppStore(core: core)
    let phone = MobileStore(core: core, todayString: { day })
    if mobile { await phone.suggestDayTimes() } else { await mac.suggestDayTimes() }
    var draft = try #require(mobile ? phone.proposedDayTimes : mac.proposedDayTimes)
    #expect(draft.keepsScheduledTimes && draft.canCompareKeepingTimes)
    #expect(draft.placements.first { $0.id == fixed.id }?.time == 900..<960)
    let read = try #require(draft.placements.first { $0.id == flexible.id })
    #expect(!read.time.overlaps(900..<960))
    let original = draft
    draft.keepScheduledTimes(false)
    #expect(draft.placements.first { $0.id == fixed.id }?.time != 900..<960)
    #expect(try await core.loadTask(id: flexible.id).plannedTime == nil)
    draft.keepScheduledTimes(true)
    #expect(draft == original)
    if mobile { await phone.useSuggestedDayTimes() } else { await mac.acceptSuggestedDayTimes(undoManager: nil) }
    #expect(try await core.loadTask(id: fixed.id).plannedTime == 900..<960)
    #expect(try await core.loadTask(id: flexible.id).plannedTime == read.time)
  }

  @Test("The morning catch-up uses a gap between saved blocks and never pins a missed task")
  func keepUpcomingButReplanMissedTasks() async throws {
    let core = try makeInMemoryCore()  // 08:00
    let date = try #require(try await core.loadToday().logicalDay)
    let today = try #require(PlannedDayBridge.storageDate(forLogicalDay: date))
    let missed = try await core.createTask(
      .init(
        title: "Notes", estimatedMinutes: 20, plannedDate: today, plannedTime: 420..<480))
    func suggest() async throws -> DayTimesProposal {
      try await core.proposeDayTimes(
        date: date, options: .init(workingHoursStart: "08:00", workingHoursEnd: "10:00", includesCalendarEvents: false))
    }
    let early = try await suggest()
    #expect(!early.canCompareKeepingTimes)
    let current = try await core.createTask(.init(title: "Class", plannedDate: today, plannedTime: 470..<500))
    let reserved = try await core.createTask(.init(title: "Prep", plannedDate: today, plannedTime: 500..<515))
    _ = try await core.delegateTask(id: reserved.id, request: nil)
    let later = try await core.createTask(.init(title: "Meet", plannedDate: today, plannedTime: 535..<600))
    var draft = try await suggest()
    draft.keepScheduledTimes(true)
    #expect(draft.hasSuggestedTimes && draft.keepsScheduledTimes)
    #expect(draft.placements.map(\.id) == [current.id, reserved.id, missed.id, later.id])
    #expect(draft.placements.map(\.time) == [470..<500, 500..<515, 515..<535, 535..<600])
    let live = try await core.loadToday()
    #expect(draft.preview(in: live)?.addedOrMoved == [missed.id: 515..<535])
    draft.keepScheduledTimes(false)
    #expect(draft.preview(in: live)?.addedOrMoved[reserved.id] == nil)
    draft.keepScheduledTimes(true)
    let commit = try await core.commitDayTimes(.accept(draft))
    let undo = try #require(commit.undo)
    #expect(try await core.loadTask(id: missed.id).plannedTime == 515..<535)
    _ = try await core.commitDayTimes(.restore(undo))
    #expect(try await core.loadTask(id: missed.id).plannedTime == 420..<480)
    #expect(try await core.loadTask(id: current.id).plannedTime == 470..<500)
    #expect(try await core.loadTask(id: later.id).plannedTime == 535..<600)
  }

  @Test("A protected task spanning the entire window is context, never a change to accept")
  func keepFullSchedule() async throws {
    let core = try makeInMemoryCore()
    let date = try #require(try await core.loadToday().logicalDay)
    let today = try #require(PlannedDayBridge.storageDate(forLogicalDay: date))
    let fixed = try await core.createTask(
      .init(
        title: "Afternoon class", estimatedMinutes: 15, plannedDate: today, plannedTime: 780..<960))
    let separate = try await core.createTask(.init(title: "Read", estimatedMinutes: 30, plannedDate: today))
    var draft = try await core.proposeDayTimes(
      date: date, options: .init(workingHoursStart: "14:00", workingHoursEnd: "15:00", includesCalendarEvents: false))
    #expect(!draft.keepsScheduledTimes)
    draft.keepScheduledTimes(true)
    #expect(draft.placements.map(\.id) == [fixed.id])
    #expect(draft.placements.first?.time == 780..<960)
    #expect(draft.unscheduled.map(\.id) == [separate.id])
    #expect(draft.placesNothing && !draft.hasSuggestedTimes && draft.losingTimes.isEmpty)
    #expect(try await core.commitDayTimes(.accept(draft)).undo == nil)
    draft.resolveRemainder()
    draft.keepScheduledTimes(false)
    #expect(!draft.canCompareKeepingTimes && draft.keepsScheduledTimes && draft.unscheduled.isEmpty)
  }

  @Test("Clear Times and Undo respect the handoff at the moment of each edit")
  func personalScheduleClearing() async throws {
    let core = try await makeSeededInMemoryCore()
    let day = try #require(try await core.loadToday().logicalDay)
    let today = try #require(PlannedDayBridge.storageDate(forLogicalDay: day))
    let held = try await core.createTask(.init(title: "Compare quotes", plannedDate: today, plannedTime: 600..<630))
    let mine = try await core.createTask(.init(title: "Book tickets", plannedDate: today, plannedTime: 640..<660))
    let reply = try await core.createTask(.init(title: "Review draft", plannedDate: today, plannedTime: 670..<700))
    _ = try await core.delegateTask(id: held.id, request: nil)
    _ = try await core.delegateTask(id: reply.id, request: nil)
    _ = try await core.returnDelegatedTask(id: reply.id, result: "Ready")
    let reviewed = DayTimesClear(today: try await core.loadToday(), date: day)
    #expect(reviewed.times[held.id] == nil)
    #expect(reviewed.times[reply.id] == 670..<700)
    let fresh = try await core.createTask(.init(title: "Just added", plannedDate: today, plannedTime: 750..<780))
    let cleared = try await core.commitDayTimes(.clear(reviewed))
    #expect(try await core.loadTask(id: fresh.id).plannedTime == 750..<780)
    #expect(!cleared.clearedTasks.contains { $0.id == held.id })
    #expect(try await core.loadTask(id: held.id).plannedTime == 600..<630)
    #expect(try await core.loadTask(id: mine.id).plannedTime == nil)
    #expect(try await core.loadTask(id: reply.id).plannedTime == nil)

    _ = try await core.delegateTask(id: mine.id, request: nil)
    let undo = try #require(cleared.undo)
    _ = try await core.commitDayTimes(.restore(undo))
    #expect(try await core.loadTask(id: mine.id).plannedTime == nil)
    #expect(try await core.loadTask(id: reply.id).plannedTime == 670..<700)
  }

  @Test("The preview distinguishes saved, new and changed times and names only actual removals")
  func scheduleChangePreview() async throws {
    let core = try await makeSeededInMemoryCore()
    let day = try #require(try await core.loadToday().logicalDay)
    let today = try #require(PlannedDayBridge.storageDate(forLogicalDay: day))
    let a = try await core.createTask(.init(title: "Lunch", plannedDate: today, plannedTime: 720..<750))
    let b = try await core.createTask(.init(title: "Errand", plannedDate: today))
    let c = try await core.createTask(.init(title: "Meeting prep", plannedDate: today, plannedTime: 820..<850))
    let d = try await core.createTask(.init(title: "Walk", plannedDate: today, plannedTime: 890..<910))
    var proposal = DayTimesProposal(
      date: day, workingHours: 540..<1020, availableMinutes: 480,
      placements: [
        .init(task: a, time: 720..<750), .init(task: b, time: 750..<770),
        .init(task: c, time: 820..<865),
      ], unscheduled: [d])
    #expect(proposal.placements.map(proposal.change) == [.unchanged, .added, .moved(from: 820..<850)])
    #expect(proposal.losingTimes.map(\.id) == [d.id])
    let before = try await core.loadToday()
    let preview = try #require(proposal.preview(in: before))
    #expect(preview.addedOrMoved == [b.id: 750..<770, c.id: 820..<865])
    var clock = Calendar(identifier: .gregorian)
    clock.timeZone = .gmt
    func draw(_ snapshot: TodaySnapshot, _ preview: DayTimesProposal.Preview? = nil) throws -> [CalendarGridTaskBlock] {
      let days = CalendarGridModel.buildDays(
        rangeStart: today, dayCount: 1, calendar: clock, events: [],
        tasks: snapshot.tasks.filter { $0.time(on: day) != nil }, preview: preview,
        dayKeyFor: { LorvexDateFormatters.ymdUTC.string(from: $0) })
      return try #require(days.first).taskBlocks
    }
    func slots(_ blocks: [CalendarGridTaskBlock]) -> [String: Range<Int>] {
      Dictionary(uniqueKeysWithValues: blocks.map { ($0.task.id, $0.startMin..<$0.endMin) })
    }
    let draft = try draw(before, preview)
    #expect(slots(draft)[d.id] == nil)
    #expect(slots(draft)[b.id] == 750..<770)
    #expect(slots(draft)[c.id] == 820..<865)
    // Clicking a new or moved block opens its saved task, never a draft copy.
    let newBlock = try #require(draft.first { $0.task.id == b.id })
    #expect(newBlock.task.plannedTime == nil)
    #expect(draft.first { $0.task.id == c.id }?.task.plannedTime == 820..<850)
    let stillSaved = try await core.loadToday()
    #expect(try slots(draw(stillSaved)) == slots(draw(before)))
    let receipt = try await core.commitDayTimes(.accept(proposal))
    let after = try await core.loadToday()
    #expect(try slots(draw(after)) == slots(draft))
    #expect(proposal.preview(in: after) == nil)
    #expect(receipt.clearedTasks.map(\.id) == [d.id])
    #expect(try await core.loadTask(id: a.id).plannedTime == 720..<750)
    #expect(try await core.loadTask(id: c.id).plannedTime == 820..<865)
    proposal.placements = []
    #expect(proposal.losingTimes.isEmpty)
  }

  @Test("A confirmation cannot erase a new time or a newly delegated slot")
  func staleScheduleClear() async throws {
    let core = try await makeSeededInMemoryCore()
    let day = try #require(try await core.loadToday().logicalDay)
    let today = try #require(PlannedDayBridge.storageDate(forLogicalDay: day))
    let changed = try await core.createTask(.init(title: "Call", plannedDate: today, plannedTime: 610..<640))
    let held = try await core.createTask(.init(title: "Research", plannedDate: today, plannedTime: 660..<690))
    let reviewed = DayTimesClear(today: try await core.loadToday(), date: day)
    #expect(reviewed.times[held.id] != nil)
    _ = try await core.saveDayTimes(
      date: day,
      times: [
        .init(taskID: changed.id, time: 710..<735), .init(taskID: held.id, time: 660..<690),
      ])
    _ = try await core.delegateTask(id: held.id, request: nil)
    let result = try await core.commitDayTimes(.clear(reviewed))
    #expect(result.undo == nil)
    #expect(try await core.loadTask(id: changed.id).plannedTime == 710..<735)
    #expect(try await core.loadTask(id: held.id).plannedTime == 660..<690)
  }

  @Test
  func undoRestoresOnlyTheTimesItClearedAndOffersRedo() async throws {
    let core = try await makeSeededInMemoryCore()
    let date = try #require(try await core.loadToday().logicalDay)
    let tasks = try await core.loadToday().tasks.filter(\.status.isActionable)
    try #require(tasks.count >= 2)
    let a = tasks[0].id
    let b = tasks[1].id
    let c = try await core.createTask(title: "Check delivery", notes: "").id
    _ = try await core.saveDayTimes(
      date: date,
      times: [
        .init(taskID: a, time: 600..<630), .init(taskID: b, time: 650..<680),
      ])
    let store = AppStore(core: core)
    store.today = try await core.loadToday()
    let manager = UndoManager()
    manager.groupsByEvent = false
    manager.beginUndoGrouping()
    await store.clearDayTimes(undoManager: manager)
    manager.endUndoGrouping()
    #expect(try await core.loadTask(id: a).plannedTime == nil)
    _ = try await core.saveDayTimes(
      date: date,
      times: [
        .init(taskID: b, time: 830..<850), .init(taskID: c, time: 900..<940),
      ])
    manager.undo()
    #expect(manager.canRedo)
    try await waitForTime(core, id: a, time: 600..<630)
    #expect(try await core.loadTask(id: b).plannedTime == 830..<850)
    #expect(try await core.loadTask(id: c).plannedTime == 900..<940)
    if manager.canRedo {
      manager.redo()
      try await waitForTime(core, id: a, time: nil)
      #expect(try await core.loadTask(id: b).plannedTime == 830..<850)
      #expect(try await core.loadTask(id: c).plannedTime == 900..<940)
    }
  }

  private func waitForTime(_ core: SwiftLorvexCoreService, id: String, time: Range<Int>?) async throws {
    for _ in 0..<80 {
      if try await core.loadTask(id: id).plannedTime == time { return }
      try await Task.sleep(for: .milliseconds(50))
    }
    Issue.record("Schedule did not reach the requested state")
  }
}

@MainActor
@Suite("Undoing schedule edits from a mobile device")
struct MobileDayScheduleUndoTests {
  @Test
  func undoRestoresADueOnlyTaskWithoutAssigningAPlan() async throws {
    let core = try await makeSeededInMemoryCore()
    let date = try #require(try await core.loadToday().logicalDay)
    let day = try #require(PlannedDayBridge.storageDate(forLogicalDay: date, addingDays: 0))
    let task = try await core.createTask(
      TaskCreateDraft(
        title: "Collect poster", estimatedMinutes: 20, dueDate: day))
    #expect(task.plannedDate == nil)
    let store = MobileStore(core: core, todayString: { date })
    await store.refresh()
    store.proposedDayTimes = DayTimesProposal(
      date: date, workingHours: 540..<1020, availableMinutes: 60,
      placements: [.init(task: task, time: 810..<830)])

    await store.useSuggestedDayTimes()
    #expect(try await core.loadTask(id: task.id).plannedTime == 810..<830)
    #expect(store.undoOffer?.message == MobileUndoCopy.timesSaved)
    await store.performUndoOffer()
    let restored = try await core.loadTask(id: task.id)
    #expect(restored.plannedDate == nil)
    #expect(restored.plannedTime == nil)
    #expect(restored.dueDate == task.dueDate)
    #expect(store.undoOffer == nil)
    #expect(store.errorMessage == nil)
  }

  @Test
  func undoOfClearRespectsLaterChangesAndRepeatedTaps() async throws {
    let core = try await makeSeededInMemoryCore()
    let today = try await core.loadToday()
    let date = try #require(today.logicalDay)
    let tasks = today.tasks.filter(\.status.isActionable)
    try #require(tasks.count >= 2)
    let a = tasks[0].id
    let b = tasks[1].id
    _ = try await core.saveDayTimes(
      date: date,
      times: [
        .init(taskID: a, time: 660..<680), .init(taskID: b, time: 700..<720),
      ])
    let store = MobileStore(core: core, todayString: { date })
    await store.refresh()
    await store.clearDayTimes()
    #expect(store.undoOffer?.message == MobileUndoCopy.timesCleared)
    _ = try await core.saveDayTimes(date: date, times: [.init(taskID: b, time: 780..<800)])
    await store.performUndoOffer()
    await store.performUndoOffer()
    #expect(try await core.loadTask(id: a).plannedTime == 660..<680)
    #expect(try await core.loadTask(id: b).plannedTime == 780..<800)
    #expect(store.undoOffer == nil)
    #expect(store.errorMessage == nil)
  }

  @Test
  func unchangedAndFailedWritesDontOfferUndo() async throws {
    let core = StubCoreService(preview: try await makeSeededInMemoryCore())
    let date = try #require(try await core.loadToday().logicalDay)
    _ = try await core.saveDayTimes(date: date, times: [])
    let store = MobileStore(core: core, todayString: { date })
    await store.refresh()
    await store.clearDayTimes()
    #expect(store.undoOffer == nil)
    await store.suggestDayTimes()
    let suggestion = try #require(store.proposedDayTimes)
    core.beforeDayTimesWrite = { throw LorvexCoreError.unsupportedOperation("Write unavailable") }
    await store.useSuggestedDayTimes()
    #expect(store.proposedDayTimes == suggestion)
    #expect(!store.isSavingDayTimes)
    #expect(store.errorMessage != nil)
    #expect(store.undoOffer == nil)
  }
}
