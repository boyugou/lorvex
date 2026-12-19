import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

/// The product time zone moves the logical day without moving the real clock:
/// Pacific/Pago_Pago is 25 hours behind Pacific/Kiritimati, so at any instant
/// the second zone's calendar day is one or two days after the first's.
private let earlierProductZone = "Pacific/Pago_Pago"
private let laterProductZone = "Pacific/Kiritimati"

private func rolloverYmdAddingDays(_ day: String, _ days: Int) -> String {
  LorvexDateFormatters.ymdUTCAddingDays(day, days: days) ?? day
}

/// A store whose logical day is the earlier zone's, refreshed once, plus the
/// preferences suite name to remove afterwards.
@MainActor
private func makeRolloverStore() async throws -> (
  store: AppStore, core: SwiftLorvexCoreService, suite: String
) {
  let suite = "AppStoreReviewDayRollover.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suite))
  defaults.removePersistentDomain(forName: suite)
  let core = try makeInMemoryCore()
  _ = try await core.setPreference(key: "timezone", value: earlierProductZone)
  let store = AppStore(core: core, defaults: defaults)
  await store.refresh()
  return (store, core, suite)
}

/// Moves the logical day forward and lets the store see it, as the refresh at
/// midnight does.
@MainActor
private func rollToTheNextDay(_ store: AppStore, _ core: SwiftLorvexCoreService) async throws {
  _ = try await core.setPreference(key: "timezone", value: laterProductZone)
  await store.refresh()
}

/// Choosing today in the date strip, or pressing Today, goes back to following
/// today. A Mac app stays open for days, so a pinned copy of that day would keep
/// the Day scope on a day that has ended.
@MainActor
@Test
func appStoreReviewDayChosenAsTodayFollowsTheLogicalDay() async throws {
  let (store, core, suite) = try await makeRolloverStore()
  defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
  let firstDay = store.logicalTodayDateString
  await store.selectReviewDay(rolloverYmdAddingDays(firstDay, -1))
  await store.selectReviewDay(firstDay)
  #expect(store.selectedReviewDate == firstDay)

  try await rollToTheNextDay(store, core)

  #expect(store.logicalTodayDateString > firstDay)
  #expect(store.selectedReviewDate == store.logicalTodayDateString)
  #expect(store.isViewingCurrentDay)
}

/// A day the user opened on purpose stays open when the clock passes midnight.
@MainActor
@Test
func appStoreReviewDayStaysOnAPastDayTheUserChose() async throws {
  let (store, core, suite) = try await makeRolloverStore()
  defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
  let pastDay = rolloverYmdAddingDays(store.logicalTodayDateString, -2)
  await store.selectReviewDay(pastDay)

  try await rollToTheNextDay(store, core)

  #expect(store.selectedReviewDate == pastDay)
}

/// Text typed on the last day and not yet saved is written to that day before
/// the logical day moves, so it is not attached to the new day by an autosave
/// that fires after midnight.
@MainActor
@Test
func appStoreSavesAnUnsavedReviewToItsOwnDayWhenTheDayRollsOver() async throws {
  let (store, core, suite) = try await makeRolloverStore()
  defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
  let firstDay = store.logicalTodayDateString
  store.dailyReviewSummaryDraft = "Typed just before midnight"

  try await rollToTheNextDay(store, core)

  let saved = try await core.loadDailyReview(date: firstDay)
  #expect(saved?.summary == "Typed just before midnight")
  #expect(store.dailyReviewSummaryDraft.isEmpty)
  let newDay = try await core.loadDailyReview(date: store.selectedReviewDate)
  #expect(newDay == nil)
}

@MainActor
@Test(arguments: [false, true])
func macRolloverKeepsTheDraftEditableWhenSavingFails(todayOnly: Bool) async throws {
  let db = try makeInMemoryCore()
  _ = try await db.setPreference(key: "timezone", value: earlierProductZone)
  let originalDay = try #require(try await db.loadToday().logicalDay)
  _ = try await db.upsertDailyReviewPreservingLinks(
    date: originalDay, summary: "", mood: 2,
    energyLevel: nil, wins: nil, blockers: nil, learnings: nil)
  let core = StubCoreService(preview: db)
  let suite = "AppStoreRolloverFailure.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suite))
  defer { defaults.removePersistentDomain(forName: suite) }
  let store = AppStore(core: core, defaults: defaults)
  await store.refresh()
  let first = store.selectedReviewDate
  store.dailyReviewWinsDraft = "Finished the outline"
  core.upsertDailyReviewError = .unsupportedOperation("write unavailable")
  _ = try await db.setPreference(key: "timezone", value: laterProductZone)
  if todayOnly {
    await store.performSelectiveInboundReload([.today])
  } else {
    await store.refresh()
  }
  let next = store.logicalTodayDateString
  #expect(next > first)
  #expect(store.selectedReviewDate == first)
  #expect(store.selectedReviewDayIsEditable)
  #expect(store.dailyReviewWinsDraft == "Finished the outline")
  await store.selectReviewDay(next)
  #expect(store.selectedReviewDate == first)

  // Even a failed read must keep the base for merging a later peer edit.
  core.loadTodayError = .unsupportedOperation("read unavailable")
  await store.refresh()
  core.loadTodayError = nil
  _ = try await db.upsertDailyReviewPreservingLinks(
    date: first, summary: "", mood: 4,
    energyLevel: nil, wins: nil, blockers: nil, learnings: nil)
  await store.refresh()
  core.upsertDailyReviewError = nil
  await store.selectReviewDay(next)
  #expect(store.selectedReviewDate == next)
  #expect(try await db.loadDailyReview(date: first)?.wins == "Finished the outline")
  #expect(try await db.loadDailyReview(date: first)?.mood == 4)
  #expect(try await db.loadDailyReview(date: next) == nil)
}

@MainActor
@Test
func macRolloverReadsTheNewEntryWhenATodayUpdateArrivesFirst() async throws {
  let (store, core, suite) = try await makeRolloverStore()
  defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
  let old = store.selectedReviewDate
  store.dailyReviewSummaryDraft = "Sent the drawings"
  await store.flushDailyReviewDraftIfNeeded()
  _ = try await core.setPreference(key: "timezone", value: laterProductZone)
  let next = try #require(try await core.loadToday().logicalDay)
  _ = try await core.upsertDailyReviewPreservingLinks(
    date: next, summary: "Meet the printer", mood: nil,
    energyLevel: nil, wins: nil, blockers: nil, learnings: nil)
  await store.performSelectiveInboundReload([.today])
  #expect(store.selectedReviewDate == next)
  for _ in 0..<100 where store.dailyReview?.date != next { try await Task.sleep(for: .milliseconds(10)) }
  #expect(store.dailyReviewSummaryDraft == "Meet the printer")
  #expect(try await core.loadDailyReview(date: old)?.summary == "Sent the drawings")
}
