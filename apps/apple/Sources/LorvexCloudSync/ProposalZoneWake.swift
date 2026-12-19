#if DEBUG
  @preconcurrency import CloudKit
  import Foundation
  import LorvexCore

  /// A hint to fetch, never a source of account, zone, grant or proposal data.
  /// The subscription is shared by devices. One device disabling alerts
  /// must not remove it for all the others.
  public struct ProposalZoneWake: Sendable {
    private static let prefix = "lorvex.offer.qa."
    private let subscription: String

    static func identifier(scope: String) -> String { prefix + scope }

    public init?(_ info: [String: Any]) {
      guard let push = CKNotification(fromRemoteNotificationDictionary: info) as? CKRecordZoneNotification,
        push.containerIdentifier == LorvexProductMetadata.cloudKitContainerIdentifier,
        push.databaseScope == .private, let id = push.subscriptionID,
        id.hasPrefix(Self.prefix), id.utf8.count == Self.prefix.utf8.count + 64,
        id.dropFirst(Self.prefix.count).allSatisfy(\.isHexDigit)
      else { return nil }
      subscription = id
    }

    public func matches(_ receiver: ProposalReceiver) -> Bool {
      subscription == Self.identifier(scope: receiver.scope)
    }
  }

  extension CloudKitProposalZone {
    /// Install once per disposable zone, then verify the server's copy.
    /// Only the owner of the entire QA run removes this subscription.
    func ensureWakeSubscription() async throws {
      let id = ProposalZoneWake.identifier(scope: scope)
      try await checkAccount()
      do {
        try await verifyWakeSubscription()
        return
      } catch let error as CKError where error.code == .unknownItem {}
      let subscription = CKRecordZoneSubscription(zoneID: zoneID, subscriptionID: id)
      let info = CKSubscription.NotificationInfo()
      info.shouldSendContentAvailable = true
      subscription.notificationInfo = info
      try await checkAccount()
      _ = try await database.save(subscription)
      try await verifyWakeSubscription()
    }

    /// A receiver must never create a missing zone or subscription.
    func verifyWakeSubscription() async throws {
      try await checkAccount()
      let existing = try await database.subscription(for: ProposalZoneWake.identifier(scope: scope))
      try await checkAccount()
      try validateWake(existing)
    }

    private func validateWake(_ subscription: CKSubscription) throws {
      guard let zone = subscription as? CKRecordZoneSubscription,
        zone.subscriptionID == ProposalZoneWake.identifier(scope: scope),
        zone.zoneID == zoneID, zone.recordType == nil,
        let info = zone.notificationInfo, info.shouldSendContentAvailable,
        !info.shouldBadge, info.soundName == nil, info.alertBody == nil,
        info.alertLocalizationKey == nil, info.desiredKeys?.isEmpty != false
      else { throw ProposalCommitError.invalidRecord }
    }

    func removeWakeSubscription() async throws {
      let id = ProposalZoneWake.identifier(scope: scope)
      try await checkAccount()
      do {
        _ = try await database.deleteSubscription(withID: id)
        try await checkAccount()
        _ = try await database.subscription(for: id)
        throw ProposalCommitError.incomplete
      } catch let error as CKError where error.code == .unknownItem {
        try await checkAccount()
      }
    }
  }
#endif
