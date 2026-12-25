import Foundation
import LorvexCore
import Observation

/// Shared by the Quick Capture window and menu bar, each with its own draft.
///
/// The shortcut window closes after a successful write. In the menu bar
/// the confirmation clears in place, leaving the agenda and editor open.
@MainActor
@Observable
final class QuickCaptureModel {
  enum Surface {
    case window
    case menuBar
  }

  let surface: Surface

  enum Phase: Equatable {
    /// Typing, or ready to retry after a failure was edited away.
    case editing
    /// The task is written; the window shows the list it landed in.
    case captured(listName: String)
    /// The write failed. The line stays so the user can retry.
    case failed(message: String)
  }

  private let draft = InlineCaptureDraft()
  var unsent: [InlineCaptureDraft.Line] { draft.unsent }
  var keepsOriginalTitle: Bool {
    get { draft.keepsOriginalTitle }
    set {
      if draft.keepsOriginalTitle != newValue { clearFailure() }
      draft.keepsOriginalTitle = newValue
    }
  }

  var text: String {
    get { draft.title }
    set {
      guard draft.title != newValue else { return }
      draft.title = newValue
      continueEditing()
    }
  }

  func resume(_ line: InlineCaptureDraft.Line) {
    draft.resume(line)
    continueEditing()
    requestFocus()
  }

  private func continueEditing() {
    generation &+= 1
    if showsProgress { showsProgress = false }
    if phase != .editing { phase = .editing }
  }

  private(set) var phase = Phase.editing

  /// Bumped to ask the window's field for keyboard focus: at every
  /// presentation, and again once the window has become the key window (a
  /// request made while the window was still hidden may not take).
  private(set) var focusRequest = 0

  /// A write can replace only its own empty field with a receipt or retry.
  /// An edit, a second submission or a reopened panel retires that right.
  @ObservationIgnored private var generation = 0
  private(set) var showsProgress = false

  /// Asks the window to close once a capture's confirmation has been shown.
  var onFinish: (@MainActor () -> Void)?

  let store: AppStore
  private let confirmationHold: Duration

  init(store: AppStore, surface: Surface = .window, confirmationHold: Duration? = nil) {
    self.store = store
    self.surface = surface
    // The panel stays open, so leave time to read where an off-screen task went.
    self.confirmationHold = confirmationHold ?? (surface == .menuBar ? .seconds(4) : .milliseconds(800))
  }

  /// What the capture will create from the typed line, for the preview under
  /// the field.
  var corrections: MacCaptureChoices {
    get { draft.corrections }
    set {
      if draft.corrections != newValue { clearFailure() }
      draft.corrections = newValue
    }
  }

  private func clearFailure() {
    if case .failed = phase { continueEditing() }
  }

  func preview() -> LorvexCapturePreview { store.captureReading(text, corrections: corrections).preview }

  /// Starts a presentation. A line left half-typed when the window was
  /// dismissed is still there.
  func prepare() {
    focusRequest &+= 1
    continueEditing()
  }

  /// Asks the window's field for keyboard focus.
  func requestFocus() {
    focusRequest &+= 1
  }

  /// Escape: throws the draft away, since the user does not want the line, and
  /// asks the window to close.
  func cancel() {
    draft.title = ""
    continueEditing()
    onFinish?()
  }

  /// Take the line on the key event itself. Repeated Return sees an empty
  /// field, while a second line can join the store's serialized write queue.
  @discardableResult
  func submit() -> Task<Void, Never>? {
    guard let line = draft.takeForSubmission() else { return nil }
    continueEditing()
    let owner = generation
    return Task { await commit(line, owner: owner) }
  }

  private func commit(_ line: InlineCaptureDraft.Line, owner: Int) async {
    // Skip the spinner entirely for a fast save. The field stays editable.
    let progress = Task {
      try? await Task.sleep(for: .milliseconds(250))
      if !Task.isCancelled, owner == generation { showsProgress = true }
    }
    let result = await store.commitCapture(
      line.text, keepOriginalTitle: line.keepOriginal, corrections: line.corrections)
    progress.cancel()
    if owner == generation { showsProgress = false }
    switch result {
    case .success(let receipt):
      Task { await store.publishAfterTaskCreate() }
      guard owner == generation else { return }
      phase = .captured(listName: receipt.listName)
      try? await Task.sleep(for: confirmationHold)
      guard owner == generation else { return }
      if surface == .menuBar {
        phase = .editing
      } else if unsent.isEmpty {
        onFinish?()
      }
    case .failure(let error):
      draft.recover(line, restoringIfEmpty: owner == generation)
      if owner == generation {
        phase = .failed(message: store.userFacingMessage(for: error))
        await store.logUserFacingFailure(error)
      } else if surface == .menuBar {
        // The panel offers the failed line under Unsent drafts. Leave
        // the main window and the next line alone.
        await store.logUserFacingFailure(error)
      } else {
        // The panel may already be closed. Keep the failed line available
        // on its next visit as well as reporting the error.
        await store.presentUserFacingError(error)
      }
    case nil:
      draft.recover(line, restoringIfEmpty: owner == generation)
    }
  }
}
