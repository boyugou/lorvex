import Foundation
import GRDB
import LorvexCore
import LorvexMobile
import Testing

@testable import LorvexApple

@MainActor
@Test(arguments: [ResultCode.SQLITE_BUSY_SNAPSHOT, .SQLITE_LOCKED, .SQLITE_ABORT, .SQLITE_INTERRUPT])
func temporaryReadFailureKeepsTheVisibleWorkspace(code: ResultCode) async throws {
  let core = StubCoreService(preview: try await makeSeededInMemoryCore())
  let suite = "WorkspaceInterruption.\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suite))
  defer { defaults.removePersistentDomain(forName: suite) }
  let mac = AppStore(core: core, defaults: defaults)
  let mobile = MobileStore(core: core, defaults: defaults)
  await mac.refresh()
  await mobile.refresh()
  let selected = try #require(mobile.snapshot.today.tasks.first?.id)
  mac.selectedTaskID = selected
  mobile.selectTask(selected)
  let lists = try #require(mobile.lists)
  let week = try #require(mobile.snapshot.weeklyReview)

  core.weeklySnapshotReadGate = { _ in throw DatabaseError(resultCode: code) }
  await mac.refresh()
  await mobile.refresh()
  #expect(mac.today.tasks.contains { $0.id == selected })
  #expect(mobile.snapshot.today.tasks.contains { $0.id == selected })
  #expect(mac.selectedTaskID == selected)
  #expect(mobile.selectedTaskID == selected)
  #expect(mac.lists == lists)
  #expect(mobile.lists == lists)
  #expect(mac.weeklyReview == week)
  #expect(mobile.snapshot.weeklyReview == week)
  #expect(mac.errorMessage != nil)
  #expect(mobile.errorMessage != nil)

  core.weeklySnapshotReadGate = nil
  let list = try await core.preview.createList(name: "After recovery", description: nil)
  await mac.refresh()
  await mobile.refresh()
  #expect(mac.errorMessage == nil)
  #expect(mobile.errorMessage == nil)
  #expect(mac.lists?.lists.contains { $0.id == list.id } == true)
  #expect(mobile.lists?.lists.contains { $0.id == list.id } == true)
}
