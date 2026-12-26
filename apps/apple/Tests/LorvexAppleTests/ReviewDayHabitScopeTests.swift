import Foundation
import LorvexCore
import Testing

@testable import LorvexApple
@testable import LorvexMobile

/// A day review lists the habits that were due on the reviewed day: a weekly
/// habit pinned to weekdays is absent on its rest days, a monthly habit on every
/// day but its own and a times-per-week habit on every day, unless it was
/// checked in that day.
@Suite("Day review habits")
@MainActor
struct ReviewDayHabitScopeTests {
  /// 2026-05-25 is a Monday; the pinned habit is on Mondays, Wednesdays and Fridays.
  private nonisolated static let monday = "2026-05-25"
  private nonisolated static let tuesday = "2026-05-26"

  @Test("A later habit cannot turn an old review into a missed day on either platform")
  func historyStartsAtCreationOrEarlierCheckIn() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let habit = try await core.createHabit(
      name: "Walk", cue: nil, icon: nil, color: nil, targetCount: 2, cadence: .daily)
    let phone = MobileStore(core: core)
    let mac = AppStore(core: core)
    func check(_ day: String, count: Int, kept: Int) async throws {
      let ids = count == 0 ? [] : [habit.id]
      let summary = try await core.loadDaySummary(date: day)
      #expect(summary.habitsTotal == count)
      #expect(summary.habitsCompleted == kept)
      #expect(await phone.loadReviewHabits(date: day)?.map(\.id) == ids)
      #expect(await mac.loadReviewHabits(date: day)?.map(\.id) == ids)
    }
    try await check("2000-12-31", count: 0, kept: 0)
    _ = try await core.adjustHabitCompletion(id: habit.id, date: "2000-12-30", delta: 1)
    try await check("2000-12-29", count: 0, kept: 0)
    try await check("2000-12-30", count: 1, kept: 0)
    try await check("2000-12-31", count: 1, kept: 0)
    _ = try await core.adjustHabitCompletion(id: habit.id, date: "2000-12-30", delta: 1)
    try await check("2000-12-30", count: 1, kept: 1)
    _ = try await core.uncompleteHabit(id: habit.id, date: "2000-12-30")
    try await check("2000-12-31", count: 0, kept: 0)
  }

  private func coreWithAPinnedHabit() async throws -> (SwiftLorvexCoreService, LorvexHabit) {
    let core = try await makeSeededInMemoryCore()
    let gym = try await core.importHabit(
      id: UUID().uuidString.lowercased(), name: "Gym", icon: nil, color: nil, cue: nil,
      frequencyType: "weekly", weekdays: [0, 2, 4], perPeriodTarget: nil, dayOfMonth: nil,
      targetCount: 1, milestoneTarget: nil, archived: false, position: 0, createdAt: "2026-04-01T12:00:00Z")
    return (core, gym)
  }

  @Test("the phone's review leaves a habit out on its rest day")
  func phoneReviewListsOnlyTheHabitsThatAreOn() async throws {
    let (core, gym) = try await coreWithAPinnedHabit()
    let store = MobileStore(core: core, todayString: { Self.tuesday })

    let onMonday = try #require(await store.loadReviewHabits(date: Self.monday))
    let onTuesday = try #require(await store.loadReviewHabits(date: Self.tuesday))

    #expect(onMonday.contains { $0.id == gym.id })
    #expect(!onTuesday.contains { $0.id == gym.id })
    #expect(onTuesday.count == onMonday.count - 1, "the daily habits are on both days")
  }

  @Test("Only an editable, still-displayed review accepts a check-in on its own date")
  func phoneCheckInBelongsToTheDisplayedDay() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let habit = try await core.createHabit(
      name: "Stretch", cue: nil, icon: nil, color: nil, targetCount: 1, cadence: .daily, milestoneTarget: nil)
    let store = MobileStore(core: core, todayString: { Self.tuesday })
    await store.selectReviewDay(Self.monday)
    #expect(await !store.checkInReviewHabit(habit, on: Self.monday))
    await store.selectReviewDay(Self.monday, forEditing: true)
    #expect(await store.checkInReviewHabit(habit, on: Self.monday))
    let checked = try #require(await store.loadReviewHabits(date: Self.monday)?.first)
    #expect(checked.completionsToday == 1)
    await store.returnReviewToToday()
    #expect(await !store.checkInReviewHabit(checked, on: Self.monday))
    #expect(try await core.loadHabits(date: Self.tuesday).habits.first?.completionsToday == 0)
    #expect(try await core.loadHabits(date: Self.monday).habits.first?.completionsToday == 1)
    await store.selectReviewDay(Self.monday, forEditing: true)
    #expect(await store.checkInReviewHabit(checked, on: Self.monday))
    #expect(try await core.loadHabits(date: Self.monday).habits.first?.completionsToday == 0)
  }

  @Test("the Mac's review leaves a habit out on its rest day")
  func macReviewListsOnlyTheHabitsThatAreOn() async throws {
    let (core, gym) = try await coreWithAPinnedHabit()
    let store = AppStore(core: core)

    let onMonday = try #require(await store.loadReviewHabits(date: Self.monday))
    let onTuesday = try #require(await store.loadReviewHabits(date: Self.tuesday))

    #expect(onMonday.contains { $0.id == gym.id })
    #expect(!onTuesday.contains { $0.id == gym.id })
    #expect(onTuesday.count == onMonday.count - 1, "the daily habits are on both days")
  }

  @Test("a check-in made on a rest day keeps the habit on that day's review")
  func restDayCheckInStaysOnTheReview() async throws {
    let (core, gym) = try await coreWithAPinnedHabit()
    _ = try await core.completeHabit(id: gym.id, date: Self.tuesday)
    let phone = MobileStore(core: core, todayString: { Self.tuesday })
    let mac = AppStore(core: core)

    let onPhone = try #require(await phone.loadReviewHabits(date: Self.tuesday))
    let onMac = try #require(await mac.loadReviewHabits(date: Self.tuesday))

    #expect(onPhone.contains { $0.id == gym.id })
    #expect(onMac.contains { $0.id == gym.id })
  }

  @Test("a review lists a monthly habit on its day and a times-per-week habit when checked in")
  func periodHabitsAppearOnTheReviewOnlyWhenDueOrCheckedIn() async throws {
    let core = try await makeSeededInMemoryCore()
    let rent = try await core.importHabit(
      id: UUID().uuidString.lowercased(), name: "Rent", icon: nil, color: nil, cue: nil,
      frequencyType: "monthly", weekdays: [], perPeriodTarget: nil, dayOfMonth: 26,
      targetCount: 1, milestoneTarget: nil, archived: false, position: 0, createdAt: "2026-04-01T12:00:00Z")
    let run = try await core.importHabit(
      id: UUID().uuidString.lowercased(), name: "Run", icon: nil, color: nil, cue: nil,
      frequencyType: "times_per_week", weekdays: [], perPeriodTarget: 3, dayOfMonth: nil,
      targetCount: 1, milestoneTarget: nil, archived: false, position: 0, createdAt: "2026-04-01T12:00:00Z")
    let phone = MobileStore(core: core, todayString: { Self.tuesday })
    let mac = AppStore(core: core)

    let dayBefore = try #require(await phone.loadReviewHabits(date: Self.monday))
    let onItsDay = try #require(await phone.loadReviewHabits(date: Self.tuesday))
    let macOnItsDay = try #require(await mac.loadReviewHabits(date: Self.tuesday))

    #expect(!dayBefore.contains { $0.id == rent.id || $0.id == run.id })
    #expect(onItsDay.contains { $0.id == rent.id })
    #expect(macOnItsDay.contains { $0.id == rent.id })
    #expect(!onItsDay.contains { $0.id == run.id })
    #expect(!macOnItsDay.contains { $0.id == run.id })

    _ = try await core.completeHabit(id: run.id, date: Self.monday)
    let checkedInPhone = try #require(await phone.loadReviewHabits(date: Self.monday))
    let checkedInMac = try #require(await mac.loadReviewHabits(date: Self.monday))

    #expect(checkedInPhone.contains { $0.id == run.id })
    #expect(checkedInMac.contains { $0.id == run.id })
  }
}
