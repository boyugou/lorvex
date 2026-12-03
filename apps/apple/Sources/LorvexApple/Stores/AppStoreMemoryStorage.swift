import Foundation
import LorvexCore

/// Runtime state for the AI-memory workspace: the loaded snapshot, the key/content
/// draft (shared by the create and edit flows), and the in-flight save flag.
/// Mirrors the iOS `MobileStore` memory fields so both surfaces drive the same
/// `LorvexMemoryServicing` contract.
struct AppStoreMemoryStorage {
  var memory: MemorySnapshot?
  var memoryKeyDraft = ""
  var memoryContentDraft = ""
  /// Snapshot when this edit began, so a refresh cannot make local edits look clean.
  var originalEntry: MemoryEntry?
  var isSavingMemory = false

  mutating func reset() {
    self = .init()
  }
}
