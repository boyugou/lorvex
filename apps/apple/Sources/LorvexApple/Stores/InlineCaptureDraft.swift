import Foundation
import LorvexCore
import Observation

/// The quick-add field for one destination, including lines whose writes
/// failed after the user started the next one or left the list.
@MainActor @Observable
final class InlineCaptureDraft {
  struct Line: Identifiable {
    let id = UUID()
    let text: String
    let keepOriginal: Bool
    let corrections: MacCaptureChoices
  }

  struct Receipt {
    let task: LorvexTask
    let listName: String?
  }

  let destination: InlineCaptureDestination

  init(destination: InlineCaptureDestination = .inbox) {
    self.destination = destination
  }

  var corrections = MacCaptureChoices()
  var title = "" {
    didSet {
      if title.trimmedNilIfEmpty == nil {
        keepsOriginalTitle = false
        corrections = .init()
      }
      if oldValue != title { dismissReceipt() }
    }
  }
  private(set) var receipt: Receipt?
  @ObservationIgnored private var receiptID: UUID?
  @ObservationIgnored var receiptLifetime: Duration? = .seconds(7)

  /// Each draft has one confirmation slot. Editing or submitting again
  /// retires an earlier write even while it is still waiting on the database.
  func beginCapture() -> UUID {
    let id = UUID()
    receiptID = id
    receipt = nil
    return id
  }

  func confirm(_ task: LorvexTask, listName: String?, for id: UUID) {
    guard id == receiptID, title.isEmpty else { return }
    receipt = Receipt(task: task, listName: listName)
    // Expire even when the user has navigated away from this list.
    guard let receiptLifetime else { return }
    Task { [weak self] in
      try? await Task.sleep(for: receiptLifetime)
      self?.expireReceipt(id)
    }
  }

  func expireReceipt(_ id: UUID) {
    if receiptID == id { dismissReceipt() }
  }

  func dismissReceipt() {
    receiptID = nil
    if receipt != nil { receipt = nil }
  }

  var keepsOriginalTitle = false
  private(set) var unsent: [Line] = []
  private var latestSubmission: UUID?

  var canTryExample: Bool {
    title.isEmpty && unsent.isEmpty && latestSubmission == nil && receipt == nil
  }

  /// Clear synchronously on Return. The write keeps this destination's
  /// draft alive even if the row is replaced while the database is busy.
  @discardableResult
  func submit(using create: @escaping @MainActor (Line) async -> Bool) -> Task<Void, Never>? {
    guard let line = takeForSubmission() else { return nil }
    return Task {
      if !(await create(line)) { recover(line) }
    }
  }

  func takeForSubmission() -> Line? {
    guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    let line = currentLine
    latestSubmission = line.id
    title = ""
    return line
  }

  func recover(_ line: Line, restoringIfEmpty: Bool = true) {
    if restoringIfEmpty, title.isEmpty, latestSubmission == line.id {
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

  private var currentLine: Line {
    Line(text: title, keepOriginal: keepsOriginalTitle, corrections: corrections)
  }

  private func edit(_ line: Line) {
    title = line.text
    keepsOriginalTitle = line.keepOriginal
    corrections = line.corrections
  }
}
