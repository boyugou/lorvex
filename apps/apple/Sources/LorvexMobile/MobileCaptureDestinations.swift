import Foundation
import LorvexCore

/// An edit belongs to one recognized field. Keep defaults separate so
/// switching to literal text or pasting several lines restores their scope.
struct MobileCaptureCorrections: Equatable, Sendable {
  struct Day: Equatable, Sendable {
    let phrase: String
    let date: Date?
  }
  struct ListChoice: Equatable, Sendable {
    let originalID: String
    let id: String
    let name: String
  }
  var day: Day?
  var list: ListChoice?

  mutating func retainMatches(in line: LorvexCaptureParse?) {
    if day?.phrase != line?.editableDayPhrase { day = nil }
    if list?.originalID != line?.listID { list = nil }
  }
}

extension LorvexCaptureParse {
  fileprivate var editableDayPhrase: String? {
    guard recurrence == nil, plannedDayOffset != nil else { return nil }
    // Some languages express the following midnight with the clock alone.
    return phrases.first { $0.kind == .when }?.text ?? phrases.first { $0.kind == .time }?.text
  }
}

extension MobileCaptureDraft {
  mutating func chooseList(id: String?, name: String, for line: LorvexCaptureParse?) {
    guard let original = line?.listID else {
      defaultListID = id
      return
    }
    let chosen = id ?? LorvexListNaming.inboxID
    corrections.list = chosen == original ? nil : .init(originalID: original, id: chosen, name: name)
  }

  mutating func chooseDay(_ date: Date?, for line: LorvexCaptureParse?, logicalDay: String) {
    guard line?.recurrence == nil, date != nil || line?.startMinutes == nil else { return }
    guard let phrase = line?.editableDayPhrase else {
      defaultPlannedDate = date
      return
    }
    let offset = date.flatMap { lorvexDayOffset(from: logicalDay, to: $0) }
    corrections.day = offset == line?.plannedDayOffset ? nil : .init(phrase: phrase, date: date)
  }

  /// Resolve once for both the sheet and the write. An explicit "No Date"
  /// also suppresses the day supplied by the Today shortcut.
  func resolved(_ line: LorvexCaptureParse, logicalDay: String) -> LorvexCaptureParse {
    var result = line
    if let list = corrections.list, list.originalID == line.listID {
      result.listID = list.id
      result.listName = list.name
    }
    if let day = corrections.day, day.phrase == line.editableDayPhrase,
      day.date != nil || line.startMinutes == nil {
      result.plannedDayOffset = day.date.flatMap { lorvexDayOffset(from: logicalDay, to: $0) }
    } else if line.plannedDayOffset == nil, line.recurrence == nil, let defaultPlannedDate {
      result.plannedDayOffset = lorvexDayOffset(from: logicalDay, to: defaultPlannedDate)
    }
    return result
  }
}
