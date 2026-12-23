import Foundation
import LorvexCore
import LorvexMobile
import Testing

@testable import LorvexApple

@MainActor
@Test("A reset forgets that the calendar offer was turned down, on both platforms")
func resetBringsTheCalendarOfferBack() throws {
  let suiteName = "test.CalendarOffer.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suiteName))
  defer { defaults.removePersistentDomain(forName: suiteName) }

  defaults.set(true, forKey: LorvexCalendarOffer.dismissedKey)
  AppSettingsStore(defaults: defaults, environment: [:]).resetToDefaults()
  #expect(!defaults.bool(forKey: LorvexCalendarOffer.dismissedKey))

  defaults.set(true, forKey: LorvexCalendarOffer.dismissedKey)
  MobileSetupPreferences(defaults: defaults).resetToDefaults()
  #expect(!defaults.bool(forKey: LorvexCalendarOffer.dismissedKey))
}

@MainActor
@Test("The Mac welcome saves a literal task to Today")
func macFirstTaskIsPlannedForToday() async throws {
  let store = AppStore(core: try makeInMemoryCore())
  await store.refresh()
  try await store.addTaskForToday("Plan tomorrow’s demo #42")
  let task = try #require(store.today.tasks.first)
  #expect(task.title == "Plan tomorrow’s demo #42")
  #expect(task.plannedDate == PlannedDayBridge.storageDate(forLogicalDay: store.logicalTodayDateString))
  #expect(task.dueDate == nil)
}
