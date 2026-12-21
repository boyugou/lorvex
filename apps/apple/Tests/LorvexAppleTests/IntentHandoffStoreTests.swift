import Foundation
import LorvexCore
import LorvexSystemIntents
import SwiftUI
import Testing

@testable import LorvexApple
@testable import LorvexSystemIntents

@Test
func intentHandoffStoreUsesSharedKeysAndSinglePendingTarget() {
  let suiteName = "LorvexIntentHandoffStoreTests.\(UUID().uuidString)"
  let defaults = UserDefaults(suiteName: suiteName)!
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = LorvexIntentHandoffStore(defaults: defaults)

  store.storeDestination(SidebarSelection.calendar.rawValue)

  #expect(defaults.string(forKey: LorvexIntentHandoffKeys.destination) == "calendar")
  #expect(store.consumeDestination() == "calendar")
  #expect(store.consumeDestination() == nil)

  store.storeDestination(SidebarSelection.today.rawValue)
  store.storeTask("task-from-system")

  #expect(defaults.string(forKey: LorvexIntentHandoffKeys.destination) == nil)
  #expect(store.consumeTaskID() == "task-from-system")
  #expect(store.consumeTaskID() == nil)
}

@Test
func intentHandoffStoreKeepsOnePendingQuickAction() {
  let suiteName = "LorvexIntentHandoffQuickActionTests.\(UUID().uuidString)"
  let defaults = UserDefaults(suiteName: suiteName)!
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = LorvexIntentHandoffStore(defaults: defaults)

  store.storeQuickAction(.quickCapture)

  #expect(
    defaults.string(forKey: LorvexIntentHandoffKeys.quickAction)
      == LorvexQuickAction.quickCapture.rawValue)
  #expect(store.consumeQuickAction() == .quickCapture)
  #expect(store.consumeQuickAction() == nil)

  // The newest request replaces an older one of any other kind, so the app
  // never applies two requests for one tap.
  store.storeTask("task-from-system")
  store.storeQuickAction(.openToday)
  #expect(store.consumeTaskID() == nil)
  #expect(store.consumeQuickAction() == .openToday)

  store.storeQuickAction(.quickCapture)
  store.storeDestination(SidebarSelection.calendar.rawValue)
  #expect(store.consumeQuickAction() == nil)
  #expect(store.consumeDestination() == "calendar")

  store.storeQuickAction(.quickCapture)
  store.clear()
  #expect(store.consumeQuickAction() == nil)
}

@Test
func intentHandoffStoreDropsAQuickActionThatNamesNothing() {
  let suiteName = "LorvexIntentHandoffUnknownActionTests.\(UUID().uuidString)"
  let defaults = UserDefaults(suiteName: suiteName)!
  defer { defaults.removePersistentDomain(forName: suiteName) }
  let store = LorvexIntentHandoffStore(defaults: defaults)

  defaults.set("com.lorvex.apple.notAnAction", forKey: LorvexIntentHandoffKeys.quickAction)

  #expect(store.consumeQuickAction() == nil)
  #expect(defaults.string(forKey: LorvexIntentHandoffKeys.quickAction) == nil)
}

@MainActor
@Test("A shortcut's destination is applied while the app is already frontmost")
func storedHandoffIsAppliedWithoutAnActivation() async throws {
  let suiteName = "IntentHandoffStoreTests.\(UUID().uuidString)"
  defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
  try await LorvexIntentHandoffStore.withMainActorScopedSuiteName(suiteName) {
    let store = AppStore(core: try makeInMemoryCore())
    await store.refresh()
    let observer = Task { await store.observeIntentHandoffs() }
    defer { observer.cancel() }
    await Task.yield()
    #expect(store.selection == .today)

    LorvexIntentHandoffStore().storeDestination(SidebarSelection.habits.rawValue)

    for _ in 0..<400 where store.selection != .habits {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(store.selection == .habits)
  }
}

@MainActor
@Test("A shortcut opens a task that no loaded list holds, and a refresh leaves it open")
func storedTaskHandoffLoadsATaskOutsideEveryList() async throws {
  let suiteName = "IntentHandoffStoreTests.\(UUID().uuidString)"
  defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
  try await LorvexIntentHandoffStore.withMainActorScopedSuiteName(suiteName) {
    let core = try makeInMemoryCore()
    let task = try await core.createTask(title: "Finished last month", notes: "")
    _ = try await core.completeTask(id: task.id)
    let store = AppStore(core: core)
    await store.refresh()
    #expect(store.selectedTask == nil)

    LorvexIntentHandoffStore().storeTask(task.id)
    await store.applyPendingIntentHandoff()?.value
    await store.refresh()

    #expect(store.selection == .tasks)
    #expect(store.selectedTask?.id == task.id)
    #expect(store.errorMessage == nil)
  }
}
