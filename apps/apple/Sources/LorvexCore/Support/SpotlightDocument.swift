#if canImport(CoreSpotlight)
  @preconcurrency import CoreSpotlight
  import Foundation
  import UniformTypeIdentifiers

  /// The groups the app's items form in the system's search index. A group is replaced as a whole.
  enum SpotlightDomain: String, Sendable, CaseIterable {
    case tasks = "lorvex.tasks"
    case lists = "lorvex.lists"
    case habits = "lorvex.habits"
    case reviews = "lorvex.reviews"
    case calendarEvents = "lorvex.calendar-events"
  }

  /// One thing people can find in the system's search.
  ///
  /// Privacy: these fields are all that reaches the system's index. It gets the title, a review's
  /// date and a task's due day. Notes, assistant notes, checklists, tags, a list's description, a
  /// habit's cue, a review's text, and an event's time, place and source stay out of it.
  struct SpotlightDocument: Equatable, Sendable {
    let domain: SpotlightDomain
    /// What the system hands back when the result is opened
    /// (``LorvexDeepLinkRoute/init(spotlightIdentifier:)``).
    let identifier: String
    let title: String
    /// Midnight, in the device's time zone, of a task's due day, so the result shows the day the
    /// task is due wherever the device is.
    var dueDate: Date?
    let route: LorvexDeepLinkRoute

    init(task: TaskSearchIndexEntry) {
      self.init(.tasks, title: task.title, route: .task(task.id))
      dueDate = task.dueDate.map { PlannedDayBridge.displayDate(forStorageDate: $0) }
    }

    init(list: LorvexList) {
      self.init(.lists, title: list.displayName, route: .list(list.id))
    }

    init(habit: LorvexHabit) {
      self.init(.habits, title: habit.name, route: .habit(habit.id))
    }

    init(review: DailyReviewEntry) {
      // The review's day is a calendar day, not an instant: read and written in UTC so it never
      // shifts across the device's time zone.
      let day =
        LorvexDateFormatters.ymdUTC.date(from: review.date).map {
          LorvexDateFormatters.string($0, dateStyle: .medium, timeZone: .gmt)
        } ?? review.date
      self.init(
        .reviews,
        title: String(
          localized: "spotlight.daily_review.title", defaultValue: "Daily Review \(day)", table: "Localizable",
          bundle: CoreL10n.bundle),
        route: .review(date: review.date))
    }

    init(event: CalendarSearchIndexEntry) {
      // An event has no page of its own, so its result opens the calendar.
      self.init(
        .calendarEvents, title: event.title, route: .destination(.calendar),
        identifier: LorvexDeepLinkRoute.spotlightEventPrefix + event.eventID)
    }

    private init(
      _ domain: SpotlightDomain, title: String, route: LorvexDeepLinkRoute, identifier: String? = nil
    ) {
      self.domain = domain
      self.identifier = identifier ?? route.spotlightIdentifier ?? route.url.absoluteString
      self.title = title
      self.route = route
    }

    var searchableItem: CSSearchableItem {
      let attributes = CSSearchableItemAttributeSet(contentType: domain == .tasks ? .text : .content)
      attributes.title = title
      attributes.dueDate = dueDate
      attributes.contentURL = route.url
      return CSSearchableItem(
        uniqueIdentifier: identifier, domainIdentifier: domain.rawValue, attributeSet: attributes)
    }

    /// A value that differs whenever the item would. It is the same in every run of the app,
    /// because the index keeps a sum of these from one run to the next.
    var fingerprint: UInt64 {
      var hash: UInt64 = 0xcbf2_9ce4_8422_2325
      func add(_ byte: UInt8) { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
      for text in [identifier, title] {
        for byte in text.utf8 { add(byte) }
        // No text holds this byte, so the end of one part cannot pass for the start of the next.
        add(0xff)
      }
      if let dueDate {
        withUnsafeBytes(of: dueDate.timeIntervalSinceReferenceDate.bitPattern.littleEndian) { $0.forEach(add) }
      }
      // Spread the last bytes over the whole value, which the sum of many needs.
      hash = (hash ^ (hash >> 30)) &* 0xbf58_476d_1ce4_e5b9
      hash = (hash ^ (hash >> 27)) &* 0x94d0_49bb_1331_11eb
      return hash ^ (hash >> 31)
    }
  }
#endif
