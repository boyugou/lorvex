#if canImport(EventKit)
  @preconcurrency import EventKit
  import Foundation
  import LorvexCore
  import LorvexStore
  #if canImport(UIKit)
    import UIKit
  #endif

  actor MobileLiveEventKitAccess: MobileEventKitAccessing {
    private let store: EKEventStore
    private let loadCalendarID: @Sendable () async -> String?
    private let saveConfirmedReadAccess: @Sendable (Bool) -> Void
    private let loadConfirmedReadAccess: @Sendable () -> Bool

    init(
      store: EKEventStore = EKEventStore(),
      loadCalendarID: @escaping @Sendable () async -> String? = { nil },
      loadConfirmedReadAccess: @escaping @Sendable () -> Bool = { false },
      saveConfirmedReadAccess: @escaping @Sendable (Bool) -> Void = { _ in }
    ) {
      self.store = store
      self.loadCalendarID = loadCalendarID
      self.loadConfirmedReadAccess = loadConfirmedReadAccess
      self.saveConfirmedReadAccess = saveConfirmedReadAccess
    }

    func requestAccess() async throws -> Bool {
      if isReadAuthorized() { return true }
      switch EKEventStore.authorizationStatus(for: .event) {
      case .notDetermined:
        let granted = try await store.requestFullAccessToEvents()
        if granted {
          saveConfirmedReadAccess(true)
          store.reset()
        }
        return granted
      case .fullAccess:
        saveConfirmedReadAccess(true)
        return true
      default:
        return false
      }
    }

    nonisolated func isReadAuthorized() -> Bool {
      switch EKEventStore.authorizationStatus(for: .event) {
      case .fullAccess:
        saveConfirmedReadAccess(true)
        return true
      case .notDetermined:
        return loadConfirmedReadAccess()
      default:
        return false
      }
    }

    func availableCalendars() async throws -> [EventKitCalendarDescriptor] {
      guard isReadAuthorized() else { throw MobileEventKitAccessError.readAccessDenied }
      let lorvexID = await loadCalendarID()
      return EventKitImport.calendars(
        store.calendars(for: .event), excluding: lorvexID,
        untitled: String(
          localized: "calendar.picker.untitled", defaultValue: "Untitled Calendar",
          table: "Localizable", bundle: MobileL10n.bundle))
    }

    func fetchEvents(
      start: Date,
      end: Date,
      calendarFilter: EventKitCalendarFilter = .all
    ) async throws -> [EventKitFetchedEvent] {
      guard isReadAuthorized() else { throw MobileEventKitAccessError.readAccessDenied }
      var events: [EventKitFetchedEvent] = []
      let lorvexID = await loadCalendarID()
      store.forEachImportCandidate(
        from: start, to: end, lorvexCalendarID: lorvexID, filter: calendarFilter
      ) { event, legacyBase in
        guard var fetched = Self.fetchedEvent(from: event) else { return }
        if let legacyBase, let components = EventKitProviderIdentity.components(fetched.key) {
          fetched.legacyKey = legacyBase + components.suffix
        }
        events.append(fetched)
      }
      return events
    }

    static func fetchedEvent(from event: EKEvent) -> EventKitFetchedEvent? {
      EventKitImport.project(
        event, as: .occurrence,
        color: hexColor(from: event.calendar?.cgColor),
        untitledCalendar: String(
          localized: "calendar.picker.untitled", defaultValue: "Untitled Calendar",
          table: "Localizable", bundle: MobileL10n.bundle))
    }

    static func hexColor(from cgColor: CGColor?) -> String? {
      guard let cgColor else { return nil }
      #if canImport(UIKit)
        let color = UIColor(cgColor: cgColor)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        return String(
          format: "#%02X%02X%02X",
          Int((red * 255).rounded()),
          Int((green * 255).rounded()),
          Int((blue * 255).rounded()))
      #else
        return nil
      #endif
    }
  }
#endif
