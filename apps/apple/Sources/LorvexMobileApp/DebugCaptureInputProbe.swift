#if DEBUG && os(iOS)
  import LorvexMobile
  import UIKit

  /// Times the normal capture presentation on a seeded QA store. UIKit's
  /// editing notification identifies the actual responder. Sending one character
  /// through that responder checks when the SwiftUI draft can accept input.
  @MainActor
  final class DebugCaptureInputProbe: NSObject {
    private weak var editor: (UIView & UIKeyInput)?
    private var editingBeganAt: CFTimeInterval?
    private var keyboardWillShowAt: CFTimeInterval?
    private var keyboardShownAt: CFTimeInterval?
    private var sheetInWindowAt: CFTimeInterval?
    private var presentationEndedAt: CFTimeInterval?
    private var observingPresentation = false

    @objc private func beganEditing(_ note: Notification) {
      guard let view = note.object as? (UIView & UIKeyInput), view.isFirstResponder else { return }
      editor = view
      editingBeganAt = CACurrentMediaTime()
    }

    @objc private func keyboardWillShow(_ note: Notification) {
      if keyboardWillShowAt == nil { keyboardWillShowAt = CACurrentMediaTime() }
    }

    @objc private func keyboardShown(_ note: Notification) {
      if keyboardShownAt == nil { keyboardShownAt = CACurrentMediaTime() }
    }

    /// Measure the system presentation against input on the same clock. A
    /// nonanimated presentation has no transition completion to report.
    private func observePresentation() {
      guard !observingPresentation else { return }
      guard let sheet = Self.rootController?.presentedViewController,
        sheet.viewIfLoaded?.window != nil
      else { return }
      if sheetInWindowAt == nil { sheetInWindowAt = CACurrentMediaTime() }
      if let transition = sheet.transitionCoordinator, transition.isAnimated {
        observingPresentation = transition.animate(alongsideTransition: nil) { [weak self] _ in
          self?.presentationEndedAt = CACurrentMediaTime()
        }
      }
    }

    private static var rootController: UIViewController? {
      UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        .filter { $0.activationState == .foregroundActive }
        .flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
    }

    /// A busy simulator can still be dismissing the previous sheet after
    /// the inter-round pause. A new request then reaches the outgoing editor.
    private static func waitForDismissal() async -> Bool {
      let deadline = CACurrentMediaTime() + 3
      repeat {
        if let rootController, rootController.presentedViewController == nil { return true }
        try? await Task.sleep(for: .milliseconds(25))
      } while CACurrentMediaTime() < deadline
      return false
    }

    static func run(store: MobileStore, frames: DebugFrameProbe) async {
      guard CommandLine.arguments.contains("-lorvexSeedSampleData"),
        !store.isPresentingCapture, store.captureDraft == MobileCaptureDraft()
      else { return }
      let output = URL.temporaryDirectory.appendingPathComponent("lorvex-capture-input.txt")
      var lines = ""
      for round in 1...5 {
        guard await waitForDismissal() else {
          NSLog("Capture probe stopped before round %d: a sheet is still presented", round)
          return
        }
        let sample = DebugCaptureInputProbe()
        let line = await sample.measure(store: store, frames: frames, round: round)
        lines += line + "\n"
        try? lines.write(to: output, atomically: true, encoding: .utf8)
        store.isPresentingCapture = false
        try? await Task.sleep(for: .milliseconds(800))
        store.captureDraft = MobileCaptureDraft()
      }
    }

    private func measure(store: MobileStore, frames: DebugFrameProbe, round: Int) async -> String {
      let center = NotificationCenter.default
      for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
        center.addObserver(self, selector: #selector(beganEditing), name: name, object: nil)
      }
      center.addObserver(
        self, selector: #selector(keyboardWillShow), name: UIResponder.keyboardWillShowNotification, object: nil)
      center.addObserver(
        self, selector: #selector(keyboardShown), name: UIResponder.keyboardDidShowNotification, object: nil)
      defer { center.removeObserver(self) }

      let start = CACurrentMediaTime()
      frames.beginOpening(at: start)
      store.isPresentingCapture = true
      var sent = false
      var acceptedAt: CFTimeInterval?
      // Sample on the main actor, just as a key event must wait for it. Stop
      // polling once the draft has the character. Leave time for the software
      // keyboard's separate did-show notification (absent with some keyboards).
      while CACurrentMediaTime() - start < 2 {
        observePresentation()
        if !sent, let editor, editor.window != nil, editor.isFirstResponder {
          sent = true
          editor.insertText("x")
        }
        if store.captureDraft.title == "x" {
          acceptedAt = CACurrentMediaTime()
          break
        }
        try? await Task.sleep(for: .milliseconds(5))
      }
      // Use the same window after each request, even if typing starts earlier.
      let remaining = 1.5 - (CACurrentMediaTime() - start)
      if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
      let opening = frames.finishOpening()

      func milliseconds(_ instant: CFTimeInterval?) -> String {
        instant.map { String(Int((($0 - start) * 1000).rounded())) } ?? "missing"
      }
      return [
        "round=\(round)", "input_ms=\(milliseconds(acceptedAt))",
        "editing_ms=\(milliseconds(editingBeganAt))", "keyboard_will_show_ms=\(milliseconds(keyboardWillShowAt))",
        "keyboard_shown_ms=\(milliseconds(keyboardShownAt))",
        "sheet_in_window_ms=\(milliseconds(sheetInWindowAt))",
        "presentation_end_ms=\(milliseconds(presentationEndedAt))",
        opening,
      ].joined(separator: "|")
    }
  }
#endif
