import Foundation
import LorvexCore

extension MobileStore {
  public var canSaveMemoryDraft: Bool {
    !memoryKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !memoryContentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !isSavingMemory
  }

  public func loadMemorySnapshot() async {
    do {
      memory = try await core.loadMemory()
    } catch {
      await presentUserFacingError(error)
    }
  }

  public func beginEditingMemory(_ entry: MemoryEntry) {
    memoryEditingKey = entry.key
    memoryKeyDraft = entry.key
    memoryContentDraft = entry.content
  }

  public func clearMemoryDraft() {
    memoryEditingKey = nil
    memoryKeyDraft = ""
    memoryContentDraft = ""
  }

  /// Saves the shared new-entry draft and selects the saved entry. The draft
  /// keeps its text, which the composer shows while it slides away; the
  /// composer's presenter clears it once the sheet is gone.
  @discardableResult
  public func saveMemoryDraft() async -> Bool {
    guard canSaveMemoryDraft else { return false }
    isSavingMemory = true
    defer { isSavingMemory = false }
    let originalKey = memoryEditingKey
    // Editing an entry under a new key is an atomic rename (one in-place record
    // edit), not an upsert-new-then-delete-old pair that could leave both keys
    // present on a crash between the two writes.
    guard
      let saved = await performCanonicalMutation({
        if let originalKey,
          originalKey != memoryKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        {
          try await core.renameMemory(
            oldKey: originalKey, newKey: memoryKeyDraft, content: memoryContentDraft)
        } else if originalKey == nil {
          try await core.createMemory(key: memoryKeyDraft, content: memoryContentDraft)
        } else {
          try await core.upsertMemory(key: memoryKeyDraft, content: memoryContentDraft)
        }
      })
    else { return false }
    await reconcileAfterCommittedMutation(source: "ios.memory.save.reconcile") {
      memory = try await core.loadMemory()
    }
    adoptSavedMemoryEntry(saved, replacing: originalKey)
    // Select the entry that was just saved. `loadMemory` returns entries
    // ordered by key, so `entries.first` would jump the detail pane to the
    // alphabetically-first entry instead of the one the user wrote.
    selectedMemoryKey = saved.id
    feedbackProvider.playFeedback(.contentSaved)
    return true
  }

  /// Save an edit made in the modal editor sheet, which owns its own draft rather
  /// than the shared new-entry draft (`memoryKeyDraft`/`memoryContentDraft`).
  /// Keeping the two separate means opening the editor for an existing entry never
  /// clobbers text the user left half-typed in the New Memory sheet. Editing under
  /// a new key is an atomic rename (one in-place record edit), not an
  /// upsert-new-then-delete-old pair.
  @discardableResult
  public func saveMemoryEntryEdit(originalKey: String, newKey: String, content: String) async -> Bool
  {
    let trimmedKey = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedKey.isEmpty, !trimmedContent.isEmpty, !isSavingMemory else { return false }
    isSavingMemory = true
    defer { isSavingMemory = false }
    guard
      let saved = await performCanonicalMutation({
        if originalKey != trimmedKey {
          try await core.renameMemory(
            oldKey: originalKey, newKey: trimmedKey, content: trimmedContent)
        } else {
          try await core.upsertMemory(key: trimmedKey, content: trimmedContent)
        }
      })
    else { return false }
    await reconcileAfterCommittedMutation(source: "ios.memory.edit.reconcile") {
      memory = try await core.loadMemory()
    }
    adoptSavedMemoryEntry(saved, replacing: originalKey)
    selectedMemoryKey = saved.id
    feedbackProvider.playFeedback(.contentSaved)
    return true
  }

  /// Puts `saved` in the loaded memory in place of the entry under
  /// `originalKey`, when the reload after the save did not bring it, so the
  /// list shows the saved entry and selecting it finds it.
  private func adoptSavedMemoryEntry(_ saved: MemoryEntry, replacing originalKey: String?) {
    guard var snapshot = memory, !snapshot.entries.contains(where: { $0.id == saved.id }) else {
      return
    }
    snapshot.entries.removeAll { $0.key == originalKey }
    snapshot.entries.append(saved)
    snapshot.entries.sort { $0.key < $1.key }
    memory = snapshot
  }

  @discardableResult
  public func deleteMemoryEntry(_ entry: MemoryEntry) async -> Bool {
    guard !isSavingMemory else { return false }
    isSavingMemory = true
    defer { isSavingMemory = false }

    guard await performCanonicalMutation({ try await core.deleteMemory(key: entry.key) }) != nil
    else { return false }
    await reconcileAfterCommittedMutation(source: "ios.memory.delete.reconcile") {
      memory = try await core.loadMemory()
    }
    if selectedMemoryKey == entry.id {
      selectedMemoryKey = nil
    }
    if memoryEditingKey == entry.key {
      clearMemoryDraft()
    }
    return true
  }

  @discardableResult
  public func deleteMemoryEntries(_ entries: some Sequence<MemoryEntry>) async -> Bool {
    let entries = Array(entries)
    guard !entries.isEmpty, !isSavingMemory else {
      return false
    }
    let keysToDelete = stableUniqueMemoryKeys(entries.map(\.key))

    isSavingMemory = true
    defer { isSavingMemory = false }

    // Each delete is its own transaction; a mid-batch failure leaves the earlier
    // deletions committed. Stop on the first failure but ALWAYS reconcile the
    // entries + selection/draft against the store, so a partial batch never leaves
    // the UI showing an already-deleted memory or a selection or composer pointing
    // at one.
    var caught: Error?
    for key in keysToDelete {
      do {
        _ = try await core.deleteMemory(key: key)
      } catch {
        caught = error
        break
      }
    }

    memory = (try? await core.loadMemory()) ?? memory
    let liveKeys = Set(memory?.entries.map(\.key) ?? [])
    if let selectedMemoryKey, !liveKeys.contains(selectedMemoryKey) {
      self.selectedMemoryKey = nil
    }
    if let memoryEditingKey, !liveKeys.contains(memoryEditingKey) {
      clearMemoryDraft()
    }

    if let caught {
      await presentUserFacingError(caught)
      return false
    }
    return true
  }

  private func stableUniqueMemoryKeys(_ keys: [MemoryEntry.ID]) -> [MemoryEntry.ID] {
    var seen = Set<MemoryEntry.ID>()
    return keys.filter { seen.insert($0).inserted }
  }
}
