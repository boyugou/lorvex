/// The open parts of consecutive days, for answering when a person has time.
public struct FreeTimeReport: Equatable, Sendable {
  public struct Day: Equatable, Sendable {
    /// `YYYY-MM-DD` in ``FreeTimeReport/timezone``.
    public var date: String
    /// Disjoint, in start order, in minutes since midnight.
    public var free: [Range<Int>]
    /// Titles of the events that last the whole day.
    public var allDayEvents: [String]

    public init(date: String, free: [Range<Int>], allDayEvents: [String]) {
      self.date = date
      self.free = free
      self.allDayEvents = allDayEvents
    }
  }

  public var timezone: String
  public var workingHours: Range<Int>
  public var days: [Day]
  public var eventKitCache: EventKitCacheCoverage

  public init(
    timezone: String, workingHours: Range<Int>, days: [Day], eventKitCache: EventKitCacheCoverage
  ) {
    self.timezone = timezone
    self.workingHours = workingHours
    self.days = days
    self.eventKitCache = eventKitCache
  }
}
