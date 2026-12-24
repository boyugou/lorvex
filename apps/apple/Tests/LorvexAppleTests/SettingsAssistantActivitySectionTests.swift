#if os(macOS)
  import AppKit
  import GRDB
  @testable import LorvexCore
  import SwiftUI
  import Testing

  @testable import LorvexApple

  /// Opening Settings › Assistant loads the stored log retention into the
  /// activity group's picker. That load once counted as a choice whenever
  /// the stored policy was not the default, so every appearance of the pane
  /// saved the policy again: a synced preference write and an `ai_changelog`
  /// row each time. The section is hosted in an offscreen window, which is
  /// never shown, so its load runs as it does in Settings.
  @MainActor
  @Test func assistantActivitySectionSavesNothingWhenItAppears() async throws {
    let core = try await makeSeededInMemoryCore()
    let store = AppStore(core: core)
    #expect(await store.saveChangelogRetentionPolicy(.days(30)))
    func changelogRows() throws -> Int {
      try core.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM ai_changelog") ?? 0 }
    }
    let before = try changelogRows()

    let hosting = NSHostingView(
      rootView: Form { SettingsAssistantActivitySection(store: store) }.formStyle(.grouped))
    let window = NSWindow(
      contentRect: NSRect(x: -20_000, y: -20_000, width: 640, height: 300),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = hosting
    defer { window.contentView = nil }
    for _ in 0..<20 {
      hosting.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(50))
    }

    #expect(try changelogRows() == before)
  }

  @MainActor
  @Test func aTaskAnAssistantArchivedComesBackToItsList() async throws {
    let core = try makeInMemoryCore()
    let task = try await core.createTask(title: "Old idea", notes: "")
    _ = try await core.archiveTask(id: task.id)
    let store = AppStore(core: core)
    await store.loadTaskWorkspace()
    #expect(store.taskWorkspaceStorage.openTasks.isEmpty)

    await store.restoreArchivedTasks([task.id])

    #expect(store.taskWorkspaceStorage.openTasks.map(\.id) == [task.id])
    #expect(store.errorMessage == nil)
  }

  @MainActor
  @Test func tasksAnAssistantCreatedTogetherAreArchivedAndRestored() async throws {
    let core = try makeInMemoryCore()
    let mine = try await core.createTask(title: "Call Anna", notes: "")
    let created = try await SwiftLorvexCoreService.$currentInitiator.withValue(
      SwiftLorvexCoreService.ChangelogInitiator.assistant
    ) {
      try await SwiftLorvexCoreService.$currentMCPTool.withValue("batch_create_tasks") {
        try await core.batchCreateTasks([
          TaskCreateDraft(title: "Book the room"), TaskCreateDraft(title: "Send the invitations"),
          TaskCreateDraft(title: "Order the food"),
        ])
      }
    }.map(\.id)
    _ = try await core.completeTask(id: created[2])
    let store = AppStore(core: core)
    await store.loadTaskWorkspace()
    var entry = try #require(try await core.loadAssistantActivity(limit: 1).entries.first)
    #expect(entry.items.filter(entry.canArchive).map(\.id) == Array(created.prefix(2)), "a finished one stays")

    await store.archiveTasks(entry.items.filter(entry.canArchive).map(\.id))

    #expect(store.taskWorkspaceStorage.openTasks.map(\.id) == [mine.id])
    entry = try #require(try await core.loadAssistantActivity(limit: 1).entries.first)
    #expect(!entry.items.contains(where: entry.canArchive))
    #expect(entry.items.filter(\.isArchived).map(\.id) == Array(created.prefix(2)))

    await store.restoreArchivedTasks(entry.items.filter(\.isArchived).map(\.id))

    #expect(Set(store.taskWorkspaceStorage.openTasks.map(\.id)) == Set([mine.id] + created.prefix(2)))
    #expect(store.errorMessage == nil)
  }

  @MainActor
  @Test func aTaskAnAssistantCompletedIsReopenedFromItsRow() async throws {
    let core = try makeInMemoryCore()
    let ids = [
      try await core.createTask(title: "Call Anna", notes: "").id,
      try await core.createTask(title: "Buy milk", notes: "").id,
    ]
    try await SwiftLorvexCoreService.$currentInitiator.withValue(
      SwiftLorvexCoreService.ChangelogInitiator.assistant
    ) {
      try await SwiftLorvexCoreService.$currentMCPTool.withValue("batch_complete_tasks") {
        _ = try await core.batchCompleteTasks(ids: ids)
      }
    }
    let store = AppStore(core: core)
    await store.loadTaskWorkspace()
    var entry = try #require(try await core.loadAssistantActivity(limit: 1).entries.first)
    #expect(entry.facts(logicalDay: store.logicalTodayDateString) == ["Completed (2)"])

    #expect(await store.reopenAssistantFinishedTasks(entry.items) == nil)

    #expect(Set(store.taskWorkspaceStorage.openTasks.map(\.id)) == Set(ids))
    #expect(store.errorMessage == nil)
    entry = try #require(try await core.loadAssistantActivity(limit: 1).entries.first)
    #expect(entry.facts(logicalDay: store.logicalTodayDateString) == ["Completed (2)", "Reopened"])
  }
#endif
