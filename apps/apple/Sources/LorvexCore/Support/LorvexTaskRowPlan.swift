import Foundation
import SwiftUI

/// A task's planned work day and its independent deadline, as a row and its
/// spoken label name them. Only an explicit work date creates one.
public struct LorvexTaskRowPlan: Equatable, Sendable {
  /// Full phrase for speech ("Planned for tomorrow").
  public let work: String
  /// The day as a label beside the calendar symbol ("Tomorrow · 9:00 AM").
  public let rowWork: String
  /// False when a heading or the matching due flag names the day, leaving
  /// `rowWork` the time alone.
  public let namesDay: Bool
  public let deadline: String?
  public let sharesDeadline: Bool
  /// Whether the plan is a day and nothing more.
  public let isDayOnly: Bool
  public let overdue: Bool
  public let dueSoon: Bool
  /// The work date on a surface with a separate Due column.
  public let workOnly: String

  public init?(
    _ task: LorvexTask, now: Date = Date(), timeZone: TimeZone,
    dayInHeading: String? = nil, timeAlreadyShown: Bool = false
  ) {
    guard let planned = task.plannedDate else { return nil }
    let key = LorvexDateFormatters.ymdUTC.string(from: planned)
    let today = PlannedDayBridge.storageDate(forLocalInstant: now, timeZone: timeZone)
    let slot =
      timeAlreadyShown && key == LorvexDateFormatters.ymdUTC.string(from: today)
      ? nil : task.plannedTime
    // Today already names this day. Keep a saved time if the timeline didn't
    // supply it; an earlier plan on a carried-over task still names its day.
    guard key != dayInHeading || slot != nil else { return nil }
    let day = LorvexDayPhrase.phrase(for: planned, storageToday: today, position: .inline)
    let plan = String(localized: "task.row.planned_day", defaultValue: "Planned for \(day)", bundle: CoreL10n.bundle)
    sharesDeadline = task.dueDate.map { LorvexDateFormatters.ymdUTC.string(from: $0) == key } ?? false
    let clock = slot.map { lorvexClockRangeLabel(startMinutes: $0.lowerBound, endMinutes: $0.upperBound) }
    isDayOnly = clock == nil
    workOnly = [plan, clock].compactMap { $0 }.joined(separator: " · ")
    if sharesDeadline {
      let both = Self.plannedAndDueLabel(day)
      work = [both, clock].compactMap { $0 }.joined(separator: " · ")
      deadline = nil
    } else {
      work = workOnly
      deadline = task.dueDate.map {
        Self.dueLabel(LorvexDayPhrase.deadline($0, storageToday: today))
      }
    }
    namesDay = key != dayInHeading && !(sharesDeadline && clock != nil)
    let name = LorvexDayPhrase.phrase(for: planned, storageToday: today, position: .leading)
    rowWork = [namesDay ? name : nil, clock].compactMap { $0 }.joined(separator: " · ")
    overdue = task.isOverdue(now: now, timeZone: timeZone)
    dueSoon = task.isDueSoon(now: now, timeZone: timeZone)
  }

  public static func plannedAndDueLabel(_ day: String) -> String {
    String(localized: "task.row.planned_and_due", defaultValue: "Planned and due \(day)", bundle: CoreL10n.bundle)
  }

  public static func dueLabel(_ day: String) -> String {
    String(localized: "quick_add.preview.due", defaultValue: "Due \(day)", bundle: CoreL10n.bundle)
  }
}

extension EnvironmentValues {
  /// The work day named by the page heading, such as Today.
  @Entry public var lorvexTaskRowDay: String? = nil
}
