import Foundation
import LorvexCore
import Testing

@testable import LorvexApple
@testable import LorvexMobile

@MainActor
@Test(arguments: [false, true])
func savingACaptureKeepsASeparatedMonthAndNumberUndated(mobile: Bool) async throws {
  let core = try await makeSeededInMemoryCore()
  let suite = "capture-phrase-boundaries-\(UUID().uuidString)"
  let defaults = try #require(UserDefaults(suiteName: suite))
  defer { defaults.removePersistentDomain(forName: suite) }

  let line = "Call May #paperwork 5"
  if mobile {
    let store = MobileStore(core: core, defaults: defaults)
    await store.refresh()
    store.captureDraft = MobileCaptureDraft(title: line)
    await store.submitCaptureDraft()
    #expect(store.errorMessage == nil)
  } else {
    let store = AppStore(core: core, defaults: defaults)
    await store.refresh()
    #expect(await store.captureLine(line))
  }
  let rows = try await core.listTasks(
    status: "open", listID: nil, priority: nil, text: "Call May", limit: 10, offset: 0)
  let saved = try #require(rows.tasks.first { $0.rawInput == line })
  #expect(saved.title == "Call May 5")
  #expect(saved.plannedDate == nil)
  #expect(saved.dueDate == nil)
  #expect(saved.tags.contains("paperwork"))
}
