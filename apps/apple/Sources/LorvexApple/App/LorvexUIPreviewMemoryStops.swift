#if DEBUG
  import LorvexCore

  extension LorvexUIPreview {
    /// Put the search hit beyond the normal excerpt, then restore the
    /// seeded catalog before editing. No writes to the underlying store.
    @MainActor
    static func emitMemoryStops(store: AppStore) async {
      guard !usesEmptyStore, let snapshot = store.memory, let entry = snapshot.entries.first else { return }
      let note = MemoryEntry(
        key: "reading_preferences",
        content: String(repeating: "Keep the original source with each note. ", count: 120)
          + "For a local **database**, keep an offline copy.",
        updatedAt: entry.updatedAt)
      store.memory = MemorySnapshot(entries: snapshot.entries + [note])
      store.searchText = "database"
      try? await Task.sleep(for: .milliseconds(650))
      await emitStop("memory-search")
      store.searchText = ""
      store.memory = snapshot
      _ = store.beginEditingMemory(entry)
      try? await Task.sleep(for: .milliseconds(650))
      await emitStop("memory-edit")
    }
  }
#endif
