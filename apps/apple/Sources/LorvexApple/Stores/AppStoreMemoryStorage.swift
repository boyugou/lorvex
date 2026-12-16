import Foundation
import LorvexCore
import Observation

/// Runtime state for the AI-memory workspace: the loaded snapshot, the key/content
/// draft (shared by the create and edit flows), and the in-flight save flag.
/// Mirrors the iOS `MobileStore` memory fields so both surfaces drive the same
/// `LorvexMemoryServicing` contract.
@MainActor
@Observable
final class AppStoreMemoryStorage {
  var memory: MemorySnapshot?
  var memoryKeyDraft = ""
  var memoryContentDraft = ""
  /// Snapshot when this edit began, so a refresh cannot make local edits look clean.
  var originalEntry: MemoryEntry?
  var conflict: MemoryEditConflict?
  /// Counts the drafts the composer has begun: it changes when the composer
  /// opens another entry or returns to a new one, and not when a save gives
  /// the draft its key or a refresh brings in a peer's edit.
  var draftGeneration = 0
  var isSavingMemory = false

  func reset() {
    memory = nil
    memoryKeyDraft = ""
    memoryContentDraft = ""
    originalEntry = nil
    conflict = nil
    draftGeneration = 0
    isSavingMemory = false
  }
}
