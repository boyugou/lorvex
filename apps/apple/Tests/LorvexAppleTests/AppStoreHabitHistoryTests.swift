import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

@Suite("Mac check-in history")
@MainActor
struct AppStoreHabitHistoryTests {
  private func setup(_ core: SwiftLorvexCoreService, target: Int = 1) async throws -> (AppStore, String) {
    let habit = try await core.createHabit(
      name: "Draw", cue: nil, icon: nil, color: nil, targetCount: target, cadence: .daily,
      milestoneTarget: nil)
    let store = AppStore(core: core)
    await store.refresh()
    store.selection = .habits
    store.selectedHabitID = habit.id
    await store.loadHabitDetail(id: habit.id)
    return (store, habit.id)
  }

  @Test("Past edits update the chart without moving today's ring or losing partial counts")
  func counted() async throws {
    let core = try await makeSeededInMemoryCore()
    let (store, id) = try await setup(core, target: 3)
    let today = store.logicalTodayDateString
    let prior = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: -1))
    let live = try #require(await store.habitHistoryReading(id: id, key: today))
    #expect(await store.changeHabitDay(live, by: .add)?.count == 1)
    let empty = try #require(await store.habitHistoryReading(id: id, key: prior))
    #expect(!empty.isToday && empty.count == 0)
    let one = try #require(await store.changeHabitDay(empty, by: .add))
    #expect(await store.changeHabitDay(one, by: .skip) == nil)
    let two = try #require(await store.changeHabitDay(one, by: .add))
    let full = try #require(await store.changeHabitDay(two, by: .add))
    #expect(full.isMet)
    #expect(await store.changeHabitDay(full, by: .add) == nil)
    #expect(await store.changeHabitDay(full, by: .remove) == two)
    #expect(store.orderedHabits.first { $0.id == id }?.completionsToday == 1)
    let detail = try #require(store.habitDetail(for: id))
    #expect(detail.completions.completions.first { $0.completedDate == prior }?.value == 2)
    #expect(store.habitStats(for: id) == detail.stats)
    #expect(store.selectedHabitID == id)
  }

  @Test("A skip is reversible, and completing a skipped day clears only that skip")
  func skip() async throws {
    let core = try await makeSeededInMemoryCore()
    let (store, id) = try await setup(core)
    let key = try #require(HabitHistoryWindow(today: store.logicalTodayDateString)?.first)
    let blank = try #require(await store.habitHistoryReading(id: id, key: key))
    let skipped = try #require(await store.changeHabitDay(blank, by: .skip))
    #expect(skipped.skipped)
    #expect(store.habitDetail(for: id)?.stats.recentSkips.contains(key) == true)
    #expect(await store.changeHabitDay(skipped, by: .unskip) == blank)
    #expect(await store.changeHabitDay(blank, by: .skip) == skipped)
    let done = try #require(await store.changeHabitDay(skipped, by: .add))
    #expect(done.isMet && !done.skipped)
    #expect(store.habitDetail(for: id)?.stats.recentSkips.contains(key) == false)
    #expect(await store.changeHabitDay(done, by: .remove) == blank)
  }

  @Test("Stale controls cannot double count, apply to an archived habit or reset a reduced goal")
  func peer() async throws {
    let core = try await makeSeededInMemoryCore()
    let (store, id) = try await setup(core, target: 4)
    let key = store.logicalTodayDateString
    let initial = try #require(await store.habitHistoryReading(id: id, key: key))
    async let first = store.changeHabitDay(initial, by: .add)
    async let second = store.changeHabitDay(initial, by: .add)
    _ = await (first, second)
    let one = try #require(await store.habitHistoryReading(id: id, key: key))
    #expect(one.count == 1)
    _ = try await core.adjustHabitCompletion(id: id, date: key, delta: 1)
    let actual = try #require(await store.changeHabitDay(one, by: .add))
    #expect(actual.count == 2)
    _ = try await core.updateHabit(
      id: id, name: nil, cue: .unset, color: nil, icon: nil, targetCount: 1, archived: nil)
    let revised = try #require(await store.changeHabitDay(actual, by: .remove))
    #expect(revised.count == 2 && revised.target == 1)
    let single = try #require(await store.changeHabitDay(revised, by: .remove))
    #expect(single.count == 1)
    _ = try await core.updateHabit(
      id: id, name: nil, cue: .unset, color: nil, icon: nil, targetCount: nil, archived: true)
    #expect(await store.changeHabitDay(single, by: .remove) == nil)
    #expect(try await core.getHabitCompletions(id: id, from: key, to: key, limit: 1).completions.first?.value == 1)
  }

  @Test("Civil date limits include leap day and never offer future or malformed keys")
  func bounds() async throws {
    let core = try await makeSeededInMemoryCore()
    let (store, id) = try await setup(core)
    let today = store.logicalTodayDateString
    for offset in [-371, 1] {
      let key = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: offset))
      #expect(await store.habitHistoryReading(id: id, key: key) == nil)
    }
    #expect(await store.habitHistoryReading(id: id, key: String(today.prefix(8)) + "00") == nil)
    let leap = try #require(HabitHistoryWindow(today: "2024-03-01"))
    #expect(leap.dates.contains(try #require(LorvexDateFormatters.utcMidnight(ofDayKey: "2024-02-29"))))
    #expect(leap.dates.upperBound.timeIntervalSince(leap.dates.lowerBound) == 370 * 86_400)
  }
}
