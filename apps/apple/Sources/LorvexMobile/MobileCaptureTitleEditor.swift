#if os(iOS)
  import SwiftUI
  import UIKit

  /// The multiline title owns its responder, so the keyboard and the sheet
  /// can appear together. Return and paste both allow multiple lines.
  struct MobileCaptureTitleEditor: UIViewRepresentable {
    @Binding var text: String
    let accessibilityLabel: String
    @Environment(\.isEnabled) private var isEnabled

    init(text: Binding<String>, accessibilityLabel: String) {
      _text = text
      self.accessibilityLabel = accessibilityLabel
    }

    final class TitleView: UITextView {
      private var focusRequest: Task<Void, Never>?
      private var requestedFocus = false

      // UIKit can resign OR restore the first responder when interaction changes.
      // Either can re-enter SwiftUI's responder graph inside updateUIView. Apply
      // only the latest value on the next main-actor turn, also after a failed save.
      var inputEnabled = true {
        didSet {
          guard oldValue != inputEnabled else { return }
          Task { @MainActor [weak self] in
            guard let self, self.isUserInteractionEnabled != self.inputEnabled else { return }
            self.isUserInteractionEnabled = self.inputEnabled
          }
        }
      }

      override func didMoveToWindow() {
        super.didMoveToWindow()
        focusRequest?.cancel()
        focusRequest = nil
        if window != nil { setNeedsLayout() }
      }

      override func layoutSubviews() {
        super.layoutSubviews()
        guard window != nil, bounds.width > 0, bounds.height > 0, !requestedFocus, focusRequest == nil else { return }
        // Start on the next main-actor turn, after the title has its real
        // size, while the sheet is still animating onto the screen.
        focusRequest = Task { @MainActor [weak self] in
          guard let self, !Task.isCancelled else { return }
          self.focusRequest = nil
          guard self.window != nil, self.isEditable, self.inputEnabled, !self.requestedFocus else { return }
          self.requestedFocus = self.becomeFirstResponder()
        }
      }

      /// Preserve an explicit move to Notes while the sheet is appearing.
      @objc func editorBegan(_ notification: Notification) {
        guard let editor = notification.object as? UIView, let window, editor.window === window else { return }
        requestedFocus = true
        focusRequest?.cancel()
      }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
      var text: Binding<String>

      init(text: Binding<String>) { self.text = text }

      func textViewDidChange(_ view: UITextView) {
        text.wrappedValue = view.text
        view.invalidateIntrinsicContentSize()
      }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeUIView(context: Context) -> TitleView {
      let view = TitleView()
      view.textContainerInset = .zero
      view.textContainer.lineFragmentPadding = 0
      view.font = .preferredFont(forTextStyle: .title3)
      view.adjustsFontForContentSizeCategory = true
      view.returnKeyType = .default
      view.backgroundColor = .clear
      view.textColor = .label
      view.accessibilityIdentifier = "mobileCapture.title"
      view.delegate = context.coordinator
      for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
        NotificationCenter.default.addObserver(
          view, selector: #selector(TitleView.editorBegan(_:)), name: name, object: nil)
      }
      return view
    }

    func updateUIView(_ view: TitleView, context: Context) {
      context.coordinator.text = $text
      // The active editor owns the sentence, including marked text. A delayed
      // preview update can still carry just the first letter after the delegate
      // has returned. List and day corrections never rewrite the sentence.
      if !view.isFirstResponder, view.markedTextRange == nil, view.text != text { view.text = text }
      view.accessibilityLabel = accessibilityLabel
      view.inputEnabled = isEnabled
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: TitleView, context: Context) -> CGSize? {
      guard let width = proposal.width, let font = view.font else { return nil }
      let naturalHeight = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
      return CGSize(width: width, height: min(max(naturalHeight, ceil(font.lineHeight)), ceil(4 * font.lineHeight)))
    }
  }
#endif
