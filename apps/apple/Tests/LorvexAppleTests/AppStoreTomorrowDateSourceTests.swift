import Foundation
import LorvexCore
import Testing

@testable import LorvexApple
@testable import LorvexMobile

@Suite("Tomorrow date source")
struct TomorrowDateSourceTests {
  /// Tomorrow follows the zone the app plans in, not the device's.
  /// Pacific/Pago_Pago is 25 hours behind Pacific/Kiritimati, so at any moment
  /// at least one of them is on another day than the device.
  @MainActor
  @Test(
    "defer actions land on the product zone's tomorrow",
    arguments: ["Pacific/Pago_Pago", "Pacific/Kiritimati"])
  func deferActionsLandOnTheProductTomorrow(zone: String) async throws {
    // The stores read the system clock, so the core does too:
    // `makeInMemoryCore` fixes its clock at the device's morning.
    let core = try SwiftLorvexCoreService.inMemory()
    _ = try await core.setPreference(key: "timezone", value: zone)
    let today = try await core.getSessionContext().date
    let planned = try #require(LorvexDateFormatters.ymdUTC.date(from: today))
    var ids: [LorvexTask.ID] = []
    for index in 0..<4 {
      ids.append(try await core.createTask(.init(title: "Task \(index)", plannedDate: planned)).id)
    }
    func day(of id: LorvexTask.ID) async throws -> String {
      LorvexDateFormatters.ymdUTC.string(from: try #require(try await core.loadTask(id: id).plannedDate))
    }
    let tomorrow = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: 1))
    let inThreeDays = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: 3))

    let mac = AppStore(core: core)
    await mac.refresh()
    mac.selectedTaskID = ids[0]
    await mac.deferSelectedTask()
    mac.setTodaySelection([ids[1]])
    await mac.deferTodaySelection()
    #expect(try await day(of: ids[0]) == tomorrow)
    #expect(try await day(of: ids[1]) == tomorrow)

    let phone = MobileStore(core: core)
    await phone.refresh()
    #expect(await phone.deferTask(ids[2], byDays: 3))
    #expect(await phone.deferTasksToTomorrow([ids[3]]))
    #expect(try await day(of: ids[2]) == inThreeDays)
    #expect(try await day(of: ids[3]) == tomorrow)
  }

  @Test("watch defer actions share the LorvexWatchStore tomorrowDate helper")
  func watchDeferActionsShareTomorrowDateHelper() throws {
    let actions = try source(
      packageRoot().appending(path: "Sources/LorvexWatch/LorvexWatchStoreTaskActions.swift"))
    #expect(actions.contains("private func tomorrowDate() async throws -> Date"))
    #expect(actions.contains("let day = try await mutationLogicalDay()"))
    #expect(!actions.contains("Calendar.current.date(byAdding: .day"))
    #expect(actions.components(separatedBy: "let tomorrow = try await tomorrowDate()").count - 1 == 1)
    #expect(actions.contains("LorvexDateFormatters.ymdUTC.string(from: tomorrow)"))
    #expect(actions.contains("try await core.deferTask(id: id, until: tomorrow)"))
    #expect(!actions.contains("?? self.now()"))
  }
}

private func source(_ url: URL) throws -> String {
  try String(contentsOf: url, encoding: .utf8)
}

private func packageRoot() -> URL {
  var url = URL(fileURLWithPath: #filePath)
  while url.lastPathComponent != "apps" {
    url.deleteLastPathComponent()
  }
  return url.appending(path: "apple")
}
