import Foundation

/// A change to what a task waits on that would make the task wait on itself,
/// directly or through other tasks.
///
/// ``description`` is the English sentence the MCP boundary returns under the
/// `validation` code; the app recognizes the type and words it in the
/// interface language.
public struct CircularDependencyError: Error, Equatable, Sendable, CustomStringConvertible,
  LocalizedError
{
  /// The ids of the tasks along the circle, starting and ending with the task
  /// being changed, or that one id when the task was to wait on itself.
  public let path: [String]
  /// What was being written, for a change that names several tasks: "update_task
  /// for task <id>".
  public var context: String?

  public init(path: [String], context: String? = nil) {
    self.path = path
    self.context = context
  }

  public var description: String {
    let sentence =
      if path.count == 1 {
        "Circular dependency detected: task cannot depend on itself (\(path[0]))"
      } else {
        "Circular dependency detected: " + path.joined(separator: " -> ")
      }
    return context.map { "\($0): \(sentence)" } ?? sentence
  }

  public var errorDescription: String? { description }
}
