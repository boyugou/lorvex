import Foundation
import LorvexCore

extension AppStore {
  var memory: MemorySnapshot? {
    get { memoryStorage.memory }
    set { memoryStorage.memory = newValue }
  }

  var memoryEntries: [MemoryEntry] { memoryStorage.memory?.entries ?? [] }

  var memoryKeyDraft: String {
    get { memoryStorage.memoryKeyDraft }
    set { memoryStorage.memoryKeyDraft = newValue }
  }

  var memoryContentDraft: String {
    get { memoryStorage.memoryContentDraft }
    set { memoryStorage.memoryContentDraft = newValue }
  }

  var isSavingMemory: Bool { memoryStorage.isSavingMemory }

  /// The original key of the entry being edited, or `nil` when composing a new
  /// entry. The composer reads this to show its edit banner and Cancel control.
  var memoryEditingKey: String? { memoryStorage.originalEntry?.key }

  /// Names the draft the composer holds, for the editor of its content: one
  /// draft keeps one editor while it is saved, renamed, or refreshed.
  var memoryDraftGeneration: Int { memoryStorage.draftGeneration }

  private var hasUnsavedMemoryChanges: Bool {
    memoryKeyDraft != (memoryStorage.originalEntry?.key ?? "")
      || memoryContentDraft != (memoryStorage.originalEntry?.content ?? "")
  }

  /// Opening a note and looking at it must not bump its timestamp. A
  /// change to either field can be saved once both have meaningful text.
  var canSaveMemoryDraft: Bool {
    !memoryKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !memoryContentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !isSavingMemory && hasUnsavedMemoryChanges
  }

  func loadMemory() async {
    await perform {
      adoptReloadedMemoryPreservingDraft(try await core.loadMemory())
    }
  }

  /// Adopt a refreshed memory snapshot without overwriting composer text. If a
  /// peer deleted the entry being edited, the draft becomes a create instead of
  /// retaining a rename source that no longer exists.
  func adoptReloadedMemoryPreservingDraft(_ loaded: MemorySnapshot) {
    memoryStorage.memory = loaded
    guard let key = memoryEditingKey else { return }
    guard let refreshed = loaded.entries.first(where: { $0.key == key }) else {
      memoryStorage.originalEntry = nil
      return
    }
    if refreshed != memoryStorage.originalEntry, !hasUnsavedMemoryChanges {
      setMemoryDraft(from: refreshed)
    }
  }

  /// Pass nil for New Memory. A declined switch leaves both fields intact;
  /// reopening the active composer preserves even a partially typed rename.
  @discardableResult
  func beginEditingMemory(_ entry: MemoryEntry?, discardingChanges: Bool = false) -> Bool {
    if memoryEditingKey == entry?.key { return true }
    guard discardingChanges || !hasUnsavedMemoryChanges else { return false }
    memoryStorage.draftGeneration += 1
    setMemoryDraft(from: entry)
    return true
  }

  private func setMemoryDraft(from entry: MemoryEntry?) {
    memoryStorage.originalEntry = entry
    memoryKeyDraft = entry?.key ?? ""
    memoryContentDraft = entry?.content ?? ""
  }

  /// Abandon an in-progress edit or new draft, returning the composer to its
  /// empty create state.
  func cancelEditingMemory() {
    clearMemoryDraft()
  }

  func clearMemoryDraft() {
    memoryStorage.draftGeneration += 1
    setMemoryDraft(from: nil)
  }

  @discardableResult
  func saveMemoryDraft(onDraftCleared: (() -> Void)? = nil) async -> Bool {
    guard canSaveMemoryDraft else { return false }
    memoryStorage.isSavingMemory = true
    defer { memoryStorage.isSavingMemory = false }
    // What this save submits: the composer is reset afterwards only when it still
    // holds it, so text typed or an entry opened while the save was in flight is
    // not wiped along with it.
    let submitted = (
      key: memoryStorage.memoryKeyDraft, content: memoryStorage.memoryContentDraft,
      editing: memoryEditingKey
    )
    let originalKey = submitted.editing
    // Editing an entry under a new key is a rename, not a second entry. Route it
    // through the atomic core rename (one transaction, one in-place record edit)
    // so a crash can't leave the old + new keys both present.
    guard
      let written = await performCanonicalMutation({
        if let originalKey,
          originalKey != submitted.key.trimmingCharacters(in: .whitespacesAndNewlines)
        {
          try await core.renameMemory(
            oldKey: originalKey, newKey: submitted.key, content: submitted.content)
        } else if originalKey == nil {
          try await core.createMemory(key: submitted.key, content: submitted.content)
        } else {
          try await core.upsertMemory(key: submitted.key, content: submitted.content)
        }
      })
    else { return false }
    // If editing continues on the entry this save wrote, its next save must
    // update the key just written. Deferred so it reads the composer after
    // the draft below may have been cleared.
    defer {
      if memoryEditingKey == originalKey, originalKey != nil || memoryKeyDraft == submitted.key {
        memoryStorage.originalEntry = written
      }
    }
    // The write committed, so the save counts as saved even when the list
    // fails to reload.
    await reconcileAfterCommittedMutation(source: "macos.memory.save.reconcile") {
      let reloaded = try await core.loadMemory()
      lorvexAnimated(LorvexDesign.Motion.quick) {
        memoryStorage.memory = reloaded
      }
    }
    feedbackProvider.playFeedback(.contentSaved)
    if memoryStorage.memoryKeyDraft == submitted.key,
      memoryStorage.memoryContentDraft == submitted.content,
      memoryEditingKey == originalKey
    {
      clearMemoryDraft()
      onDraftCleared?()
    }
    return true
  }

  @discardableResult
  func deleteMemoryEntry(_ entry: MemoryEntry) async -> Bool {
    guard !isSavingMemory else { return false }
    memoryStorage.isSavingMemory = true
    defer { memoryStorage.isSavingMemory = false }
    guard await performCanonicalMutation({ try await core.deleteMemory(key: entry.key) }) != nil
    else { return false }
    await reconcileAfterCommittedMutation(source: "macos.memory.delete.reconcile") {
      let reloaded = try await core.loadMemory()
      lorvexAnimated(LorvexDesign.Motion.quick) {
        memoryStorage.memory = reloaded
      }
    }
    // The composer was editing the deleted entry: reset it, so a later Save
    // cannot recreate the entry or rename a key that no longer exists.
    if memoryEditingKey == entry.key {
      clearMemoryDraft()
    }
    return true
  }
}
