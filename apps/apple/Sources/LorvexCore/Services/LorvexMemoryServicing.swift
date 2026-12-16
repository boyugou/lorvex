import Foundation

/// A missing original means the note was renamed or removed. Saving it again
/// requires a separate create, never an upsert of the old name.
public struct MemoryEditConflict: Equatable, Sendable {
  public let current: MemoryEntry?

  public init(current: MemoryEntry?) { self.current = current }
}

public enum MemoryEditResult: Equatable, Sendable {
  case saved(MemoryEntry)
  case conflict(MemoryEditConflict)
}

public protocol LorvexMemoryServicing: Sendable {
  func loadMemory() async throws -> MemorySnapshot

  func upsertMemory(key: String, content: String) async throws -> MemoryEntry

  /// Creates a memory under `key`, refusing a key another memory already
  /// holds with `LorvexCoreError.conflict` (entity `.memory`), so composing a
  /// new entry never replaces one. ``upsertMemory(key:content:)`` is the write
  /// that replaces on purpose. Returns the created entry.
  func createMemory(key: String, content: String) async throws -> MemoryEntry

  /// Atomically rename a memory from `oldKey` to `newKey` in one transaction
  /// (optionally replacing content with `content`), preserving the entry's opaque
  /// sync id so it is one in-place record edit rather than a create + tombstone.
  /// Rejects a rename onto a different existing key. Returns the renamed entry.
  func renameMemory(oldKey: String, newKey: String, content: String?) async throws -> MemoryEntry

  /// Edit the same text that the person opened or last reviewed.
  func editMemory(original: MemoryEntry, newKey: String, content: String) async throws -> MemoryEditResult

  /// Deletes a memory entry by key. Returns false when the key was already absent.
  func deleteMemory(key: String) async throws -> Bool
}

extension LorvexMemoryServicing {
  /// Lightweight test doubles only. The shipping implementation checks the
  /// source inside the same write transaction as the edit or rename.
  public func editMemory(original: MemoryEntry, newKey: String, content: String) async throws -> MemoryEditResult {
    let entry = try await loadMemory().entries.first { $0.key == original.key }
    guard entry == original else { return .conflict(.init(current: entry)) }
    if newKey.trimmingCharacters(in: .whitespacesAndNewlines) == original.key {
      return .saved(try await upsertMemory(key: original.key, content: content))
    }
    return .saved(try await renameMemory(oldKey: original.key, newKey: newKey, content: content))
  }

  public func saveMemory(original: MemoryEntry?, newKey: String, content: String) async throws -> MemoryEditResult {
    if let original { return try await editMemory(original: original, newKey: newKey, content: content) }
    return .saved(try await createMemory(key: newKey, content: content))
  }

  /// Non-atomic fallback create for conformers (test doubles) without a
  /// dedicated implementation: read the keys, then upsert. The production
  /// ``SwiftLorvexCoreService`` checks and writes in one transaction.
  public func createMemory(key: String, content: String) async throws -> MemoryEntry {
    let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
    if try await loadMemory().entries.contains(where: { $0.key == trimmed }) {
      throw LorvexCoreError.conflict(
        message: "A memory named '\(trimmed)' already exists.", entity: .memory)
    }
    return try await upsertMemory(key: key, content: content)
  }

  /// Non-atomic fallback rename for conformers (test doubles) that don't provide a
  /// dedicated implementation: upsert the new key, then delete the old. The
  /// production ``SwiftLorvexCoreService`` overrides this with a single atomic,
  /// id-preserving in-place rename (the whole point of ``renameMemory``), so this
  /// default is never the shipping path.
  public func renameMemory(oldKey: String, newKey: String, content: String?) async throws
    -> MemoryEntry
  {
    let resolvedContent: String
    if let content {
      resolvedContent = content
    } else {
      resolvedContent = try await loadMemory().entries.first { $0.key == oldKey }?.content ?? ""
    }
    let saved = try await upsertMemory(key: newKey, content: resolvedContent)
    if oldKey != newKey {
      _ = try await deleteMemory(key: oldKey)
    }
    return saved
  }
}
