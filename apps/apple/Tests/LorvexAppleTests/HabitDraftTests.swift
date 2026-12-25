import Foundation
import LorvexCore
import Testing

@testable import LorvexApple
@testable import LorvexMobile

/// The habit inspector's Repeat editor (main window) and a New Habit sheet
/// (Habits window) can be open at once. Each edits its own draft, so the new
/// habit gets the sheet's rhythm and the inspected habit keeps the rhythm its
/// editor chose.
@MainActor
@Test
func repeatEditorAndNewHabitSheetSaveTheirOwnRhythms() async throws {
  let store = AppStore(core: try await makeSeededInMemoryCore())
  await store.refresh()
  let habit = try #require(store.habits?.habits.first { $0.id == LorvexPreviewSeedID.eveningWalkHabit })

  let rhythm = HabitDraft(rhythmOf: habit)
  rhythm.cadenceMode = .weekly
  rhythm.weekdays = [1, 3]
  rhythm.targetCountText = "2"

  let create = HabitDraft()
  create.name = "Stretch"
  create.cadenceMode = .monthly
  create.dayOfMonth = 15
  #expect(await store.createHabit(from: create))
  await store.saveHabitRhythm(from: rhythm)

  let edited = try #require(store.habits?.habits.first { $0.id == habit.id })
  #expect(edited.frequencyType == "weekly")
  #expect(edited.weekdays == [1, 3])
  #expect(edited.targetCount == 2)
  #expect(edited.name == habit.name)
  let created = try #require(store.habits?.habits.first { $0.name == "Stretch" })
  #expect(created.frequencyType == "monthly")
  #expect(created.dayOfMonth == 15)
  #expect(store.errorMessage == nil)
}

/// The forms offer no count per day for a rhythm by the week or the month. One an assistant set is
/// shown there and stays when the rhythm changes.
@MainActor
@Test(arguments: [2, 1])
func repeatEditorKeepsACountPerDayItWasGiven(count: Int) async throws {
  let store = AppStore(core: try await makeSeededInMemoryCore())
  let habit = try await store.core.createHabit(
    name: "Swim", cue: nil, icon: nil, color: nil, targetCount: count,
    cadence: HabitCadenceInput(frequencyType: "times_per_week", perPeriodTarget: 3),
    milestoneTarget: nil, reminderTimes: [])
  await store.refresh()

  let rhythm = HabitDraft(rhythmOf: habit)
  #expect(rhythm.countsPerDay == (count > 1))
  rhythm.timesPerWeek = 4
  await store.saveHabitRhythm(from: rhythm)
  let edited = try #require(store.habits?.habits.first { $0.id == habit.id })
  #expect(edited.perPeriodTarget == 4)
  #expect(edited.targetCount == count)

  var phone = MobileHabitDraft(habit: habit)
  #expect(phone.showsPerDayTarget == (count > 1))
  #expect(!phone.hasUnsavedChanges)
  phone.timesPerWeek = 5
  #expect(phone.resolvedTargetCount == count)
}

/// A draft of a new habit has no habit to save a rhythm to.
@MainActor
@Test
func aNewHabitDraftSavesNoRhythm() async throws {
  let store = AppStore(core: try await makeSeededInMemoryCore())
  await store.refresh()
  let before = store.habits?.habits

  let draft = HabitDraft()
  draft.cadenceMode = .monthly
  await store.saveHabitRhythm(from: draft)
  #expect(store.habits?.habits == before)
}

/// A failed create leaves the sheet's draft as typed and open to a retry.
@MainActor
@Test
func aFailedHabitCreateKeepsTheDraftEditable() async throws {
  let store = AppStore(core: StubCoreService(preview: try await makeSeededInMemoryCore()))
  let draft = HabitDraft()
  draft.name = "Stretch"
  #expect(!(await store.createHabit(from: draft)))
  #expect(store.errorMessage != nil)
  #expect(draft.saveState == .editing)
  #expect(draft.name == "Stretch")
}
