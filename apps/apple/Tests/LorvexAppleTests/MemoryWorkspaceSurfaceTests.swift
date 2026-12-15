import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

// MARK: - Search filtering

@MainActor
@Test
func filteredMemoryEntriesReturnsAllWhenQueryEmpty() async throws {
  let store = AppStore(core: try await makeSeededInMemoryCore())
  await store.loadMemory()

  store.searchText = ""
  #expect(store.filteredMemoryEntries.count == store.memoryEntries.count)
  #expect(store.filteredMemoryEntries.count >= 2)
}

@MainActor
@Test
func filteredMemoryEntriesMatchesOnKey() async throws {
  let store = AppStore(core: try await makeSeededInMemoryCore())
  await store.loadMemory()

  store.searchText = "new"
  let keys = store.filteredMemoryEntries.map(\.key)
  #expect(keys == ["new_laptop"])
}

@MainActor
@Test
func filteredMemoryEntriesMatchesOnContentCaseInsensitively() async throws {
  let store = AppStore(core: try await makeSeededInMemoryCore())
  await store.loadMemory()

  // "new_laptop" content mentions "database"; "notes_for_ai" does not.
  store.searchText = "DATABASE"
  #expect(store.filteredMemoryEntries.map(\.key) == ["new_laptop"])

  // "notes_for_ai" content mentions frameworks; the laptop entry does not.
  store.searchText = "framework"
  #expect(store.filteredMemoryEntries.map(\.key) == ["notes_for_ai"])
}

@MainActor
@Test
func filteredMemoryEntriesEmptyForNonMatchingQuery() async throws {
  let store = AppStore(core: try await makeSeededInMemoryCore())
  await store.loadMemory()

  store.searchText = "zzz-no-such-memory"
  #expect(store.filteredMemoryEntries.isEmpty)
}

// MARK: - Native surface (source assertions)

private func memorySource(_ relativePath: String) throws -> String {
  let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
  return try String(contentsOf: root.appending(path: relativePath), encoding: .utf8)
}

@Test
func memoryWorkspaceUsesNativeListAndContextualComposer() throws {
  let source = try memorySource("Sources/LorvexApple/Views/MemoryWorkspaceView.swift")
  // Rows in a scroll view like the other workspaces: a `List` under the
  // window toolbar lifts the header above the window's top edge.
  #expect(source.contains("ScrollView {"))
  #expect(source.contains("LazyVStack(alignment: .leading, spacing: 0)"))
  #expect(!source.contains("List {"))
  #expect(source.contains(#".accessibilityIdentifier("memory.list")"#))
  // The search field belongs to the window (WorkspaceView), not the workspace,
  // so switching workspaces never stacks two toolbar search items.
  #expect(!source.contains(".lorvexWorkspaceSearchField("))
  #expect(source.contains("store.filteredMemoryEntries"))
  #expect(source.contains("@State private var isComposerPresented = false"))
  #expect(source.contains("if showsComposer {"))
  // The toolbar's add button is the one way to start a note; the empty state
  // does not repeat it.
  #expect(source.contains(#".accessibilityIdentifier("memory.toolbar.add")"#))
  #expect(!source.contains(#".accessibilityIdentifier("memory.empty.add")"#))
  #expect(source.contains("private var showsComposer: Bool"))
  #expect(source.contains("MemoryEntryRow("))
  // First-paint stays a skeleton, not a spinner.
  #expect(source.contains("LorvexSkeletonRows(count: 3)"))
  #expect(!source.contains("ProgressView()"))
}

@Test
func memoryRowExposesHoverPointerAndContextMenu() throws {
  let source = try memorySource("Sources/LorvexApple/Views/MemoryEntryRow.swift")
  #expect(source.contains(".contextMenu {"))
  #expect(source.contains(".onHover"))
  #expect(source.contains("NSCursor.pointingHand"))
  #expect(source.contains(#"accessibilityIdentifier("memory.row.\(entry.key)")"#))
  // Edit / Delete reveal on hover and in the context menu; every memory is
  // AI-managed, so there is no ownership gate on the write actions.
  #expect(source.contains("if isHovering {"))
}

// MARK: - Empty-state copy

/// The authored `strings` table of a module's `Localizable.xcstrings`.
private func memoryCatalogStrings(_ module: String) throws -> [String: Any] {
  let data = Data(try memorySource("Sources/\(module)/Resources/Localizable.xcstrings").utf8)
  let catalog = try #require(
    try? JSONSerialization.jsonObject(with: data) as? [String: Any],
    "\(module) catalog is not valid JSON")
  return try #require(catalog["strings"] as? [String: Any])
}

/// The `stringUnit.value` of `key` in every language, keyed by language ID.
private func memoryValues(_ key: String, in strings: [String: Any]) throws -> [String: String] {
  let entry = try #require(strings[key] as? [String: Any], "catalog has no entry for \(key)")
  let localizations = try #require(entry["localizations"] as? [String: Any])
  var values: [String: String] = [:]
  for (language, localization) in localizations {
    let unit = try #require(
      (localization as? [String: Any])?["stringUnit"] as? [String: Any],
      "\(key) has no \(language) stringUnit")
    values[language] = try #require(unit["value"] as? String)
  }
  return values
}

// The Memory workspace and the iPhone/iPad app both call these entries "memory
// entries", so the empty title reads the same on both in every language.
@Test
func memoryEmptyStateCopyMatchesMobileInEveryLanguage() throws {
  let mac = try memoryCatalogStrings("LorvexApple")
  let phone = try memoryCatalogStrings("LorvexMobile")

  let macTitle = try memoryValues("memory.empty.title", in: mac)
  let phoneTitle = try memoryValues("memory.empty.no_entries", in: phone)
  #expect(!phoneTitle.isEmpty)
  #expect(Set(macTitle.keys) == Set(phoneTitle.keys))
  for (language, value) in phoneTitle {
    #expect(macTitle[language] == value, "\(language): Mac empty title differs from the iPhone title")
  }

  let english = [
    "memory.empty.title": "No Memory Entries",
    "memory.empty.search_title": "No Matching Memory Entries",
    "memory.empty.search_description": "No memory entry matches your search.",
  ]
  for (key, text) in english {
    let values = try memoryValues(key, in: mac)
    #expect(values["en"] == text, "\(key) English text")
  }
}

@Test
func memorySearchExplainsDeepMatchesWithOriginalSpelling() throws {
  let note = MemoryEntry(
    key: "travel_notes",
    content: String(repeating: "Keep offline. ", count: 400) + "Book the **Łódź** train.\n下车后换乘地铁。",
    updatedAt: "")
  for (query, expected) in [("travel lodz", "Łódź"), ("  notes  地铁 ", "地铁")] {
    #expect(LorvexCatalogSearch.memory([note], query: query) == [note])
    let match = try #require(note.contentMatch(for: query))
    #expect(match.matched == expected)
    #expect(match.text.hasPrefix("…"))
    #expect(!match.text.contains("**"))
    #expect(!match.text.contains("\n"))
    #expect(match.text.count < 100)
    #expect(String(match.attributedExcerpt.characters) == match.text)
  }
}

@Test
func memorySearchKeepsNormalPreviewForTitleAndQuotesLinkTargets() throws {
  let note = MemoryEntry(key: "reading_list", content: "[Guide](https://example.org/handbook)", updatedAt: "")
  for query in ["", "  \n ", "reading list", "reading_list"] {
    #expect(note.contentMatch(for: query) == nil)
  }
  #expect(try #require(note.contentMatch(for: "handbook")).matched == "handbook")
  #expect(try #require(note.contentMatch(for: "guide")).text == "Guide")
}

@MainActor
@Test
func memoryWorkspaceSkipsUnchangedWritesAndAllowsRename() async throws {
  let store = AppStore(core: try await makeSeededInMemoryCore())
  await store.loadMemory()
  let entry = try #require(store.memoryEntries.first)
  #expect(store.beginEditingMemory(entry))
  #expect(!store.canSaveMemoryDraft)
  #expect(await store.saveMemoryDraft() == false)
  #expect(store.memoryEditingKey == entry.key)
  store.memoryContentDraft += " Extra."
  #expect(store.canSaveMemoryDraft)
  store.memoryContentDraft = entry.content
  #expect(!store.canSaveMemoryDraft)
  store.memoryKeyDraft = "new_key"
  #expect(store.canSaveMemoryDraft)
  store.memoryContentDraft = "  "
  #expect(!store.canSaveMemoryDraft)
}
