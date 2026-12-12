import LorvexCore
import Testing

@testable import LorvexMobile

// The iOS task lists mark a task that waits on an unfinished task Blocked, and
// its row offers no Start, from the ids each page reads with its tasks.

@MainActor
@Test
func mobileTaskPagesMarkATaskThatWaitsOnAnUnfinishedOne() async throws {
  // The seeded "Book the offsite venue" waits on "Draft the team offsite agenda".
  let store = MobileStore(core: try await makeSeededInMemoryCore())
  let page = await store.taskWorkspacePage(scope: .all, query: "")
  #expect(page.tasks.contains { $0.id == LorvexPreviewSeedID.venueTask })
  #expect(page.blockedTaskIDs == [LorvexPreviewSeedID.venueTask])
  let search = await store.taskWorkspacePage(scope: .all, query: "venue")
  #expect(search.blockedTaskIDs == [LorvexPreviewSeedID.venueTask])

  _ = await store.completeTask(LorvexPreviewSeedID.agendaTask)
  let reloaded = await store.taskWorkspacePage(scope: .all, query: "")
  #expect(reloaded.blockedTaskIDs.isEmpty)
}

@Test
func appendedTaskPagesKeepEveryPagesMarks() {
  let first = MobileTaskWorkspacePage(
    tasks: [], totalMatching: 2, nextOffset: 1, blockedTaskIDs: ["a"])
  let second = MobileTaskWorkspacePage(
    tasks: [], totalMatching: 2, nextOffset: nil, blockedTaskIDs: ["b"])
  #expect(first.appending(second).blockedTaskIDs == ["a", "b"])
}

/// Resolving the prerequisite here keeps the shared UI sample's Someday
/// task intact for other tests. The detail reloads from this revision.
@MainActor
@Test
func mobileTaskDetailUnlocksAfterItsPrerequisiteIsCompleted() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = MobileStore(core: core)
  let venue = try await core.loadTask(id: LorvexPreviewSeedID.venueTask)
  let revision = store.taskWorkspaceRevision
  let before = await store.dependencyTasks(for: venue.dependsOn)
  #expect(venue.isHeldUp(by: before))
  #expect(await store.completeTask(LorvexPreviewSeedID.agendaTask))
  #expect(store.taskWorkspaceRevision != revision)
  let after = await store.dependencyTasks(for: venue.dependsOn)
  #expect(after.first?.status == .completed)
  #expect(!venue.isHeldUp(by: after))
  #expect(await store.startTask(venue.id))
}
