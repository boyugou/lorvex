import Foundation
import LorvexDomain
import LorvexStore

/// Moving a recurring task's due date moves the day its rule is pinned to: a
/// monthly rule on the 6th, moved to the 15th, repeats on the 15th from then on.
enum RecurrenceReanchor {
  private static let weekdayCodes = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]

  /// The canonical rule `json` with its one pinned day (day of the month, month
  /// of the year, or weekday) set to the one `date` falls on, or nil when the rule
  /// pins no single day or already names it. A rule that lists several days, or
  /// counts an ordinal weekday, is left as the user wrote it. The day of the month
  /// is the one creating the series on `date` would pin, so a month's last day
  /// repeats on last days. A rule already on last days stays there when `date` is
  /// its own month's last day, including February 28 of a common year.
  static func rule(_ json: String, movedTo date: String) -> String? {
    guard let ymd = IsoDate.parse(date),
      case .object(var object)? = JSONValue.parse(json),
      case .string(let freq)? = object["FREQ"]
    else { return nil }
    var changed = false

    func pin(_ key: String, to value: JSONValue) {
      guard case .array(let current)? = object[key], current.count == 1, current[0] != value
      else { return }
      object[key] = .array([value])
      changed = true
    }

    func pinMonthDay() {
      let nextDay = IsoDate.addingDays(ymd, 1)
      if object["BYMONTHDAY"] == .array([.int(-1)]), nextDay.month != ymd.month { return }
      guard let day = CalendarRecurrence.anchoredBymonthdayValue(ymd: date) else { return }
      pin("BYMONTHDAY", to: .int(day))
    }

    switch freq {
    case "MONTHLY":
      pinMonthDay()
    case "YEARLY":
      pin("BYMONTH", to: .int(Int64(ymd.month)))
      pinMonthDay()
    case "WEEKLY":
      let index = ((IsoDate.dayNumber(ymd) + 3) % 7 + 7) % 7
      pin("BYDAY", to: .string(weekdayCodes[index]))
    default:
      break
    }
    guard changed else { return nil }
    return try? canonicalizeJSON(.object(object))
  }
}
