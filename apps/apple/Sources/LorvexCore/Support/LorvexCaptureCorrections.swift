import Foundation

/// A correction belongs to the phrase that produced the field, independent
/// of the sheet's defaults and of the draft currently being submitted.
public struct LorvexCaptureCorrections: Equatable, Sendable {
  public struct Day: Equatable, Sendable {
    fileprivate let phrase: String
    fileprivate let date: Date?
  }
  private struct ListChoice: Equatable, Sendable {
    let originalID: String
    let id: String
    let name: String
  }
  public private(set) var day: Day?
  private var list: ListChoice?
  private var deadline: Day?

  public init() {}

  public mutating func retainMatches(in line: LorvexCaptureParse?) {
    if day?.phrase != line?.editableDayPhrase { day = nil }
    if deadline?.phrase != line?.editableDeadlinePhrase { deadline = nil }
    if list?.originalID != line?.listID { list = nil }
  }

  public mutating func chooseList(id: String?, name: String, for line: LorvexCaptureParse) {
    guard let original = line.listID else { return }
    let chosen = id ?? LorvexListNaming.inboxID
    list = chosen == original ? nil : .init(originalID: original, id: chosen, name: name)
  }

  /// Dates are UTC storage days. Choosing the parser's value restores
  /// relative meaning (for instance, "tomorrow" across midnight).
  public mutating func chooseDay(_ date: Date?, for line: LorvexCaptureParse, logicalDay: String) {
    guard let phrase = line.editableDayPhrase, date != nil || line.startMinutes == nil else { return }
    let offset = date.flatMap { lorvexDayOffset(from: logicalDay, to: $0) }
    day = offset == line.resolvedPlannedDayOffset ? nil : .init(phrase: phrase, date: date)
  }

  public mutating func chooseDeadline(_ date: Date?, for line: LorvexCaptureParse, logicalDay: String) {
    guard let phrase = line.editableDeadlinePhrase else { return }
    let offset = date.flatMap { lorvexDayOffset(from: logicalDay, to: $0) }
    deadline = offset == line.dueDayOffset ? nil : .init(phrase: phrase, date: date)
  }

  public func resolved(_ line: LorvexCaptureParse, logicalDay: String) -> LorvexCaptureParse {
    var result = line
    if let list, list.originalID == line.listID {
      result.listID = list.id
      result.listName = list.name
    }
    if let day, day.phrase == line.editableDayPhrase, day.date != nil || line.startMinutes == nil {
      result.plannedDayOffset = day.date.flatMap { lorvexDayOffset(from: logicalDay, to: $0) }
    }
    if let deadline, deadline.phrase == line.editableDeadlinePhrase {
      result.dueDayOffset = deadline.date.flatMap { lorvexDayOffset(from: logicalDay, to: $0) }
    }
    return result
  }
}

extension LorvexCaptureParse {
  /// A range is one phrase of kind .when. Its two ends can still be
  /// corrected independently. A repeating series owns its first due date.
  fileprivate var editableDeadlinePhrase: String? {
    guard recurrence == nil, dueDayOffset != nil else { return nil }
    return phrases.first { $0.kind == .due }?.text ?? phrases.first { $0.kind == .when }?.text
  }

  /// A bare clock carries an implicit plan, but a recurring clock belongs
  /// to the schedule. A deadline on its own is never a plan.
  fileprivate var editableDayPhrase: String? {
    guard recurrence == nil, resolvedPlannedDayOffset != nil else { return nil }
    return phrases.first { $0.kind == .when }?.text ?? phrases.first { $0.kind == .time }?.text
  }
}
