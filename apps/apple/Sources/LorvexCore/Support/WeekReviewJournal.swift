import Foundation

/// The journal rows shown beside a week's task activity. A journal write returns
/// its complete row, including fields merged from peers, so it can update the
/// list immediately. A history read still discovers other dates and deletions.
public struct WeekReviewJournal {
  public struct Read: Sendable {
    fileprivate let id = UUID()
    fileprivate let dates: ClosedRange<String>

    public func load(from core: any LorvexReviewServicing) async throws -> [DailyReviewEntry] {
      try await core.getReviewHistory(from: dates.lowerBound, to: dates.upperBound, limit: 7)
    }
  }

  public private(set) var entries: [DailyReviewEntry] = []
  private var latestRead: UUID?
  private var savedDuringRead: [String: DailyReviewEntry] = [:]

  public init() {}

  private static func dates(endingOn day: String) -> ClosedRange<String> {
    let first = LorvexDateFormatters.ymdUTCAddingDays(day, days: -6) ?? day
    return min(first, day)...day
  }

  public mutating func beginRead(endingOn day: String) -> Read {
    let read = Read(dates: Self.dates(endingOn: day))
    latestRead = read.id
    savedDuringRead.removeAll()
    entries.removeAll { !read.dates.contains($0.date) }
    return read
  }

  /// A failed read keeps the visible dates. An obsolete read cannot change the
  /// list or raise an error over a newer week.
  @discardableResult
  public mutating func finish(_ read: Read, with rows: [DailyReviewEntry]?) -> Bool {
    guard latestRead == read.id else { return false }
    if let rows {
      if savedDuringRead.isEmpty {
        entries = rows
      } else {
        let readDates = Set(rows.map(\.date))
        entries = rows.map { savedDuringRead[$0.date]?.preferringNewerVersion($0) ?? $0 }
        entries += savedDuringRead.values.filter { !readDates.contains($0.date) && read.dates.contains($0.date) }
        entries.sort { $0.date > $1.date }
      }
    }
    latestRead = nil
    savedDuringRead.removeAll()
    return true
  }

  public mutating func record(_ saved: DailyReviewEntry, weekEnding day: String) {
    let latest = saved.preferringNewerVersion(entries.first { $0.date == saved.date })
      .preferringNewerVersion(savedDuringRead[saved.date])
    if latestRead != nil { savedDuringRead[saved.date] = latest }
    let dates = Self.dates(endingOn: day)
    entries.removeAll { $0.date == saved.date || !dates.contains($0.date) }
    if dates.contains(saved.date) {
      let index = entries.firstIndex { $0.date < saved.date } ?? entries.endIndex
      entries.insert(latest, at: index)
    }
  }
}
