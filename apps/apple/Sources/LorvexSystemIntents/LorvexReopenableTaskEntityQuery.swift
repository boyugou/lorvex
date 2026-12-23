import AppIntents
import LorvexCore

struct LorvexReopenableTaskEntityQuery: EntityQuery, EntityStringQuery {
  func entities(for identifiers: [LorvexReopenableTaskEntity.ID]) async throws -> [LorvexReopenableTaskEntity] {
    let core = LorvexCoreRuntimeFactory.makeForAppIntent()
    return try await LorvexIntentFailure.rewording(core: core) {
      try await Self.entities(for: identifiers, core: core)
    }
  }

  func suggestedEntities() async throws -> [LorvexReopenableTaskEntity] {
    let core = LorvexCoreRuntimeFactory.makeForAppIntent()
    return try await LorvexIntentFailure.rewording(core: core) {
      try await Self.suggestedEntities(core: core)
    }
  }

  func entities(matching string: String) async throws -> [LorvexReopenableTaskEntity] {
    let core = LorvexCoreRuntimeFactory.makeForAppIntent()
    return try await LorvexIntentFailure.rewording(core: core) {
      try await Self.entities(matching: string, core: core)
    }
  }

  static func entity(
    id: LorvexReopenableTaskEntity.ID,
    core: any LorvexCoreServicing
  ) async throws -> LorvexReopenableTaskEntity {
    LorvexReopenableTaskEntity(task: try await core.loadTask(id: id))
  }

  /// Each identifier's task, in the order asked. An identifier whose task no
  /// longer exists is left out; any other failure fails the query.
  static func entities(
    for identifiers: [LorvexReopenableTaskEntity.ID],
    core: any LorvexCoreServicing
  ) async throws -> [LorvexReopenableTaskEntity] {
    var entities: [LorvexReopenableTaskEntity] = []
    for id in identifiers {
      do {
        entities.append(try await entity(id: id, core: core))
      } catch LorvexCoreError.taskNotFound {
        continue
      }
    }
    return entities
  }

  static func suggestedEntities(core: any LorvexCoreServicing) async throws -> [LorvexReopenableTaskEntity] {
    try await entities(matching: "", core: core)
  }

  /// Completed tasks, then cancelled ones: the latest fifty of each for a blank
  /// `string`, else the best fifty matches of each. A deferred task is still
  /// open, so it is never one of them.
  static func entities(
    matching string: String,
    core: any LorvexCoreServicing
  ) async throws -> [LorvexReopenableTaskEntity] {
    let query = string.trimmingCharacters(in: .whitespacesAndNewlines)
    var found: [LorvexTask] = []
    for status in [LorvexTask.Status.completed.rawValue, LorvexTask.Status.cancelled.rawValue] {
      found +=
        query.isEmpty
        ? try await core.listTasks(status: status, listID: nil, priority: nil, text: nil, limit: 50, offset: 0).tasks
        : try await core.searchTasks(query: query, status: status, limit: 50, offset: 0).tasks
    }
    return found.map(LorvexReopenableTaskEntity.init(task:))
  }
}
