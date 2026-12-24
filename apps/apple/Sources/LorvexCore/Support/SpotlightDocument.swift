#if canImport(CoreSpotlight)
  @preconcurrency import CoreSpotlight
  import Foundation
  import UniformTypeIdentifiers

  /// The kinds of items the app has in the system's search index.
  enum SpotlightDomain: String, Sendable, CaseIterable {
    case tasks = "lorvex.tasks"
    case lists = "lorvex.lists"
    case habits = "lorvex.habits"
    case reviews = "lorvex.reviews"
    case calendarEvents = "lorvex.calendar-events"

    /// How many groups take turns.
    static let groupCount = 8

    /// The name the system knows a group of this domain by. No name is the beginning of another,
    /// because the system deletes everything below a name with it.
    func name(ofGroup group: Int) -> String { "\(group).\(rawValue)" }

    /// The names of what was written before the given group: the groups that had their turn, and the
    /// plain name from before there were groups. The next two groups are left out. The system may
    /// delete so late that the app has already written to them.
    func names(beforeGroup group: Int) -> [String] {
      let turns = 1..<(Self.groupCount - 2)
      return [rawValue] + turns.map { name(ofGroup: (group - $0 + Self.groupCount) % Self.groupCount) }
    }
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
    /// The day a task is due, in words. The system shows its own due date attribute with a time of
    /// day, and a task has none.
    var due: String?
    let route: LorvexDeepLinkRoute

    init(task: TaskSearchIndexEntry) {
      self.init(.tasks, title: task.title, route: .task(task.id))
      // Stored as midnight in UTC, and read there, so it names the same day in every time zone.
      due = task.dueDate.map {
        LorvexTaskRowPlan.dueLabel(LorvexDateFormatters.string($0, dateStyle: .medium, timeZone: .gmt))
      }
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
      self.init(.calendarEvents, title: event.title, route: .event(event.eventID))
    }

    private init(_ domain: SpotlightDomain, title: String, route: LorvexDeepLinkRoute) {
      self.domain = domain
      identifier = route.spotlightIdentifier ?? route.url.absoluteString
      self.title = title
      self.route = route
    }

    func searchableItem(inGroup group: Int) -> CSSearchableItem {
      let attributes = CSSearchableItemAttributeSet(contentType: domain == .tasks ? .text : .content)
      attributes.title = title
      attributes.contentDescription = due
      attributes.contentURL = route.url
      return CSSearchableItem(
        uniqueIdentifier: identifier, domainIdentifier: domain.name(ofGroup: group), attributeSet: attributes)
    }

    /// A value that differs whenever the item would. It is the same in every run of the app,
    /// because the index keeps a sum of these from one run to the next.
    var fingerprint: UInt64 {
      var hash: UInt64 = 0xcbf2_9ce4_8422_2325
      func add(_ byte: UInt8) { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
      for text in [identifier, title, due ?? ""] {
        for byte in text.utf8 { add(byte) }
        // No text holds this byte, so the end of one part cannot pass for the start of the next.
        add(0xff)
      }
      // Spread the last bytes over the whole value, which the sum of many needs.
      hash = (hash ^ (hash >> 30)) &* 0xbf58_476d_1ce4_e5b9
      hash = (hash ^ (hash >> 27)) &* 0x94d0_49bb_1331_11eb
      return hash ^ (hash >> 31)
    }
  }
#endif
