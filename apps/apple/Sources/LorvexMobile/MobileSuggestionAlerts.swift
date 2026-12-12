#if DEBUG
  import Foundation
  import LorvexCloudSync
  import LorvexCore
  import UserNotifications

  /// The request carries one random identifier. The mapping to a private
  /// workspace, revision and permitted actions stays on this device.
  public enum MobileSuggestionNotification {
    static let prefix = "lorvex.offer."
    static let quick = "lorvex.category.offer.quick"
    static let review = "lorvex.category.offer.review"
    static let add = "lorvex.offer.add"
    static let decline = "lorvex.offer.decline"
    static let open = "lorvex.offer.open"

    public static func handles(_ category: String) -> Bool { category == quick || category == review }

    public static var categories: Set<UNNotificationCategory> {
      let view = UNNotificationAction(identifier: open, title: MobileCaptureReceipt.open,
        options: [.foreground, .authenticationRequired])
      let accept = UNNotificationAction(identifier: add, title: MobileSuggestionCopy.addInbox,
        options: [.authenticationRequired])
      let dismiss = UNNotificationAction(identifier: decline, title: MobileSuggestionCopy.dismiss,
        options: [.authenticationRequired])
      // No customDismissAction. Swiping a banner away is never a decision.
      return [
        UNNotificationCategory(identifier: quick, actions: [accept, dismiss], intentIdentifiers: [], options: []),
        UNNotificationCategory(identifier: review, actions: [view], intentIdentifiers: [], options: []),
      ]
    }
  }

  @MainActor
  protocol SuggestionNotificationCenter {
    func allowsTitles() async -> Bool
    func send(_ request: UNNotificationRequest) async throws
    func withdraw(_ id: String)
  }

  struct SystemSuggestionCenter: SuggestionNotificationCenter {
    func allowsTitles() async -> Bool {
      let settings = await UNUserNotificationCenter.current().notificationSettings()
      switch settings.showPreviewsSetting {
      case .always, .whenAuthenticated: return true
      default: return false
      }
    }

    func send(_ request: UNNotificationRequest) async throws {
      let center = UNUserNotificationCenter.current()
      let settings = await center.notificationSettings()
      guard settings.authorizationStatus == .authorized, settings.alertSetting == .enabled else { throw CancellationError() }
      try await center.add(request)
    }

    func withdraw(_ id: String) {
      let center = UNUserNotificationCenter.current()
      center.removePendingNotificationRequests(withIdentifiers: [id])
      center.removeDeliveredNotifications(withIdentifiers: [id])
    }
  }

  @MainActor
  final class MobileSuggestionAlerts {
    typealias Category = MobileSuggestionNotification
    enum Mode: String, Codable { case off, discreet, titles }
    enum Intent: Equatable { case review, add, decline }

    struct Ticket: Codable, Equatable {
      let identifier: String
      let proposal: String
      let revision: String
      let category: String
      let expires: Date
    }

    private struct Inventory: Codable {
      let scope: String
      let mode: Mode
      var seen: Set<String>
      var ticket: Ticket?
    }

    private let defaults: UserDefaults
    private let center: any SuggestionNotificationCenter
    private static let key = "proposal-alert-inventory-v1"
    private var inventory: Inventory? {
      didSet {
        if let inventory, let bytes = try? JSONEncoder().encode(inventory) {
          defaults.set(bytes, forKey: Self.key)
        } else { defaults.removeObject(forKey: Self.key) }
      }
    }

    init(defaults: UserDefaults, center: any SuggestionNotificationCenter = SystemSuggestionCenter()) {
      self.defaults = defaults
      self.center = center
      if let data = defaults.data(forKey: Self.key) {
        inventory = try? JSONDecoder().decode(Inventory.self, from: data)
      }
    }

    func revoke() {
      if let ticket = inventory?.ticket { center.withdraw(ticket.identifier) }
      inventory = nil
    }

    /// Reconcile after *every* read and decision. Only a new arrival in
    /// the background can interrupt. Never alert for first sync or edits.
    func reconcile(_ items: [SharedSuggestionReview.Item], session: SharedSuggestionReview,
      mode: Mode, background: Bool, now: Date = Date()
    ) async {
      guard mode != .off else { revoke(); return }
      let seen = Set(items.map(\.card.reviewID))
      guard var state = inventory, state.scope == session.alertScope, state.mode == mode else {
        revoke()
        inventory = Inventory(scope: session.alertScope, mode: mode, seen: seen)
        return
      }
      let ready = items.filter { $0.phase == .ready && ($0.expires ?? .distantPast) > now }
      let fresh = ready.filter {
        guard !state.seen.contains($0.card.reviewID), let created = $0.created else { return false }
        return (0...3600).contains(now.timeIntervalSince(created))
      }
      state.seen = seen
      if let prior = state.ticket, prior.expires <= now || !ready.contains(where: {
        $0.card.reviewID == prior.proposal && $0.card.id == prior.revision
      }) {
        center.withdraw(prior.identifier)
        state.ticket = nil
      }
      inventory = state
      guard background, let first = fresh.first, let expiry = first.expires else { return }
      let grouped = fresh.count > 1 || state.ticket != nil
      // Never ask someone to accept an invisible task, even after unlock.
      let show = !grouped && mode == .titles ? await center.allowsTitles() : false
      var quick = false
      if show { quick = await session.allowsQuickAction(first) }
      guard inventory?.scope == state.scope, inventory?.mode == mode, inventory?.seen == seen,
        inventory?.ticket == state.ticket else { return }
      if let previous = state.ticket { center.withdraw(previous.identifier) }
      let ticket = Ticket(identifier: Category.prefix + UUID().uuidString,
        proposal: first.card.reviewID, revision: first.card.id,
        category: quick ? Category.quick : Category.review,
        expires: min(expiry, now.addingTimeInterval(3600)))
      let content = UNMutableNotificationContent()
      content.title = MobileSuggestionCopy.label
      content.body = show ? first.card.title : MobileSuggestionCopy.openSuggestions
      content.categoryIdentifier = ticket.category
      content.threadIdentifier = "lorvex.suggestions"
      let request = UNNotificationRequest(identifier: ticket.identifier, content: content, trigger: nil)
      state.ticket = ticket
      inventory = state
      do { try await center.send(request) }
      catch {
        if inventory?.ticket == ticket { inventory?.ticket = nil }
      }
      if inventory?.ticket != ticket { center.withdraw(ticket.identifier) }
    }

    func allowsTitles() async -> Bool { await center.allowsTitles() }

    func consume(id: String, category: String, action: String, scope: String, mode: Mode,
      now: Date = Date()
    ) -> (Ticket, Intent)? {
      guard let state = inventory, state.scope == scope, mode == state.mode, mode != .off,
        let ticket = state.ticket, ticket.identifier == id, category == ticket.category else { return nil }
      let intent: Intent
      switch action {
      case UNNotificationDefaultActionIdentifier, Category.open: intent = .review
      case Category.add where category == Category.quick && mode == .titles: intent = .add
      case Category.decline where category == Category.quick && mode == .titles: intent = .decline
      default: return nil
      }
      inventory?.ticket = nil
      center.withdraw(id)
      return (ticket, ticket.expires > now ? intent : .review)
    }
  }
#endif
