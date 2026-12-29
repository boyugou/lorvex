import Foundation
import LorvexCore

extension MobileCaptureDraft {
  mutating func chooseList(id: String?, name: String, for line: LorvexCaptureParse?) {
    guard let line, line.listID != nil else {
      defaultListID = id ?? LorvexListNaming.inboxID
      return
    }
    corrections.chooseList(id: id, name: name, for: line)
  }

  mutating func chooseDay(_ date: Date?, for line: LorvexCaptureParse?, logicalDay: String) {
    guard line?.recurrence == nil, date != nil || line?.startMinutes == nil else { return }
    guard let line, line.plannedDayOffset != nil else {
      defaultPlannedDate = date
      return
    }
    corrections.chooseDay(date, for: line, logicalDay: logicalDay)
  }

  mutating func chooseDeadline(_ date: Date?, for line: LorvexCaptureParse?, logicalDay: String) {
    guard line?.recurrence == nil else { return }
    guard let line, line.dueDayOffset != nil else {
      defaultDueDate = date
      return
    }
    corrections.chooseDeadline(date, for: line, logicalDay: logicalDay)
  }

  /// Only a line without a day inherits the sheet's default. Clearing
  /// an explicit day suppresses the day supplied by the Today shortcut.
  func resolved(_ line: LorvexCaptureParse, logicalDay: String) -> LorvexCaptureParse {
    var result = corrections.resolved(line, logicalDay: logicalDay)
    if line.plannedDayOffset == nil, line.recurrence == nil, let defaultPlannedDate {
      result.plannedDayOffset = lorvexDayOffset(from: logicalDay, to: defaultPlannedDate)
    }
    if line.dueDayOffset == nil, line.recurrence == nil, let defaultDueDate {
      result.dueDayOffset = lorvexDayOffset(from: logicalDay, to: defaultDueDate)
    }
    return result
  }
}
