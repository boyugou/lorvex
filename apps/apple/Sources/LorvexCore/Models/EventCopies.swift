/// What this device knows about the copy of one event in the system calendar.
///
/// A copy is compared by what it says, not by the event's version: a later part
/// split off a repeating event changes the days the earlier part covers
/// without writing the earlier part's own row.
public struct EventCopyRecord: Codable, Sendable, Equatable {
  /// Whether the system calendar holds a copy.
  public enum Presence: String, Codable, Sendable {
    /// Never looked up.
    case unknown = "u"
    case present = "p"
    case absent = "a"
    /// The copy was deleted to be written again, and has not been yet.
    case wanted = "w"
  }

  /// A digest of the title, the times, the place and the repeat rule.
  public var content: String
  /// A digest of the notes, kept apart so a change of time can leave the notes
  /// a person edited in the copy alone.
  public var notes: String
  /// The event's first day, near which its copy is looked for.
  public var day: String
  /// The days a repeating event skips, because the occurrence was cancelled or
  /// is an event of its own.
  public var skippedDays: [String]
  public var presence: Presence

  public init(
    content: String, notes: String, day: String, skippedDays: [String] = [],
    presence: Presence = .unknown
  ) {
    self.content = content
    self.notes = notes
    self.day = day
    self.skippedDays = skippedDays
    self.presence = presence
  }

  private enum CodingKeys: String, CodingKey {
    case content = "c"
    case notes = "n"
    case day = "d"
    case skippedDays = "x"
    case presence = "p"
  }

  /// Whether the copy this record describes says something else than `other`.
  public func differs(from other: Self) -> Bool {
    content != other.content || notes != other.notes || skippedDays != other.skippedDays
  }
}

/// One event whose copy in the system calendar is out of date.
public struct EventCopyChange: Sendable, Equatable {
  public let eventID: String
  /// The event as a calendar outside Lorvex shows it, or nil when it was deleted.
  public let event: CalendarTimelineEvent?
  /// What the copy says once it is up to date.
  public let record: EventCopyRecord
  /// What it said before, or nil for an event this device had not recorded.
  public let previous: EventCopyRecord?
  /// The repeating event this one was split from: the series of a moved
  /// occurrence, or the part before a later part.
  public let splitFromID: String?
  /// Whether the event's latest version was written on this device.
  public let isFromThisDevice: Bool

  public init(
    eventID: String, event: CalendarTimelineEvent?, record: EventCopyRecord,
    previous: EventCopyRecord?, splitFromID: String?, isFromThisDevice: Bool
  ) {
    self.eventID = eventID
    self.event = event
    self.record = record
    self.previous = previous
    self.splitFromID = splitFromID
    self.isFromThisDevice = isFromThisDevice
  }
}

/// The copies to bring up to date.
public struct EventCopyPlan: Sendable, Equatable {
  /// How many turns ``turn`` counts.
  public static let turnCount = 8

  public var changes: [EventCopyChange]
  /// A number below ``turnCount`` that usually differs between two devices of
  /// the same person, so that they do not write the same new copy at once.
  public var turn: Int

  public init(changes: [EventCopyChange] = [], turn: Int = 0) {
    self.changes = changes
    self.turn = turn
  }
}
