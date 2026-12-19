import Foundation
import LorvexCore
import Observation

/// Keep the rail's reads and search state independent of the calendar grid's layout.
@MainActor @Observable final class CalendarUnplannedTaskList {
  var tasks: [LorvexTask]?
  var blockedIDs = Set<LorvexTask.ID>()
  var total = 0
  var isLoading = false
  var readFailed = false
  @ObservationIgnored var isShown = false
  @ObservationIgnored var phrase = ""
  @ObservationIgnored var limit = AppStore.calendarUnplannedLimit
  @ObservationIgnored var generation = 0

  func reset() {
    generation &+= 1
    tasks = nil
    blockedIDs = []
    total = 0
    isLoading = false
    readFailed = false
    isShown = false
    phrase = ""
    limit = AppStore.calendarUnplannedLimit
  }
}

extension AppStore {
  static let calendarUnplannedLimit = 40

  func showCalendarUnplannedTasks(matching phrase: String = "") async {
    guard !Task.isCancelled else { return }
    let rail = calendarStorage.unplanned
    let query = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
    if query != rail.phrase {
      rail.reset()
      rail.phrase = query
    }
    rail.isShown = true
    await reloadCalendarUnplannedTasksIfShown()
  }

  func hideCalendarUnplannedTasks() {
    calendarStorage.unplanned.reset()
  }

  func loadMoreCalendarUnplannedTasks() async {
    let rail = calendarStorage.unplanned
    guard rail.isShown, !rail.isLoading, let tasks = rail.tasks, tasks.count < rail.total else { return }
    rail.limit = tasks.count + Self.calendarUnplannedLimit
    await reloadCalendarUnplannedTasksIfShown()
  }

  /// Re-read the visible prefix in canonical order so a newly planned, completed or
  /// reprioritized task can move across a page boundary without leaving a gap.
  func reloadCalendarUnplannedTasksIfShown() async {
    let rail = calendarStorage.unplanned
    guard rail.isShown else { return }
    rail.generation &+= 1
    let generation = rail.generation
    rail.isLoading = true
    rail.readFailed = false
    defer { if generation == rail.generation { rail.isLoading = false } }

    var query = TaskListQueryRequest(
      status: LorvexTask.Status.actionableFilter, text: rail.phrase,
      availability: "visible", plannedPresence: "absent", limit: rail.limit)
    var tasks: [LorvexTask] = []
    var seen = Set<LorvexTask.ID>()
    var total: Int
    do {
      // The core caps a single read at 500. Follow its cursor when the user
      // has expanded farther; stop as soon as all requested rows are present.
      repeat {
        let page = try await core.listTasks(query: query)
        guard generation == rail.generation, !Task.isCancelled else { return }
        total = page.totalMatching
        tasks += page.tasks.filter { seen.insert($0.id).inserted }
        guard let next = page.nextOffset, next > query.offset else { break }
        query.offset = next
        query.limit = rail.limit - tasks.count
      } while query.limit > 0
      let blocked = await blockedTaskIDs(in: tasks)
      guard generation == rail.generation, !Task.isCancelled else { return }
      rail.tasks = tasks
      rail.blockedIDs = blocked
      rail.total = total
    } catch {
      if generation == rail.generation, !Task.isCancelled { rail.readFailed = true }
    }
  }
}
