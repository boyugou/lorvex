/// A local review of one recorded edit by an assistant. The log itself (including raw JSON and any
/// assistant context) is never exported or sent to a client here.
public struct AssistantEdit: Equatable, Sendable {
  public let id: String
  /// The item as the change found it, as the change left it, and as it is now.
  public let before: UndoAIChangeResult.Subject
  public let after: UndoAIChangeResult.Subject
  public let current: UndoAIChangeResult.Subject
  /// The wire names of what the change moved.
  public let fields: [String]
  /// The moved fields that keep their current value, such as one edited since.
  public let protected: Set<String>
  /// The stored version of the item, so an undo refuses one that changed after the review.
  let version: String
  public var dependencyTitles: [String: String] = [:]
  public var listNames: [String: String] = [:]
  public var isDeferral = false

  public var restorable: Set<String> { Set(fields).subtracting(protected) }
  public var canUndo: Bool { !restorable.isEmpty }
  public var allowsSelection: Bool { !isDeferral && restorable.count > 1 }
}
