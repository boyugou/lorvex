import Foundation
import Observation

/// The quick-add field for one destination, including lines whose writes
/// failed after the user started the next one or left the list.
@MainActor @Observable
final class InlineCaptureDraft {
  struct Line: Identifiable {
    let id = UUID()
    let text: String
    let keepOriginal: Bool
  }

  var title = "" {
    didSet { if title.isEmpty { keepsOriginalTitle = false } }
  }
  var keepsOriginalTitle = false
  private(set) var unsent: [Line] = []
  private var latestSubmission: UUID?

  /// Clear synchronously on Return. The write keeps this destination's
  /// draft alive even if the row is replaced while the database is busy.
  @discardableResult
  func submit(using create: @escaping @MainActor (String, Bool) async -> Bool) -> Task<Void, Never>? {
    guard let line = takeForSubmission() else { return nil }
    return Task {
      if !(await create(line.text, line.keepOriginal)) { recover(line) }
    }
  }

  func takeForSubmission() -> Line? {
    guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    let line = currentLine
    latestSubmission = line.id
    title = ""
    return line
  }

  func recover(_ line: Line) {
    if title.isEmpty, latestSubmission == line.id {
      edit(line)
    } else {
      unsent.append(line)
    }
  }

  func resume(_ line: Line) {
    guard let index = unsent.firstIndex(where: { $0.id == line.id }) else { return }
    if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      unsent.remove(at: index)
    } else {
      unsent[index] = currentLine
    }
    edit(line)
  }

  private var currentLine: Line { Line(text: title, keepOriginal: keepsOriginalTitle) }

  private func edit(_ line: Line) {
    title = line.text
    keepsOriginalTitle = line.keepOriginal
  }
}
