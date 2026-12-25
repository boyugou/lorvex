import Foundation
import LorvexCore
import Testing

@testable import LorvexMobile

@Suite("A week of check-ins in mobile habit detail")
@MainActor
struct MobileHabitDayTests {
  @Test("Seven touch targets fit the 375 pt phone with pre-iOS 26 margins")
  func sevenDatesFit() {
    let content = 375 - 2 * (20 + LorvexDesign.Spacing.m)
    #expect(MobileHabitDetailPanel.weekFits(contentWidth: content))
    #expect(!MobileHabitDetailPanel.weekFits(contentWidth: content - 20))
  }

  private func days(_ store: MobileStore, _ id: String) throws -> [MobileHabitDay] {
    let habit = try #require(store.habits?.habits.first { $0.id == id })
    return MobileHabitDay.recent(
      habit: habit, today: store.logicalTodayString, detail: store.habitDetail(for: id))
  }

  @Test("A new daily habit keeps its goal and expands progress for a partial day")
  func firstCheckIn() async throws {
    let core = try makeInMemoryCore()
    let habit = try await core.createHabit(
      name: "Water", cue: nil, icon: nil, color: nil, targetCount: 3, cadence: .daily, milestoneTarget: 14)
    let store = MobileStore(core: core)
    await store.refresh()
    #expect(await store.loadHabitDetail(id: habit.id))
    let first = try #require(store.habitDetail(for: habit.id))
    #expect(first.isFirstDailyCheckIn(for: habit))
    var changed = habit
    changed.frequencyType = "times_per_week"
    #expect(!first.isFirstDailyCheckIn(for: changed))
    changed = habit
    changed.targetCount = 1
    #expect(!first.isFirstDailyCheckIn(for: changed))
    changed = habit
    changed.id = "other"
    #expect(!first.isFirstDailyCheckIn(for: changed))
    let today = try #require(days(store, habit.id).last)
    #expect(await store.changeHabitDay(today, by: .add))
    let partial = try #require(store.habitDetail(for: habit.id))
    #expect(!partial.isFirstDailyCheckIn(for: habit))
  }

  @Test("Dated edits use the selected date, refresh today and never reset a whole tally")
  func editCounts() async throws {
    let core = try await makeSeededInMemoryCore()
    let habit = try await core.createHabit(
      name: "Water", cue: nil, icon: nil, color: nil, targetCount: 3, cadence: .daily, milestoneTarget: nil)
    let store = MobileStore(core: core)
    await store.refresh()
    let today = store.logicalTodayString
    let prior = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: -1))
    _ = try await core.completeHabit(id: habit.id, date: prior)
    #expect(try days(store, habit.id).map(\.id) == [today])
    #expect(await store.loadHabitDetail(id: habit.id))
    let initial = try days(store, habit.id)
    try #require(initial.count == 7)
    #expect(initial[5].id == prior)
    #expect(initial[5].count == 1)
    #expect(await store.changeHabitDay(initial[5], by: .add))
    #expect(await !store.changeHabitDay(initial[5], by: .add))
    let partial = try days(store, habit.id)
    #expect(partial[5].count == 2)
    #expect(partial[6].count == 0)
    #expect(await !store.changeHabitDay(partial[5], by: .skip))
    #expect(await store.changeHabitDay(partial[5], by: .add))
    let full = try days(store, habit.id)
    #expect(full[5].isMet)
    #expect(await !store.changeHabitDay(full[5], by: .add))
    #expect(await store.changeHabitDay(full[5], by: .remove))
    #expect(await store.changeHabitDay(full[6], by: .add))
    let final = try days(store, habit.id)
    #expect(final[5].count == 2)
    #expect(final[6].count == 1)
    #expect(final[6].isToday)
    #expect(!final[5].isToday)
    let stored = try await core.getHabitCompletions(id: habit.id, from: prior, to: today, limit: 2)
    #expect(
      Dictionary(uniqueKeysWithValues: stored.completions.map { ($0.completedDate, $0.value) })
        == [prior: 2, today: 1])
  }

  @Test("A lower goal preserves a larger tally, including batch actions and one-step corrections")
  func lowerTarget() async throws {
    let core = try await makeSeededInMemoryCore()
    let habit = try await core.createHabit(
      name: "Read", cue: nil, icon: nil, color: nil, targetCount: 5, cadence: .daily, milestoneTarget: nil)
    let store = MobileStore(core: core)
    let date = try #require(LorvexDateFormatters.ymdUTCAddingDays(store.logicalTodayString, days: -1))
    _ = try await core.adjustHabitCompletion(id: habit.id, date: date, delta: .max)
    _ = try await core.updateHabit(
      id: habit.id, name: nil, cue: .unset, color: nil, icon: nil, targetCount: 1, archived: nil)
    _ = try await core.completeHabit(id: habit.id, date: date)
    _ = try await core.batchCompleteHabits(ids: [habit.id], date: date)
    _ = try await core.adjustHabitCompletion(id: habit.id, date: date, delta: 1)
    await store.refresh()
    #expect(await store.loadHabitDetail(id: habit.id))
    let previous = try #require(days(store, habit.id).first { $0.id == date })
    #expect(previous.count == 5 && previous.target == 1 && !previous.canAdd)
    #expect(await store.changeHabitDay(previous, by: .remove))
    #expect(try days(store, habit.id).first { $0.id == date }?.count == 4)
    let cleared = try await core.adjustHabitCompletion(id: habit.id, date: date, delta: .min)
    #expect(cleared.habits.first { $0.id == habit.id }?.completionsToday == 0)
  }

  @Test("An excused day can be restored or checked in, without changing today")
  func skipAndRestore() async throws {
    let core = try await makeSeededInMemoryCore()
    let habit = try await core.createHabit(
      name: "Draw", cue: nil, icon: nil, color: nil, targetCount: 1, cadence: .daily, milestoneTarget: nil)
    let store = MobileStore(core: core)
    await store.refresh()
    #expect(await store.loadHabitDetail(id: habit.id))
    func oldest() throws -> MobileHabitDay { try #require(days(store, habit.id).first) }
    let empty = try oldest()
    #expect(!empty.isToday)
    #expect(await !store.changeHabitDay(empty, by: .remove))
    #expect(await store.changeHabitDay(empty, by: .skip))
    let skipped = try oldest()
    #expect(skipped.skipped)
    let history = try #require(store.habitDetail(for: habit.id))
    #expect(!history.isFirstDailyCheckIn(for: habit))
    #expect(await store.changeHabitDay(skipped, by: .unskip))
    #expect(try oldest() == empty)
    #expect(await store.changeHabitDay(empty, by: .skip))
    #expect(await store.changeHabitDay(skipped, by: .add))
    let completed = try oldest()
    #expect(!completed.skipped && completed.isMet)
    #expect(try days(store, habit.id).last?.count == 0)
    #expect(await store.changeHabitDay(completed, by: .remove))
    #expect(try oldest() == empty)
    #expect(await store.setHabitArchived(habit, archived: true))
    #expect(await !store.changeHabitDay(empty, by: .add))
  }

  @Test("Seven civil days include leap day and cross the year boundary")
  func civilDays() async throws {
    let store = MobileStore(core: try await makeSeededInMemoryCore())
    await store.refresh()
    let habit = try #require(store.habits?.habits.first)
    #expect(await store.loadHabitDetail(id: habit.id))
    let detail = try #require(store.habitDetail(for: habit.id))
    func keys(_ today: String) -> [String] {
      MobileHabitDay.recent(habit: habit, today: today, detail: detail).map(\.id)
    }
    #expect(keys("2028-03-01").suffix(2) == ["2028-02-29", "2028-03-01"])
    #expect(keys("2027-01-01").first == "2026-12-26")
    #expect(keys("2026-03-10").count == 7)
    #expect(keys("2026-11-04").count == 7)
  }
}
