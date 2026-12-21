import AppIntents
import LorvexCore

struct LorvexTaskEntityQuery: EntityQuery, EntityStringQuery {
  func entities(for identifiers: [LorvexTaskEntity.ID]) async throws -> [LorvexTaskEntity] {
    let core = LorvexCoreRuntimeFactory.makeForAppIntent()
    return try await LorvexIntentFailure.rewording(core: core) {
      try await Self.entities(for: identifiers, core: core)
    }
  }

  func suggestedEntities() async throws -> [LorvexTaskEntity] {
    let core = LorvexCoreRuntimeFactory.makeForAppIntent()
    return try await LorvexIntentFailure.rewording(core: core) {
      try await Self.suggestedEntities(core: core)
    }
  }

  func entities(matching string: String) async throws -> [LorvexTaskEntity] {
    let core = LorvexCoreRuntimeFactory.makeForAppIntent()
    return try await LorvexIntentFailure.rewording(core: core) {
      try await Self.entities(matching: string, core: core)
    }
  }

  static func entity(
    id: LorvexTaskEntity.ID,
    core: any LorvexCoreServicing
  ) async throws -> LorvexTaskEntity {
    LorvexTaskEntity(task: try await core.loadTask(id: id))
  }

  /// Each identifier's task, in the order asked. An identifier whose task no
  /// longer exists is left out; any other failure fails the query.
  static func entities(
    for identifiers: [LorvexTaskEntity.ID],
    core: any LorvexCoreServicing
  ) async throws -> [LorvexTaskEntity] {
    var entities: [LorvexTaskEntity] = []
    for id in identifiers {
      do {
        entities.append(try await entity(id: id, core: core))
      } catch LorvexCoreError.taskNotFound {
        continue
      }
    }
    return entities
  }

  static func suggestedEntities(core: any LorvexCoreServicing) async throws -> [LorvexTaskEntity] {
    try await activeTasks(matching: "", core: core).map(LorvexTaskEntity.init(task:))
  }

  /// The first fifty active tasks whose text matches `query`, or the first fifty
  /// of all for an empty one: the work in hand, then Someday. Each status is
  /// asked for by name, since finished tasks would otherwise fill the fifty
  /// places and leave the picker empty for someone with a long history.
  static func activeTasks(
    matching query: String, core: any LorvexCoreServicing
  ) async throws -> [LorvexTask] {
    let limit = 50
    var found: [LorvexTask] = []
    for status in [LorvexTask.Status.actionableFilter, LorvexTask.Status.someday.rawValue]
    where found.count < limit {
      let room = limit - found.count
      found +=
        query.isEmpty
        ? try await core.listTasks(
          status: status, listID: nil, priority: nil, text: nil, limit: room, offset: 0
        ).tasks
        : try await core.searchTasks(query: query, status: status, limit: room, offset: 0).tasks
    }
    return found
  }

  /// Resolves a Spotlight/Siri search string against the whole task corpus via
  /// the core's text index (`searchTasks`), not just today's open tasks. An
  /// empty/whitespace query falls back to `suggestedEntities`, whose
  /// active-task scope this shares.
  static func entities(
    matching string: String,
    core: any LorvexCoreServicing
  ) async throws -> [LorvexTaskEntity] {
    let query = string.trimmingCharacters(in: .whitespacesAndNewlines)
    return try await activeTasks(matching: query, core: core).map(LorvexTaskEntity.init(task:))
  }
}
