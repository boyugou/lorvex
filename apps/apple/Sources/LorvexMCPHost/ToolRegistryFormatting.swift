import Foundation
import LorvexCore
import LorvexDomain
import LorvexStore
import LorvexSync
import LorvexWorkflow
import MCP
import OSLog

extension ToolRegistry {
  /// Resolves an optional date selector against the same database snapshot the
  /// core uses for day-scoped workflows. The configured product timezone, not
  /// the MCP host process's device timezone, owns an omitted date.
  func logicalDay(_ value: Value?, field: String = "date") async throws -> String {
    if let explicit = try StrictScalarArguments.optionalDay(value, field: field) { return explicit }
    return try await coreBridge.service.getSessionContext().date
  }

  /// The list a read is limited to. One that does not exist is refused: a list's
  /// name passed for its id would find no task.
  func listFilter(_ arguments: [String: Value]) async throws -> String? {
    guard
      let id = try StrictScalarArguments.optionalString(arguments["list_id"], field: "list_id").trimmedNilIfEmpty
    else { return nil }
    return try await coreBridge.service.getList(id: id).id
  }

  /// The time zone the person's days run in.
  func personTimeZone() async throws -> TimeZone {
    TimeZone(identifier: try await coreBridge.service.getSessionContext().timezone) ?? .current
  }

  /// Resolve the target task id for a task-scoped tool from its `task_id`
  /// argument. Returns nil when it is absent or an empty string, so the caller
  /// emits its own `task_id` validation error.
  static func taskScopedID(from arguments: [String: Value]) throws -> String? {
    guard
      let taskID = try StrictScalarArguments.optionalString(
        arguments["task_id"], field: "task_id"), !taskID.isEmpty
    else { return nil }
    return taskID
  }

  /// Whether a delete tool's payload reports that a row was removed. A payload
  /// without a `deleted` flag counts as removed, matching the tools that only
  /// return after a successful delete.
  static func reportsRemoval(_ payload: Value) -> Bool {
    payload.objectValue?["deleted"]?.boolValue ?? true
  }

  static func priorityNumber(from value: Value?) -> Int? {
    if let number = value?.intValue {
      return (1...3).contains(number) ? number : nil
    }
    guard let text = value?.stringValue?.uppercased() else { return nil }
    switch text {
    case "1", "P1": return 1
    case "2", "P2": return 2
    case "3", "P3": return 3
    default: return nil
    }
  }

  /// Resolve an `update_task` priority argument, distinguishing "omitted or
  /// null" (returns nil — keep the task's existing priority) from "present but
  /// not 1/2/3" (throws the same `ValidationError` `create_task` and the batch
  /// tools raise). Prevents an out-of-range priority from being silently
  /// dropped while the caller believes it took effect.
  static func requiredPriorityNumber(from value: Value?) throws -> Int? {
    guard let value, value != .null else { return nil }
    if let number = priorityNumber(from: value) { return number }
    let shown =
      value.intValue.map(String.init)
      ?? value.stringValue.map { "\"\($0)\"" } ?? "non-integer"
    throw ValidationError.invalidFormat(
      field: "priority", expected: "1 (P1), 2 (P2), or 3 (P3)", actual: shown)
  }

  /// Maps a thrown domain error to a stable, machine-readable error code so AI
  /// clients can branch on the failure class instead of parsing prose. Used by
  /// the dispatch-level catch-all (handlers that recognize a failure still emit
  /// their own richer code). Anything unrecognized falls back to `tool_error`.
  static func errorCode(for error: Error) -> String {
    switch error {
    case let storeError as StoreError:
      switch storeError {
      case .notFound: return "not_found"
      case .staleVersion, .versionSuperseded: return "conflict"
      case .validation: return "validation"
      case .serialization, .invariant: return "tool_error"
      }
    case is ValidationError, is TaskLifecycleError, is RecurrenceScheduleError,
      is HabitReminderError, is CircularDependencyError:
      return "validation"
    case let calendarError as CalendarEventOpError:
      // A rejected calendar field (shape rule, skipped daylight-saving start)
      // is the caller's input to fix; a wrapped store error keeps its own class.
      if case .store(let storeError) = calendarError { return errorCode(for: storeError) }
      return "validation"
    case let applyError as ApplyError:
      if case .dependencyCycleRejected = applyError { return "dependency_cycle" }
      return "tool_error"
    case is LorvexStore.SchemaDowngrade:
      return "restart_required"
    case LorvexCoreError.taskNotFound:
      return "not_found"
    case LorvexCoreError.notFound:
      // A typed entity lookup miss (list / habit / calendar event or series)
      // joins `taskNotFound` (above) on the `not_found` code, so every lookup
      // miss carries the same machine-readable class regardless of entity.
      return "not_found"
    case LorvexCoreError.validation:
      return "validation"
    case LorvexCoreError.conflict:
      // A uniqueness collision (rename a tag / memory onto an existing name)
      // shares the `conflict` code with `StoreError.staleVersion`, so a client
      // distinguishes a name collision from a plain validation or generic error.
      return "conflict"
    case LorvexCoreError.emptyTitle:
      return "validation"
    default:
      return "tool_error"
    }
  }

  /// Extracts the user-facing message for a thrown error, preferring a domain
  /// type's own wording. `localizedDescription` alone yields a generic Cocoa
  /// string for a plain `Error` that is only `CustomStringConvertible`, so route
  /// through `errorDescription` / `description` first.
  static func errorMessage(for error: Error) -> String {
    // The app was updated and has migrated the database, while this helper,
    // started before the update, still runs the earlier build.
    if error is LorvexStore.SchemaDowngrade {
      return "Lorvex was updated, and this connection still runs the earlier version, which "
        + "cannot write to the updated database. Nothing was changed. Ask the user to quit and "
        + "reopen the assistant app so it starts the updated Lorvex helper."
    }
    // Only the errors Lorvex and the MCP SDK raise word themselves for a client. A database or
    // system error describes its SQL, its files, and its internals, which tell an assistant
    // nothing it can act on, so it becomes a plain sentence and its text goes to the private log.
    guard isErrorWordedForClients(error) else {
      let typeName = String(reflecting: type(of: error))
      log.error(
        "tool error not worded for clients: \(typeName, privacy: .public) \(String(describing: error), privacy: .private)"
      )
      if typeName.hasPrefix("GRDB.") {
        return "The Lorvex database could not complete the request, usually because another "
          + "process is using it. Try again in a moment."
      }
      return "The request failed unexpectedly."
    }
    let message: String
    if let localized = error as? LocalizedError, let description = localized.errorDescription {
      message = description
    } else {
      // `String(describing:)` surfaces a `CustomStringConvertible` domain type's
      // own wording rather than the generic Cocoa string that
      // `localizedDescription` yields for a plain `Error`.
      message = String(describing: error)
    }
    // A Lorvex error can wrap a database error and print it (`sqlite error: SQLite error 13 ...
    // while executing <sql>`): that is a database's text all the same.
    if message.contains("SQLite error") || message.contains("sqlite error")
      || message.contains("while executing")
    {
      log.error("tool error wrapped database text: \(message, privacy: .private)")
      return "The Lorvex database could not complete the request, usually because another "
        + "process is using it. Try again in a moment."
    }
    return message
  }

  /// Whether `error` is one of the types whose description is written for a reader: Lorvex's own
  /// (every module name starts with `Lorvex`) and the MCP SDK's.
  static func isErrorWordedForClients(_ error: Error) -> Bool {
    let typeName = String(reflecting: type(of: error))
    return typeName.hasPrefix("Lorvex") || typeName.hasPrefix("MCP.")
  }

  private static let log = Logger(subsystem: "com.lorvex.apple", category: "mcp")

  /// A note naming the arguments the call sent that its tool's schema does not
  /// declare, or nil when it sent none. A handler ignores such an argument, so
  /// without the note a caller that believes one took effect (a `list_id` passed
  /// to `update_task`, which cannot move a task) is never told. Errors carry the
  /// note too: a "required argument missing" refusal is often the same misspelled
  /// name. The whole sentence is fenced because it echoes caller-chosen names.
  static func undeclaredArgumentsNote(for params: CallTool.Parameters) -> String? {
    guard let definition = ToolDefinitionRegistry.byName[params.name],
      let arguments = params.arguments
    else { return nil }
    let names = ToolArgumentNormalization.undeclaredArgumentNames(
      ToolArgumentNormalization.namingTaskID(arguments, for: definition.tool),
      schema: definition.tool.inputSchema)
    guard !names.isEmpty else { return nil }
    let shown = names.prefix(Self.maxNamedUndeclaredArguments).joined(separator: ", ")
    let more =
      names.count > Self.maxNamedUndeclaredArguments
      ? " and \(names.count - Self.maxNamedUndeclaredArguments) more" : ""
    return SecurityFencing.fence(
      "Ignored argument(s) that \(params.name) does not accept: \(shown)\(more). "
        + "Check the tool's input schema for the parameters it takes.")
  }

  private static let maxNamedUndeclaredArguments = 8

  static func errorResult(code: String, message: String, toolName: String? = nil) -> CallTool.Result {
    let fencedMessage = SecurityFencing.fence(message)
    var payload: [String: Value] = [
      "code": .string(code),
      "message": .string(fencedMessage),
    ]
    if let toolName {
      payload["tool"] = .string(toolName)
    }
    return CallTool.Result(
      content: [.text(text: fencedMessage, annotations: nil, _meta: nil)],
      structuredContent: Optional.some(.object(payload)),
      isError: true
    )
  }
}
