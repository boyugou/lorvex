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

  var memoryEditConflict: MemoryEditConflict? { memoryStorage.conflict }

  /// Choosing a version only prepares the editor. Save checks that version again.
  func resolveMemoryConflict(_ conflict: MemoryEditConflict, loadSavedText: Bool) {
    guard memoryEditConflict == conflict, !isSavingMemory else { return }
    if loadSavedText, let saved = conflict.current {
      memoryStorage.draftGeneration += 1
      memoryContentDraft = saved.content
    }
    memoryStorage.originalEntry = conflict.current
    memoryStorage.conflict = nil
  }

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
      && !isSavingMemory && hasUnsavedMemoryChanges && memoryEditConflict == nil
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
      memoryStorage.conflict = .init(current: nil)
      return
    }
    if refreshed != memoryStorage.originalEntry, !hasUnsavedMemoryChanges {
      setMemoryDraft(from: refreshed)
    } else {
      memoryStorage.conflict = refreshed == memoryStorage.originalEntry ? nil : .init(current: refreshed)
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
    memoryStorage.conflict = nil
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
    let generation = memoryDraftGeneration
    let original = memoryStorage.originalEntry
    guard
      let result = await performCanonicalMutation({
        try await core.saveMemory(original: original, newKey: submitted.key, content: submitted.content)
      })
    else { return false }
    let written: MemoryEntry
    switch result {
    case .conflict(let conflict):
      if generation == memoryDraftGeneration {
        memoryStorage.conflict = conflict
        if let snapshot = try? await core.loadMemory() { memoryStorage.memory = snapshot }
      }
      return false
    case .saved(let saved):
      written = saved
    }
    // If editing continues on the entry this save wrote, its next save must
    // update the key just written. Deferred so it reads the composer after
    // the draft below may have been cleared.
    defer {
      if generation == memoryDraftGeneration, memoryEditingKey == originalKey,
        originalKey != nil || memoryKeyDraft == submitted.key
      {
        memoryStorage.conflict = nil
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
    if generation == memoryDraftGeneration, memoryStorage.memoryKeyDraft == submitted.key,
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
