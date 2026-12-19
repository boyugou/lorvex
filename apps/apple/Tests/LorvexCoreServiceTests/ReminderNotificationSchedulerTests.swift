import Foundation
import Testing
import UserNotifications

@testable import LorvexCore

@Suite("Pending reminder reconciliation")
struct ReminderNotificationSchedulerTests {
  private static let taskPrefix = ScheduledTaskReminder.identifierPrefix
  private static let habitPrefix = UserNotificationHabitReminderScheduler.identifierPrefix
  private static let snoozeID = ScheduledTaskReminder.snoozeIdentifierPrefix + "one"

  private enum AddError: Error {
    case refused
    case capacity
  }

  private typealias PendingRequest = ReminderNotificationScheduler.PendingRequest

  private actor NotificationCenter {
    private(set) var pending: [String: PendingRequest]
    private(set) var authorizationCalls = 0
    let limit: Int
    let refused: Set<String>

    init(_ requests: [PendingRequest], limit: Int = 64, refused: Set<String> = []) {
      pending = Dictionary(uniqueKeysWithValues: requests.map { ($0.identifier, $0) })
      self.limit = limit
      self.refused = refused
    }

    func remove(_ identifiers: [String]) {
      for id in identifiers { pending.removeValue(forKey: id) }
    }

    func authorize() -> Bool {
      authorizationCalls += 1
      return true
    }

    func add(_ request: PendingRequest) throws {
      guard !refused.contains(request.identifier) else { throw AddError.refused }
      guard pending[request.identifier] != nil || pending.count < limit else {
        throw AddError.capacity
      }
      pending[request.identifier] = request
    }

    nonisolated var scheduler: ReminderNotificationScheduler {
      .init(
        pending: { await Array(self.pending.values) },
        remove: { await self.remove($0) },
        authorize: { await self.authorize() },
        add: { try await self.add(PendingRequest($0)) })
    }
  }

  private static func request(
    _ identifier: String, body: String = "Reminder", timeOffset: TimeInterval = 600
  ) -> UNNotificationRequest {
    let content = UNMutableNotificationContent()
    content.body = body
    return UNNotificationRequest(
      identifier: identifier, content: content,
      trigger: UNCalendarNotificationTrigger.oneShot(at: Date(timeIntervalSince1970: 2_000_000_000 + timeOffset)))
  }

  @Test("A refused addition leaves unchanged reminders in place")
  func failedAddPreservesPending() async {
    let unchanged = Self.request(Self.taskPrefix + "unchanged")
    let obsolete = Self.request(Self.taskPrefix + "obsolete")
    let added = Self.request(Self.taskPrefix + "added")
    let refused = Self.request(Self.taskPrefix + "refused")
    let snooze = Self.request(Self.snoozeID)
    let center = NotificationCenter(
      [unchanged, obsolete, snooze].map(PendingRequest.init), refused: [refused.identifier])

    let reports = await center.scheduler.replace([
      .init(prefix: Self.taskPrefix, requests: [added, refused, unchanged])
    ])

    #expect(reports.first?.status == .failed)
    #expect(reports.first?.scheduledCount == 1)
    #expect(reports.first?.retainedRequestIDs == [unchanged.identifier])
    #expect(await Set(center.pending.keys) == [unchanged.identifier, added.identifier, snooze.identifier])
  }

  @Test("Obsolete habits free capacity before adding tasks")
  func sharedBudgetIsFreedBeforeAdding() async {
    let task = Self.request(Self.taskPrefix + "existing")
    let newTask = Self.request(Self.taskPrefix + "new")
    let habit = Self.request(Self.habitPrefix + "kept")
    let obsoleteHabit = Self.request(Self.habitPrefix + "obsolete")
    let snooze = Self.request(Self.snoozeID)
    let center = NotificationCenter([task, habit, obsoleteHabit, snooze].map(PendingRequest.init), limit: 4)

    let reports = await center.scheduler.replace([
      .init(prefix: Self.taskPrefix, requests: [task, newTask]),
      .init(prefix: Self.habitPrefix, requests: [habit]),
    ])

    #expect(reports == [.scheduled(2), .scheduled(1)])
    #expect(
      await Set(center.pending.keys) == [task.identifier, newTask.identifier, habit.identifier, snooze.identifier])
    #expect(await center.authorizationCalls == 1)
  }

  @Test("A failed replacement cannot leave a superseded body or fire time")
  func failedReplacementRemovesChangedRequests() async {
    let withNotes = Self.request(Self.taskPrefix + "private", body: "Private notes")
    let oldTime = Self.request(Self.taskPrefix + "moved")
    let center = NotificationCenter(
      [withNotes, oldTime].map(PendingRequest.init), refused: [withNotes.identifier, oldTime.identifier])

    let reports = await center.scheduler.replace([
      .init(
        prefix: Self.taskPrefix,
        requests: [
          Self.request(withNotes.identifier),
          Self.request(oldTime.identifier, timeOffset: 900),
        ])
    ])

    #expect(reports.first?.scheduledCount == 0)
    #expect(await center.pending.isEmpty)
  }

  @Test("Clearing reminders needs no permission and leaves other notifications alone")
  func clearOnlyManagedNamespaces() async {
    let task = Self.request(Self.taskPrefix + "one")
    let habit = Self.request(Self.habitPrefix + "one")
    let snooze = Self.request(Self.snoozeID)
    let center = NotificationCenter([task, habit, snooze].map(PendingRequest.init))

    let reports = await center.scheduler.replace([.init(prefix: Self.taskPrefix, requests: [])])

    #expect(reports == [.scheduled(0)])
    #expect(await Set(center.pending.keys) == [habit.identifier, snooze.identifier])
    #expect(await center.authorizationCalls == 0)
  }
}
