import Foundation
import LorvexCore

/// A manual plan, deadline or list fills a gap in this draft. An explicit phrase
/// temporarily takes precedence and can itself be corrected. Deleting the
/// phrase reveals the user's choice again, including clearing Today's date.
struct MacCaptureChoices: Equatable {
  private enum Plan: Equatable {
    case inherit, undated, date(Date)
  }
  private struct Filing: Equatable {
    let id: String
    let name: String
  }
  private var plan: Plan = .inherit
  private var deadline: Date?
  private var filing: Filing?
  private var edits = LorvexCaptureCorrections()

  mutating func retainMatches(in line: LorvexCaptureParse) {
    edits.retainMatches(in: line)
  }

  mutating func chooseDay(_ date: Date?, for line: LorvexCaptureParse, logicalDay: String) {
    guard line.recurrence == nil, date != nil || line.startMinutes == nil else { return }
    if line.plannedDayOffset != nil {
      edits.chooseDay(date, for: line, logicalDay: logicalDay)
    } else {
      plan = date.map(Plan.date) ?? .undated
    }
  }

  mutating func chooseDeadline(_ date: Date?, for line: LorvexCaptureParse, logicalDay: String) {
    guard line.recurrence == nil else { return }
    if line.dueDayOffset != nil {
      edits.chooseDeadline(date, for: line, logicalDay: logicalDay)
    } else {
      deadline = date
    }
  }

  mutating func chooseList(id: String?, name: String, for line: LorvexCaptureParse) {
    if line.listID != nil {
      edits.chooseList(id: id, name: name, for: line)
    } else {
      filing = Filing(id: id ?? LorvexListNaming.inboxID, name: name)
    }
  }

  func resolved(
    _ line: LorvexCaptureParse, logicalDay: String, destination: InlineCaptureDestination
  ) -> LorvexCaptureParse {
    var result = edits.resolved(line, logicalDay: logicalDay)
    if line.listID == nil {
      if let filing {
        result.listID = filing.id
        result.listName = filing.name
      } else if case .list(let id) = destination {
        result.listID = id
      }
    }
    if line.plannedDayOffset == nil, line.recurrence == nil {
      switch plan {
      case .inherit:
        if destination == .today { result.plannedDayOffset = 0 }
      case .undated: break
      case .date(let date): result.plannedDayOffset = lorvexDayOffset(from: logicalDay, to: date)
      }
    }
    if line.dueDayOffset == nil, line.recurrence == nil, let deadline {
      result.dueDayOffset = lorvexDayOffset(from: logicalDay, to: deadline)
    }
    return result
  }
}
