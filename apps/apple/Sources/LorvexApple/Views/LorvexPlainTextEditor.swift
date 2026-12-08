import AppKit
import LorvexCore
import SwiftUI

/// The app's standard multi-line plain-text editor.
///
/// Wraps `NSTextView` directly instead of SwiftUI's `TextEditor` / a
/// `TextField(axis: .vertical)`. Those have intermittent macOS bugs where an
/// edit (notably deleting to empty) is not committed to the binding and the
/// field reverts to a stale value on focus change, and where a computed binding
/// causes the caret to jump. The AppKit text view publishes committed edits,
/// including clearing the field, and keeps input-method marked text local until
/// composition ends. The scroll bar is suppressed; scrolling still works.
///
/// By default the editor takes the height its container gives it, at least
/// `minHeight`, and scrolls text that does not fit. With `growsWithContent` it
/// is as tall as its text (between `minHeight` and `maxHeight`), for an editor
/// inside a page that scrolls: all of the text shows, and nothing hides below
/// an edge that has no scroll bar to say so.
struct LorvexPlainTextEditor: View {
  @Binding var text: String
  var placeholder: String = ""
  var minHeight: CGFloat = 80
  var maxHeight: CGFloat?
  var fontSize: CGFloat = 13
  var growsWithContent = false
  var focusAtEndOnMount = false
  var onFocusChange: @MainActor @Sendable (Bool) -> Void = { _ in }

  /// The height the text takes at the editor's width, as the text view last
  /// laid it out; zero until its first layout.
  @State private var contentHeight: CGFloat = 0

  var body: some View {
    ZStack(alignment: .topLeading) {
      editor
      if text.isEmpty && !placeholder.isEmpty {
        Text(placeholder)
          // Match the underlying NSTextView so typing never changes the font size.
          .font(.system(size: fontSize))  // lorvex-design-token: allow
          .foregroundStyle(LorvexDesign.Palette.placeholderText)
          .padding(.top, LorvexDesign.Spacing.hairline)
          .allowsHitTesting(false)
          // The text view carries the placeholder as its accessibility
          // placeholder value; this copy would be a stop of its own.
          .accessibilityHidden(true)
      }
    }
  }

  @ViewBuilder
  private var editor: some View {
    if growsWithContent {
      PlainTextNSEditor(
        text: $text, placeholder: placeholder, fontSize: fontSize,
        focusAtEndOnMount: focusAtEndOnMount, onFocusChange: onFocusChange,
        onContentHeightChange: { contentHeight = $0 }
      )
      .frame(
        height: Self.fittedHeight(
          contentHeight: contentHeight, minHeight: minHeight, maxHeight: maxHeight))
    } else {
      PlainTextNSEditor(
        text: $text, placeholder: placeholder, fontSize: fontSize,
        focusAtEndOnMount: focusAtEndOnMount, onFocusChange: onFocusChange,
        onContentHeightChange: nil
      )
      .frame(minHeight: minHeight, maxHeight: maxHeight)
    }
  }

  /// A growing editor's height: its text's height, no less than `minHeight`
  /// and no more than `maxHeight` when one is set.
  static func fittedHeight(
    contentHeight: CGFloat, minHeight: CGFloat, maxHeight: CGFloat?
  ) -> CGFloat {
    max(minHeight, min(contentHeight, maxHeight ?? .greatestFiniteMagnitude))
  }
}

/// The height `textView`'s text takes at its current width, insets included,
/// from the layout the text view itself made; zero while it has no width.
@MainActor
func plainTextEditorContentHeight(of textView: NSTextView) -> CGFloat {
  guard textView.bounds.width > 0 else { return 0 }
  let insets = textView.textContainerInset.height * 2
  if let layout = textView.textLayoutManager {
    layout.ensureLayout(for: layout.documentRange)
    return ceil(layout.usageBoundsForTextContainer.height) + insets
  }
  guard let layout = textView.layoutManager, let container = textView.textContainer else {
    return 0
  }
  layout.ensureLayout(for: container)
  return ceil(layout.usedRect(for: container).height) + insets
}

/// A scroll view that hands a scroll gesture to the view behind it while its
/// own document fits, so an editor inside a scrolling page never holds the
/// page still under the pointer.
private final class PlainTextScrollView: NSScrollView {
  override func scrollWheel(with event: NSEvent) {
    let documentHeight = documentView?.frame.height ?? 0
    if documentHeight <= contentSize.height + 0.5 {
      nextResponder?.scrollWheel(with: event)
    } else {
      super.scrollWheel(with: event)
    }
  }
}

/// AppKit's editing notifications start with a text change. A caret already
/// owns keyboard navigation before the first character is entered.
private final class PlainTextView: NSTextView {
  var onFocusChange: (@MainActor @Sendable (Bool) -> Void)?
  var onCompositionEnd: (@MainActor (PlainTextView, String) -> Void)?
  private(set) var compositionStart: String?
  private var inputDepth = 0

  var focusAtEndOnMount = false

  override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
    if !hasMarkedText(), compositionStart == nil {
      compositionStart = self.string
    }
    inputDepth += 1
    defer { endInput() }
    super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
  }

  override func insertText(_ insertString: Any, replacementRange: NSRange) {
    inputDepth += 1
    defer { endInput() }
    super.insertText(insertString, replacementRange: replacementRange)
  }

  override func unmarkText() {
    inputDepth += 1
    defer { endInput() }
    super.unmarkText()
  }

  private func endInput() {
    inputDepth -= 1
    finishCompositionIfNeeded()
  }

  private func finishCompositionIfNeeded() {
    // AppKit nests these methods (unmark can remove and reinsert the marked
    // range). Publish only after the outer input operation has settled.
    guard inputDepth == 0, !hasMarkedText(), let original = compositionStart else { return }
    compositionStart = nil
    onCompositionEnd?(self, original)
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard focusAtEndOnMount, let window else { return }
    focusAtEndOnMount = false
    if window.makeFirstResponder(self) {
      setSelectedRange(NSRange(location: string.utf16.count, length: 0))
      scrollRangeToVisible(selectedRange())
    }
  }

  override func becomeFirstResponder() -> Bool {
    let accepted = super.becomeFirstResponder()
    if accepted { reportFocus(true) }
    return accepted
  }

  override func resignFirstResponder() -> Bool {
    let accepted = super.resignFirstResponder()
    if accepted {
      finishCompositionIfNeeded()
      reportFocus(false)
    }
    return accepted
  }

  private func reportFocus(_ focused: Bool) {
    // AppKit can transfer focus during a SwiftUI update.
    guard let onFocusChange else { return }
    Task { @MainActor in onFocusChange(focused) }
  }
}

private struct PlainTextNSEditor: NSViewRepresentable {
  @Binding var text: String
  var placeholder: String
  var fontSize: CGFloat
  var focusAtEndOnMount: Bool
  var onFocusChange: @MainActor @Sendable (Bool) -> Void
  /// Receives the text's height whenever its layout changes it; nil for an
  /// editor that does not grow.
  var onContentHeightChange: (@MainActor (CGFloat) -> Void)?

  func makeCoordinator() -> Coordinator {
    Coordinator(
      text: $text, onContentHeightChange: onContentHeightChange)
  }

  func makeNSView(context: Context) -> NSScrollView {
    let textView = PlainTextView()
    textView.onFocusChange = onFocusChange
    textView.onCompositionEnd = { [weak coordinator = context.coordinator] view, original in
      coordinator?.finishComposition(in: view, startedFrom: original)
    }
    textView.focusAtEndOnMount = focusAtEndOnMount
    textView.delegate = context.coordinator
    textView.isRichText = false
    textView.allowsUndo = true
    textView.drawsBackground = false
    textView.font = .systemFont(ofSize: fontSize)
    textView.textContainerInset = NSSize(width: 0, height: 2)
    textView.isVerticallyResizable = true
    textView.isHorizontallyResizable = false
    textView.autoresizingMask = [.width]
    textView.textContainer?.widthTracksTextView = true
    // Plain prose: don't let smart quotes / dashes rewrite what the user typed.
    textView.isAutomaticQuoteSubstitutionEnabled = false
    textView.isAutomaticDashSubstitutionEnabled = false
    textView.string = text
    textView.setAccessibilityPlaceholderValue(placeholder)

    let scroll = PlainTextScrollView()
    scroll.documentView = textView
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = false
    scroll.hasHorizontalScroller = false
    if onContentHeightChange != nil {
      // A change of width rewraps the text, which changes its height.
      textView.postsFrameChangedNotifications = true
      context.coordinator.observeFrame(of: textView)
    }
    return scroll
  }

  func updateNSView(_ scroll: NSScrollView, context: Context) {
    guard let textView = scroll.documentView as? PlainTextView else { return }
    context.coordinator.text = $text
    textView.onFocusChange = onFocusChange
    if textView.accessibilityPlaceholderValue() != placeholder {
      textView.setAccessibilityPlaceholderValue(placeholder)
    }
    // Marked text belongs to the input method, not the committed Binding.
    // Autosave/peer refreshes must not replace it or end the composition.
    if !textView.hasMarkedText(), textView.compositionStart == nil, textView.string != text {
      textView.string = text
    }
    if textView.font?.pointSize != fontSize {
      textView.font = .systemFont(ofSize: fontSize)
    }
    context.coordinator.onContentHeightChange = onContentHeightChange
    context.coordinator.reportContentHeight(of: textView)
  }

  final class Coordinator: NSObject, NSTextViewDelegate {
    var text: Binding<String>
    var onContentHeightChange: (@MainActor (CGFloat) -> Void)?
    private var reportedContentHeight: CGFloat = -1

    init(
      text: Binding<String>,
      onContentHeightChange: (@MainActor (CGFloat) -> Void)?
    ) {
      self.text = text
      self.onContentHeightChange = onContentHeightChange
    }

    /// Watches `textView`'s frame. The center drops a selector observer when
    /// it is deallocated, so nothing has to remove this one.
    func observeFrame(of textView: NSTextView) {
      NotificationCenter.default.addObserver(
        self, selector: #selector(textViewFrameDidChange(_:)),
        name: NSView.frameDidChangeNotification, object: textView)
    }

    @objc @MainActor
    private func textViewFrameDidChange(_ notification: Notification) {
      guard let textView = notification.object as? NSTextView else { return }
      reportContentHeight(of: textView)
    }

    /// Hands a changed text height to the editor. The hand-off waits a turn:
    /// this runs inside a view update or a layout pass, where SwiftUI state
    /// cannot change.
    @MainActor
    func reportContentHeight(of textView: NSTextView) {
      guard let onContentHeightChange else { return }
      let height = plainTextEditorContentHeight(of: textView)
      guard height > 0, abs(height - reportedContentHeight) > 0.5 else { return }
      reportedContentHeight = height
      Task { @MainActor in onContentHeightChange(height) }
    }

    func textDidChange(_ notification: Notification) {
      guard let textView = notification.object as? NSTextView else { return }
      // Some input methods send change notifications before committing.
      // The outer input operation publishes its settled text instead.
      if !textView.hasMarkedText(), (textView as? PlainTextView)?.compositionStart == nil {
        text.wrappedValue = textView.string
      }
      MainActor.assumeIsolated { reportContentHeight(of: textView) }
    }

    @MainActor
    func finishComposition(in textView: NSTextView, startedFrom original: String) {
      if textView.string == original {
        // Cancellation/no net edit: adopt a refresh deferred during composition.
        if textView.string != text.wrappedValue { textView.string = text.wrappedValue }
      } else {
        // A committed local edit owns this field, as ordinary typing does.
        text.wrappedValue = textView.string
      }
      reportContentHeight(of: textView)
    }
  }
}
