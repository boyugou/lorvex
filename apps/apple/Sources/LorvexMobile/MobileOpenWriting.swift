import Foundation
import LorvexCore

/// The titles and notes being written in place, with no Save button.
///
/// They are saved when their field loses the keyboard or their page closes. Leaving the app does
/// neither, and iOS may end it from there. Finishing a repeating task does neither, and its next
/// occurrence takes over the words the task holds. So whoever needs the words saved asks here.
@MainActor
final class MobileOpenWriting {
  private struct Field {
    let taskID: LorvexTask.ID
    let hasEdit: () -> Bool
    let save: () async -> Bool
  }

  private var fields: [UUID: Field] = [:]

  /// Whether some field holds words its task does not.
  var hasEdits: Bool { fields.values.contains { $0.hasEdit() } }

  func open(_ id: UUID, of taskID: LorvexTask.ID, hasEdit: @escaping () -> Bool, save: @escaping () async -> Bool) {
    fields[id] = Field(taskID: taskID, hasEdit: hasEdit, save: save)
  }

  func close(_ id: UUID) { fields[id] = nil }

  /// A task must not advance, or be sent to an assistant, with stale
  /// words. Still try the other fields when a background flush fails.
  @discardableResult
  func save(for taskID: LorvexTask.ID? = nil) async -> Bool {
    var saved = true
    for field in fields.values where taskID == nil || field.taskID == taskID {
      if await !field.save() { saved = false }
    }
    return saved
  }
}
