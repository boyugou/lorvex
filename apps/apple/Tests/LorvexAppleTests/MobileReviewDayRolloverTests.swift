import Foundation
import LorvexCore
@testable import LorvexMobile
import Testing

private func rolloverYmdAddingDays(_ day: String, _ days: Int) -> String {
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: "en_US_POSIX")
  formatter.timeZone = TimeZone(secondsFromGMT: 0)
  formatter.dateFormat = "yyyy-MM-dd"
  let base = formatter.date(from: day)!
  let shifted = Calendar(identifier: .gregorian).date(byAdding: .day, value: days, to: base)!
  return formatter.string(from: shifted)
}

/// The product time zone moves the logical day without moving the real clock:
/// Pacific/Pago_Pago is 25 hours behind Pacific/Kiritimati, so at any instant
/// the second zone's calendar day is one or two days after the first's.
private let earlierProductZone = "Pacific/Pago_Pago"
private let laterProductZone = "Pacific/Kiritimati"

/// A store whose logical day is the earlier zone's, refreshed once.
@MainActor
private func makeRolloverStore() async throws -> (store: MobileStore, core: SwiftLorvexCoreService) {
  let core = try makeInMemoryCore()
  _ = try await core.setPreference(key: "timezone", value: earlierProductZone)
  let store = MobileStore(core: core)
  await store.refresh()
  return (store, core)
}

/// Moves the logical day forward and lets the store see it, as the refresh at
/// midnight does.
@MainActor
private func rollToTheNextDay(_ store: MobileStore, _ core: SwiftLorvexCoreService) async throws {
  _ = try await core.setPreference(key: "timezone", value: laterProductZone)
  await store.refresh()
}

/// The Day review opens on today. A phone keeps the app alive overnight, so the
/// refresh that sees the new day must carry a review that was showing today to
/// the new today; otherwise the page shows yesterday as read-only each morning.
@MainActor
@Test
func mobileStoreReviewDayFollowsTheLogicalDayAcrossMidnight() async throws {
  let (store, core) = try await makeRolloverStore()
  let firstDay = store.logicalTodayString
  #expect(store.selectedReviewDate == firstDay)

  try await rollToTheNextDay(store, core)

  let secondDay = store.logicalTodayString
  #expect(secondDay > firstDay)
  #expect(store.selectedReviewDate == secondDay)
  #expect(store.selectedReviewDayIsEditable)
}

/// A day the user opened on purpose stays open when the clock passes midnight.
@MainActor
@Test
func mobileStoreReviewDayStaysOnAPastDayTheUserChose() async throws {
  let (store, core) = try await makeRolloverStore()
  let pastDay = rolloverYmdAddingDays(store.logicalTodayString, -2)
  await store.selectReviewDay(pastDay)

  try await rollToTheNextDay(store, core)

  #expect(store.selectedReviewDate == pastDay)
}

/// The clock changed while the user was editing a win. A checkpointed
/// draft is just as important as a dirty one: focus belongs to its date.
@MainActor
@Test(arguments: [false, true])
func mobileReviewKeepsWritingOnTheFocusedDayAcrossMidnight(alreadySaved: Bool) async throws {
  let (store, core) = try await makeRolloverStore()
  await store.loadDailyReviewDraft()
  let day = store.selectedReviewDate
  store.focusedJournalDate = day
  store.dailyReviewDraft.wins = "A first step"
  if alreadySaved { #expect(await store.flushDailyReviewDraftIfNeeded()) }

  try await rollToTheNextDay(store, core)

  let today = store.logicalTodayString
  #expect(today > day)
  #expect(store.selectedReviewDate == day)
  #expect(store.selectedReviewDayIsEditable)
  #expect(store.reviewDraftDate == day)
  #expect(store.dailyReviewDraft.wins == "A first step")
  #expect(try await core.loadDailyReview(date: day)?.wins == "A first step")
  store.dailyReviewDraft.wins += " and a second"
  await store.returnReviewToToday()
  #expect(store.selectedReviewDate == today)
  #expect(store.dailyReviewDraft.wins.isEmpty)
  #expect(try await core.loadDailyReview(date: today) == nil)
  #expect(try await core.loadDailyReview(date: day)?.wins == "A first step and a second")
}

/// Text typed on the last day and not yet saved is written to that day before
/// the page moves on, so it is neither lost nor attached to the new day.
@MainActor
@Test
func mobileStoreSavesAnUnsavedReviewToItsOwnDayWhenTheDayRollsOver() async throws {
  let (store, core) = try await makeRolloverStore()
  let firstDay = store.logicalTodayString
  await store.loadDailyReviewDraft()
  store.dailyReviewDraft.summary = "Typed just before midnight"

  try await rollToTheNextDay(store, core)

  let saved = try await core.loadDailyReview(date: firstDay)
  #expect(saved?.summary == "Typed just before midnight")
  #expect(store.selectedReviewDate == store.logicalTodayString)
  #expect(store.dailyReviewDraft.summary.isEmpty)
  let newDay = try await core.loadDailyReview(date: store.selectedReviewDate)
  #expect(newDay == nil)
  #expect(store.reviewDraftDate == store.selectedReviewDate)
  store.dailyReviewDraft.summary = "First note of the new day"
  await store.flushAutosaveDraftsBeforeSuspension()
  #expect(try await core.loadDailyReview(date: store.selectedReviewDate)?.summary == "First note of the new day")
}

@MainActor
@Test(arguments: [false, true])
func mobileRolloverKeepsTheDraftEditableWhenSavingFails(todayOnly: Bool) async throws {
  let db = try makeInMemoryCore()
  _ = try await db.setPreference(key: "timezone", value: earlierProductZone)
  let originalDay = try #require(try await db.loadToday().logicalDay)
  _ = try await db.upsertDailyReviewPreservingLinks(
    date: originalDay, summary: "", mood: 2,
    energyLevel: nil, wins: nil, blockers: nil, learnings: nil)
  let core = StubCoreService(preview: db)
  let store = MobileStore(core: core)
  await store.refresh()
  await store.loadDailyReviewDraft()
  let first = store.selectedReviewDate
  store.dailyReviewDraft.wins = "Finished the outline"
  core.upsertDailyReviewError = .unsupportedOperation("write unavailable")
  _ = try await db.setPreference(key: "timezone", value: laterProductZone)
  if todayOnly {
    await store.reloadInboundDomains([.today])
  } else {
    await store.refresh()
  }
  let next = store.logicalTodayString
  #expect(next > first)
  #expect(store.selectedReviewDate == first)
  #expect(store.selectedReviewDayIsEditable)
  #expect(store.dailyReviewDraft.wins == "Finished the outline")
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
func mobileRolloverSavesTextTypedWhileTheLastWriteIsPending() async throws {
  let db = try makeInMemoryCore()
  _ = try await db.setPreference(key: "timezone", value: earlierProductZone)
  let core = StubCoreService(preview: db)
  let store = MobileStore(core: core)
  await store.refresh()
  await store.loadDailyReviewDraft()
  let old = store.selectedReviewDate
  store.dailyReviewDraft.summary = "First line"
  let gate = ReviewGate()
  core.upsertDailyReviewGate = { await gate.hold() }
  _ = try await db.setPreference(key: "timezone", value: laterProductZone)
  let refresh = Task { await store.reloadInboundDomains([.today]) }
  await gate.waitUntilHeld()
  core.upsertDailyReviewGate = nil
  store.dailyReviewDraft.summary += " and a last thought"
  await gate.release()
  await refresh.value
  #expect(store.reviewDraftDate == store.logicalTodayString)
  #expect(store.selectedReviewDate > old)
  #expect(store.dailyReviewDraft.summary.isEmpty)
  #expect(try await db.loadDailyReview(date: old)?.summary == "First line and a last thought")
}
