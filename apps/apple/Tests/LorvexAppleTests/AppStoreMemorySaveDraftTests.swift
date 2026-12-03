import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

/// Saving a memory entry resets the composer only when it still holds what was
/// saved: text typed, or an entry opened, while the save was in flight stays.
@MainActor
@Suite("Memory composer after a save")
struct AppStoreMemorySaveDraftTests {
  @Test("The composer is reset after a save nobody typed over")
  func resetsWhenUntouched() async throws {
    let store = AppStore(core: StubCoreService(preview: try await makeSeededInMemoryCore()))
    await store.refresh()
    store.memoryKeyDraft = "travel_notes"
    store.memoryContentDraft = "Prefers aisle seats."

    var dismissed = false
    let saved = await store.saveMemoryDraft { dismissed = true }
    #expect(dismissed)

    #expect(saved)
    #expect(store.memoryKeyDraft.isEmpty && store.memoryContentDraft.isEmpty)
  }

  @Test("Text typed while the save is in flight survives it")
  func keepsTextTypedDuringTheSave() async throws {
    let core = StubCoreService(preview: try await makeSeededInMemoryCore())
    let store = AppStore(core: core)
    await store.refresh()
    store.memoryKeyDraft = "travel_notes"
    store.memoryContentDraft = "Prefers aisle seats."
    core.loadMemoryGate = {
      await MainActor.run {
        store.memoryKeyDraft = "next_entry"
        store.memoryContentDraft = "Started typing the next one."
      }
    }

    var dismissed = false
    let saved = await store.saveMemoryDraft { dismissed = true }
    #expect(!dismissed)

    #expect(saved)
    #expect(store.memoryKeyDraft == "next_entry")
    #expect(store.memoryContentDraft == "Started typing the next one.")
  }

  @Test("A new entry under a key another entry holds is refused, and both texts are kept")
  func newEntryUnderATakenKeyIsRefused() async throws {
    let preview = try await makeSeededInMemoryCore()
    _ = try await preview.upsertMemory(key: "travel_notes", content: "Prefers aisle seats.")
    let store = AppStore(core: StubCoreService(preview: preview))
    await store.refresh()
    store.memoryKeyDraft = " travel_notes "
    store.memoryContentDraft = "Window seat please."

    let saved = await store.saveMemoryDraft()

    #expect(!saved)
    #expect(store.errorMessage != nil)
    #expect(store.memoryContentDraft == "Window seat please.")
    let stored = try await preview.loadMemory().entries.first { $0.key == "travel_notes" }
    #expect(stored?.content == "Prefers aisle seats.")
  }

  @Test("Saving an entry opened for editing under its own key still replaces its text")
  func editingAnEntryUnderItsOwnKeySaves() async throws {
    let preview = try await makeSeededInMemoryCore()
    let entry = try await preview.upsertMemory(key: "travel_notes", content: "Prefers aisle seats.")
    let store = AppStore(core: StubCoreService(preview: preview))
    await store.refresh()
    store.beginEditingMemory(entry)
    store.memoryContentDraft = "Prefers window seats."

    #expect(await store.saveMemoryDraft())
    let stored = try await preview.loadMemory().entries.first { $0.key == "travel_notes" }
    #expect(stored?.content == "Prefers window seats.")
  }

  @Test("A partially written new memory survives row selection until the user discards it")
  func newMemorySwitchProtectsEitherField() async throws {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    await store.loadMemory()
    let entry = try #require(store.memoryEntries.first)
    for (key, content) in [("my key", ""), ("", "my text")] {
      store.memoryKeyDraft = key
      store.memoryContentDraft = content
      #expect(store.beginEditingMemory(nil))
      #expect(!store.beginEditingMemory(entry))
      #expect(store.memoryKeyDraft == key && store.memoryContentDraft == content)
      #expect(store.memoryEditingKey == nil)
    }
    #expect(store.beginEditingMemory(entry, discardingChanges: true))
    #expect(store.memoryEditingKey == entry.key && store.memoryContentDraft == entry.content)
  }

  @Test("Reopening the same row and trying to switch preserve an unsaved rename")
  func editedMemorySwitchPreservesRename() async throws {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    await store.loadMemory()
    let first = try #require(store.memoryEntries.first)
    let second = try #require(store.memoryEntries.first { $0.key != first.key })
    #expect(store.beginEditingMemory(first))
    store.memoryKeyDraft = "unfinished rename"
    #expect(store.beginEditingMemory(first))
    #expect(!store.beginEditingMemory(second))
    #expect(!store.beginEditingMemory(nil))
    #expect(store.memoryEditingKey == first.key && store.memoryKeyDraft == "unfinished rename")
    #expect(store.beginEditingMemory(nil, discardingChanges: true))
    #expect(store.memoryEditingKey == nil && store.memoryKeyDraft.isEmpty && store.memoryContentDraft.isEmpty)
    #expect(store.beginEditingMemory(first))
    #expect(store.beginEditingMemory(second))
    #expect(store.memoryEditingKey == second.key)
  }

  @Test("Reloading adopts peer edits in a clean composer and preserves local work in a dirty one")
  func memorySwitchAfterReload() async throws {
    let core = try await makeSeededInMemoryCore()
    let store = AppStore(core: core)
    await store.loadMemory()
    let entry = try #require(store.memoryEntries.first)
    #expect(store.beginEditingMemory(entry))
    _ = try await core.upsertMemory(key: entry.key, content: "Remote update")
    await store.loadMemory()
    #expect(store.memoryContentDraft == "Remote update")
    #expect(store.beginEditingMemory(nil))
    let updated = try #require(store.memoryEntries.first { $0.key == entry.key })
    #expect(store.beginEditingMemory(updated))
    store.memoryContentDraft = "Unsaved local edit"
    _ = try await core.upsertMemory(key: entry.key, content: "Another remote update")
    await store.loadMemory()
    #expect(!store.beginEditingMemory(nil))
    #expect(store.memoryContentDraft == "Unsaved local edit")
    _ = try await core.deleteMemory(key: entry.key)
    await store.loadMemory()
    #expect(store.memoryEditingKey == nil)
    let remaining = try #require(store.memoryEntries.first)
    #expect(!store.beginEditingMemory(remaining))
    #expect(store.memoryContentDraft == "Unsaved local edit")
  }

  @Test("Typing through a rename keeps later edits attached to the renamed record")
  func memoryDraftCanSaveAgainAfterRenaming() async throws {
    let preview = try await makeSeededInMemoryCore()
    let core = StubCoreService(preview: preview)
    let store = AppStore(core: core)
    await store.loadMemory()
    let entry = try #require(store.memoryEntries.first)
    #expect(store.beginEditingMemory(entry))
    store.memoryKeyDraft = "renamed"
    core.loadMemoryGate = { await MainActor.run { store.memoryContentDraft = "More text" } }
    #expect(await store.saveMemoryDraft())
    #expect(store.memoryEditingKey == "renamed")
    #expect(!store.beginEditingMemory(nil))
    core.loadMemoryGate = nil
    #expect(await store.saveMemoryDraft())
    let entries = try await preview.loadMemory().entries
    #expect(entries.first { $0.key == "renamed" }?.content == "More text")
    #expect(!entries.contains { $0.key == entry.key })
  }

  @Test("A successful write followed by a failed reload can be retried without a duplicate")
  func canRetryMemoryAfterReloadFailure() async throws {
    let preview = try await makeSeededInMemoryCore()
    let core = StubCoreService(preview: preview)
    let store = AppStore(core: core)
    store.memoryKeyDraft = "next_trip"
    store.memoryContentDraft = "Take the train."
    core.loadMemoryGate = { throw LorvexCoreError.unsupportedOperation("Read unavailable") }
    #expect(!(await store.saveMemoryDraft()))
    #expect(store.memoryEditingKey == "next_trip")
    #expect(store.memoryContentDraft == "Take the train.")
    core.loadMemoryGate = nil
    store.memoryContentDraft = "Take the early train."
    #expect(await store.saveMemoryDraft())
    let saved = try await preview.loadMemory().entries.filter { $0.key == "next_trip" }
    #expect(saved.map(\.content) == ["Take the early train."])
  }
}
