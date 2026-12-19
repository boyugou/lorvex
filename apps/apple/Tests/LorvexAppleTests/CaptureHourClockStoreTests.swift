import Foundation
import XCTest

@testable import LorvexApple
@testable import LorvexMobile

/// The two entry points take their languages from Foundation. The same test
/// can run with -AppleLanguages '(pl,de)' to exercise the bilingual clock path.
final class CaptureHourClockStoreTests: XCTestCase {
  @MainActor
  func testCapturePersistsTheHourShownInThePreview() async throws {
    let codes = Set(
      Locale.preferredLanguages.compactMap { $0.split(whereSeparator: { $0 == "-" || $0 == "_" }).first?.lowercased() })
    let readsClock = !codes.isDisjoint(with: ["fr", "pt", "de", "vi"])
    let line = "Meeting 15h #paperwork"
    for mobile in [false, true] {
      let core = try await makeSeededInMemoryCore()
      let suite = "capture-hour-clock-\(UUID().uuidString)"
      let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      let today: Date
      if mobile {
        let store = MobileStore(core: core, defaults: defaults)
        await store.refresh()
        today = try store.captureStorageDate(daysFromLogicalToday: 0)
        XCTAssertEqual(store.captureParse(line).startMinutes, readsClock ? 900 : nil)
        store.captureDraft = MobileCaptureDraft(title: line)
        await store.submitCaptureDraft()
        XCTAssertNil(store.errorMessage)
      } else {
        let store = AppStore(core: core, defaults: defaults)
        await store.refresh()
        today = try store.storageDate(daysFromLogicalToday: 0)
        XCTAssertEqual(store.captureParse(line).startMinutes, readsClock ? 900 : nil)
        let saved = await store.captureLine(line)
        XCTAssertTrue(saved)
      }
      let rows = try await core.listTasks(
        status: "open", listID: nil, priority: nil, text: "Meeting", limit: 10, offset: 0)
      let task = try XCTUnwrap(rows.tasks.first { $0.rawInput == line })
      XCTAssertEqual(task.title, "Meeting")
      XCTAssertTrue(task.tags.contains("paperwork"))
      XCTAssertEqual(task.plannedDate, readsClock ? today : nil)
      XCTAssertEqual(task.plannedTime?.lowerBound, readsClock ? 900 : nil)
      XCTAssertEqual(task.estimatedMinutes, readsClock ? nil : 900)
    }
  }
}
