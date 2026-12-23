import LorvexCore
import Testing

@testable import LorvexApple
@testable import LorvexMobile

/// Finished work lists what was finished last first, whatever its priority and
/// deadline, so a task checked off by mistake is at the top.
@Test
@MainActor
func theLatestFinishedTaskComesFirstInTheAppAndOnTheIPhone() async throws {
  let core = try makeInMemoryCore()
  var tasks: [LorvexTask] = []
  for priority in [LorvexTask.Priority.p1, .p2, .p3] {
    tasks.append(try await core.createTask(.init(title: "Report", priority: priority)))
  }
  let ids = tasks.map(\.id)
  let mac = AppStore(core: core)
  let phone = MobileStore(core: core)
  for (scope, section) in [(MobileTasksScope.completed, TaskWorkspaceSection.completed), (.cancelled, .cancelled)] {
    for id in ids {
      if section == .completed {
        _ = try await core.completeTask(id: id)
      } else {
        _ = try await core.reopenTask(id: id)
        _ = try await core.cancelTask(id: id)
      }
      try await Task.sleep(for: .milliseconds(5))
    }
    let onMac = try await mac.taskWorkspacePage(
      status: section, filter: TaskWorkspaceFilter(text: "", listID: nil, priority: nil))
    #expect(onMac.tasks.map(\.id) == ids.reversed(), "\(section)")
    let onPhone = try #require(await phone.readTaskWorkspacePage(scope: scope, query: ""))
    #expect(onPhone.tasks.map(\.id) == ids.reversed(), "\(section)")
  }
}
