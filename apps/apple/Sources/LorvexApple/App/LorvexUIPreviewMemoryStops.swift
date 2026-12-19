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
      let chinese = entry.key.contains("工作")
      store.memoryContentDraft =
        chinese ? "上午留给写作，会议尽量排在下午。" : "Export the database before migrating. Keep an offline copy."
      var changed = snapshot
      changed.entries[0].content =
        chinese
        ? "周三上午留给团队讨论，其他上午安排专注工作。"
        : "Export the database and photo library. Verify the backup before switching."
      if CommandLine.arguments.contains("-uiPreviewLongMemory") {
        changed.entries[0].content = String(repeating: changed.entries[0].content + " ", count: 40)
      }
      store.adoptReloadedMemoryPreservingDraft(changed)
      try? await Task.sleep(for: .milliseconds(650))
      await emitStop("memory-conflict")
    }
  }
#endif
