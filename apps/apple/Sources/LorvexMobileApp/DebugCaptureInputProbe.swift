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

    static func run(store: MobileStore) async {
      guard CommandLine.arguments.contains("-lorvexSeedSampleData"),
        !store.isPresentingCapture, store.captureDraft == MobileCaptureDraft()
      else { return }
      let output = URL.temporaryDirectory.appendingPathComponent("lorvex-capture-input.txt")
      var lines = ""
      for round in 1...5 {
        let sample = DebugCaptureInputProbe()
        let line = await sample.measure(store: store, round: round)
        lines += line + "\n"
        try? lines.write(to: output, atomically: true, encoding: .utf8)
        store.isPresentingCapture = false
        try? await Task.sleep(for: .milliseconds(800))
        store.captureDraft = MobileCaptureDraft()
      }
    }

    private func measure(store: MobileStore, round: Int) async -> String {
      let center = NotificationCenter.default
      for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
        center.addObserver(self, selector: #selector(beganEditing), name: name, object: nil)
      }
      center.addObserver(self, selector: #selector(keyboardWillShow), name: UIResponder.keyboardWillShowNotification, object: nil)
      center.addObserver(self, selector: #selector(keyboardShown), name: UIResponder.keyboardDidShowNotification, object: nil)
      defer { center.removeObserver(self) }

      let start = CACurrentMediaTime()
      store.isPresentingCapture = true
      var sent = false
      var acceptedAt: CFTimeInterval?
      // Sample on the main actor, just as a key event must wait for it. Stop
      // polling once the draft has the character. Leave time for the software
      // keyboard's separate did-show notification (absent with some keyboards).
      while CACurrentMediaTime() - start < 2 {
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
      try? await Task.sleep(for: .milliseconds(800))

      func milliseconds(_ instant: CFTimeInterval?) -> String {
        instant.map { String(Int((($0 - start) * 1000).rounded())) } ?? "missing"
      }
      return [
        "round=\(round)", "input_ms=\(milliseconds(acceptedAt))",
        "editing_ms=\(milliseconds(editingBeganAt))", "keyboard_will_show_ms=\(milliseconds(keyboardWillShowAt))",
        "keyboard_shown_ms=\(milliseconds(keyboardShownAt))",
      ].joined(separator: "|")
    }
  }
#endif
