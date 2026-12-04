import Foundation
import UserNotifications

/// Reconciles the managed reminder namespaces against one pending-request snapshot.
struct ReminderNotificationScheduler: Sendable {
  struct Batch {
    let prefix: String
    let requests: [UNNotificationRequest]
  }

  struct PendingRequest: Equatable, Sendable {
    let identifier: String
    let title: String
    let body: String
    let fireDate: Date?

    init(_ request: UNNotificationRequest) {
      identifier = request.identifier
      title = request.content.title
      body = request.content.body
      let trigger = request.trigger as? UNCalendarNotificationTrigger
      fireDate = trigger?.dateComponents.date ?? trigger?.nextTriggerDate()
    }
  }

  let pending: @Sendable () async -> [PendingRequest]
  let remove: @Sendable ([String]) async -> Void
  let authorize: @Sendable () async throws -> Bool
  let add: @Sendable (UNNotificationRequest) async throws -> Void

  static var live: Self {
    Self(
      pending: {
        await UNUserNotificationCenter.current().pendingNotificationRequests().map(PendingRequest.init)
      },
      remove: { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: $0) },
      authorize: {
        try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
      },
      add: { try await UNUserNotificationCenter.current().add($0) })
  }

  func replace(_ batches: [Batch]) async -> [TaskReminderScheduleReport] {
    let existing = await pending().filter { request in
      batches.contains { request.identifier.hasPrefix($0.prefix) }
    }
    let desired = Dictionary(
      batches.flatMap(\.requests).map { ($0.identifier, PendingRequest($0)) },
      uniquingKeysWith: { _, replacement in replacement })
    // Keep valid pending requests throughout the pass. Retire obsolete requests
    // across both kinds before arming either, to free room under the shared cap.
    // A replaced time or body must also be withdrawn, including when the user
    // just opted to hide private notes and the replacement cannot be added.
    let obsolete = existing.filter { request in
      request.fireDate == nil || request != desired[request.identifier]
    }
    let obsoleteIDs = obsolete.map(\.identifier)
    let retainedIDs = Set(existing.map(\.identifier)).subtracting(obsoleteIDs)
    await removeIfNeeded(obsoleteIDs)

    guard !desired.isEmpty else { return batches.map { _ in .scheduled(0) } }
    do {
      guard try await authorize() else {
        await removeIfNeeded(Array(retainedIDs))
        return batches.map {
          $0.requests.isEmpty ? .scheduled(0) : .permissionDenied(requestedCount: $0.requests.count)
        }
      }
    } catch {
      return batches.map {
        $0.requests.isEmpty ? .scheduled(0) : failed($0.requests, at: 0, retainedIDs: retainedIDs, error: error)
      }
    }

    var reports: [TaskReminderScheduleReport] = []
    for batch in batches {
      reports.append(await arm(batch.requests, retainedIDs: retainedIDs))
    }
    return reports
  }

  private func removeIfNeeded(_ identifiers: [String]) async {
    if !identifiers.isEmpty { await remove(identifiers) }
  }

  private func arm(
    _ requests: [UNNotificationRequest], retainedIDs: Set<String>
  ) async -> TaskReminderScheduleReport {
    for (index, request) in requests.enumerated() {
      do {
        try await add(request)
      } catch {
        return failed(requests, at: index, retainedIDs: retainedIDs, error: error)
      }
    }
    return .scheduled(requests.count)
  }

  private func failed(
    _ requests: [UNNotificationRequest], at index: Int, retainedIDs: Set<String>, error: any Error
  ) -> TaskReminderScheduleReport {
    var report = TaskReminderScheduleReport.failed(
      scheduledCount: index, requestedCount: requests.count, error: error)
    report.retainedRequestIDs = retainedIDs.intersection(requests.dropFirst(index).map(\.identifier))
    return report
  }
}
