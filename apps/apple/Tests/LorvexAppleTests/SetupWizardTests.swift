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

@Test("Starting sync resumes the exact first task without offering sync twice")
func welcomeKeepsDraftAfterSyncRequest() {
  var draft = LorvexWelcomeDraft()
  let title = "  Review 明天 🎒 #42 "
  draft.title = title
  #expect(!draft.requestedSync)
  let destination = draft.didRequestSync()
  #expect(destination == .resumeDraft)
  #expect(draft.title == title)
  #expect(draft.requestedSync)
}

@Test("Starting sync with no first task finishes setup", arguments: ["", "  \t "])
func welcomeFinishesWithoutDraft(_ title: String) {
  var draft = LorvexWelcomeDraft()
  draft.title = title
  let destination = draft.didRequestSync()
  #expect(destination == .finish)
}
