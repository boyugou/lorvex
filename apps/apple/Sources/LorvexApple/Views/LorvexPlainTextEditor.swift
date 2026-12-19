import AppKit
import LorvexCore
import SwiftUI

/// The app's standard multi-line plain-text editor.
///
/// Wraps `NSTextView` directly instead of SwiftUI's `TextEditor` / a
/// `TextField(axis: .vertical)`. Those have intermittent macOS bugs where an
/// edit (notably deleting to empty) is not committed to the binding and the
/// field reverts to a stale value on focus change, and where a computed binding
/// causes the caret to jump. The scroll bar is suppressed; scrolling still
/// works.
///
/// One editor edits one document, named by `documentID`. A different
/// `documentID` builds a new editor on the new text, so nothing of the previous
/// document reaches the next one: not text an input method had not committed,
/// and not the undo history, even when both documents hold the same text.
///
/// The editor writes `text` whenever the user's text settles: after typing,
/// deleting, clearing, undo, and redo. Text an input method has not committed
/// yet (the marked text of a Chinese, Japanese, or Korean composition, or of a
/// dead key) stays in the text view and out of `text` until it is committed,
/// and the placeholder hides while it shows.
///
/// The editor replaces what it shows only when `text` changes to a value the
/// editor did not write, which is an edit to the document made elsewhere. That
/// ends a composition in progress and empties the undo history, whose steps
/// describe the replaced text. A refresh that leaves `text` as it was changes
/// nothing in the view, so the composition, the caret, and the selection
/// survive it.
///
/// Before it writes, the editor reads `text` and writes only when `text` still
/// holds the value the editor last wrote or showed; otherwise the next refresh
/// shows the newer value. A binding that reads one of several documents must
/// make the same check when it is written: text meant for a document it no
/// longer holds is refused, and the editor keeps the text and offers it again
/// with its next change.
///
/// Undo and redo belong to the editor: they step through the typing in this
/// editor and nothing else in its window.
///
/// By default the editor takes the height its container gives it, at least
/// `minHeight`, and scrolls text that does not fit. With `growsWithContent` it
/// is as tall as its text (between `minHeight` and `maxHeight`), for an editor
/// inside a page that scrolls: all of the text shows, and nothing hides below
/// an edge that has no scroll bar to say so.
struct LorvexPlainTextEditor: View {
  @Binding var text: String
  /// Names the document `text` belongs to: a task's notes, one memory entry.
  var documentID: AnyHashable
  var placeholder: String = ""
  var minHeight: CGFloat = 80
  var maxHeight: CGFloat?
  var fontSize: CGFloat = 13
  var growsWithContent = false
  var linksWebAddresses = false
  var focusAtEndOnMount = false
  var onFocusChange: @MainActor @Sendable (Bool) -> Void = { _ in }

  var body: some View {
    PlainTextEditorBody(
      text: $text, placeholder: placeholder, minHeight: minHeight, maxHeight: maxHeight,
      fontSize: fontSize, growsWithContent: growsWithContent, linksWebAddresses: linksWebAddresses,
      focusAtEndOnMount: focusAtEndOnMount, onFocusChange: onFocusChange
    )
    .id(documentID)
    // No transition: the next document's text shows at once instead of fading
    // in over the previous document's.
    .transition(.identity)
  }

  /// A growing editor's height: its text's height, no less than `minHeight`
  /// and no more than `maxHeight` when one is set.
  static func fittedHeight(
    contentHeight: CGFloat, minHeight: CGFloat, maxHeight: CGFloat?
  ) -> CGFloat {
    max(minHeight, min(contentHeight, maxHeight ?? .greatestFiniteMagnitude))
  }
}

/// One document's editor: the text view under its placeholder, with the state
/// that lasts as long as the document stays the same.
private struct PlainTextEditorBody: View {
  @Binding var text: String
  var placeholder: String
  var minHeight: CGFloat
  var maxHeight: CGFloat?
  var fontSize: CGFloat
  var growsWithContent: Bool
  var linksWebAddresses: Bool
  var focusAtEndOnMount: Bool
  var onFocusChange: @MainActor @Sendable (Bool) -> Void

  /// The height the text takes at the editor's width, as the text view last
  /// laid it out; zero until its first layout.
  @State private var contentHeight: CGFloat = 0
  /// True while the text view shows text an input method has not committed,
  /// which `text` does not hold.
  @State private var hasMarkedText = false

  var body: some View {
    ZStack(alignment: .topLeading) {
      editor
      if text.isEmpty && !hasMarkedText && !placeholder.isEmpty {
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
        linksWebAddresses: linksWebAddresses, focusAtEndOnMount: focusAtEndOnMount,
        onFocusChange: onFocusChange,
        onMarkedTextChange: { hasMarkedText = $0 },
        onContentHeightChange: { contentHeight = $0 }
      )
      .frame(
        height: LorvexPlainTextEditor.fittedHeight(
          contentHeight: contentHeight, minHeight: minHeight, maxHeight: maxHeight))
    } else {
      PlainTextNSEditor(
        text: $text, placeholder: placeholder, fontSize: fontSize,
        linksWebAddresses: linksWebAddresses, focusAtEndOnMount: focusAtEndOnMount,
        onFocusChange: onFocusChange,
        onMarkedTextChange: { hasMarkedText = $0 },
        onContentHeightChange: nil
      )
      .frame(minHeight: minHeight, maxHeight: maxHeight)
    }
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

/// The editor's text view. It reports focus, which AppKit's editing
/// notifications do not: a caret owns keyboard navigation before the first
/// character is entered. It also reports each change to its marked text,
/// which AppKit's change notification does not cover: none is posted while
/// text is marked, so a composition that ends without a net insertion (one
/// cancelled over a replaced selection) would go unreported.
private final class PlainTextView: NSTextView {
  var onFocusChange: (@MainActor @Sendable (Bool) -> Void)?
  /// Called after the marked text changes and when the view gives up focus:
  /// points where the text may have changed with no change notification.
  var onInputEnd: (@MainActor (PlainTextView) -> Void)?

  var focusAtEndOnMount = false

  var linksWebAddresses = false
  private var linkRefresh: Task<Void, Never>?
  private var linkedSource: String?

  /// Leave editing, selection, link activation and the context menu to AppKit.
  /// Attribute changes never enter the plain-text model or its undo history.
  func refreshWebLinks(afterTyping: Bool = false) {
    guard linksWebAddresses, !hasMarkedText() else { return }
    linkRefresh?.cancel()
    guard linkedSource != string else { return }
    if afterTyping {
      linkRefresh = Task { [weak self] in
        do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
        self?.refreshWebLinks()
      }
      return
    }
    guard let storage = textStorage else { return }
    linkedSource = string
    let links = LorvexLinkedText.webLinks(in: string)
    storage.beginEditing()
    storage.removeAttribute(.link, range: NSRange(location: 0, length: storage.length))
    for (range, url) in links {
      storage.addAttribute(.link, value: url, range: range)
    }
    storage.endEditing()
  }

  override func clicked(onLink link: Any, at charIndex: Int) {
    if linksWebAddresses {
      // A link can still have its pre-edit destination during the typing delay.
      guard !hasMarkedText(), let url = link as? URL,
        LorvexLinkedText.webLinks(in: string).contains(where: {
          NSLocationInRange(charIndex, $0.range) && $0.url == url
        })
      else { return }
    }
    super.clicked(onLink: link, at: charIndex)
  }

  override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
    super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    onInputEnd?(self)
  }

  /// Control-Return asks for a line separator (U+2028), a character the app
  /// removes from text it stores, which would join the two lines on the next
  /// save. It inserts the newline Return inserts.
  override func insertLineBreak(_ sender: Any?) {
    insertNewline(sender)
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard focusAtEndOnMount, let window else { return }
    focusAtEndOnMount = false
    if window.makeFirstResponder(self) {
      setSelectedRange(NSRange(location: string.utf16.count, length: 0))
      scrollRangeToVisible(selectedRange())
      revealInsertionPoint()
    }
  }

  // AppKit scrolls the text inside its editor. For a growing editor, the
  // containing page also needs to reveal the new line after SwiftUI sizes it.
  func revealInsertionPoint() {
    guard window?.firstResponder === self, enclosingScrollView?.enclosingScrollView != nil else { return }
    Task { @MainActor [weak self] in
      guard let self, let window = self.window, window.firstResponder === self,
        let editor = self.enclosingScrollView, selectedRange().length == 0
      else { return }
      window.contentView?.layoutSubtreeIfNeeded()
      guard selectedRange().location == string.utf16.count else { return }
      let end = NSRect(x: bounds.minX, y: max(0, bounds.maxY - 40), width: 1, height: 40)
      editor.scrollToVisible(editor.convert(end, from: self))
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
      onInputEnd?(self)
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
  var linksWebAddresses: Bool
  var focusAtEndOnMount: Bool
  var onFocusChange: @MainActor @Sendable (Bool) -> Void
  /// Receives whether the text view shows marked text, whenever that changes.
  var onMarkedTextChange: @MainActor (Bool) -> Void
  /// Receives the text's height whenever its layout changes it; nil for an
  /// editor that does not grow.
  var onContentHeightChange: (@MainActor (CGFloat) -> Void)?

  func makeCoordinator() -> Coordinator {
    Coordinator(
      text: $text, onMarkedTextChange: onMarkedTextChange,
      onContentHeightChange: onContentHeightChange)
  }

  func makeNSView(context: Context) -> NSScrollView {
    let textView = PlainTextView()
    textView.onFocusChange = onFocusChange
    textView.onInputEnd = { [weak coordinator = context.coordinator] view in
      coordinator?.textSettled(in: view)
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
    // The surrounding surface owns both insets. Match the placeholder's
    // leading edge instead of moving the first character in by another 5 pt.
    textView.textContainer?.lineFragmentPadding = 0
    textView.textContainer?.widthTracksTextView = true
    // Plain prose: don't let smart quotes / dashes rewrite what the user typed.
    textView.isAutomaticQuoteSubstitutionEnabled = false
    textView.isAutomaticDashSubstitutionEnabled = false
    textView.string = text
    textView.linksWebAddresses = linksWebAddresses
    textView.refreshWebLinks()
    textView.setAccessibilityPlaceholderValue(placeholder)
    context.coordinator.observeUndo(of: textView)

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
    context.coordinator.onMarkedTextChange = onMarkedTextChange
    textView.onFocusChange = onFocusChange
    if textView.accessibilityPlaceholderValue() != placeholder {
      textView.setAccessibilityPlaceholderValue(placeholder)
    }
    context.coordinator.adopt(text, in: textView)
    if textView.font?.pointSize != fontSize {
      textView.font = .systemFont(ofSize: fontSize)
    }
    context.coordinator.onContentHeightChange = onContentHeightChange
    context.coordinator.reportContentHeight(of: textView)
  }

  @MainActor
  final class Coordinator: NSObject, NSTextViewDelegate {
    var text: Binding<String>
    var onMarkedTextChange: @MainActor (Bool) -> Void
    var onContentHeightChange: (@MainActor (CGFloat) -> Void)?
    /// The editor's own undo history. The window's would mix this typing with
    /// the window's other undoable actions, and would keep steps for text the
    /// editor has since replaced.
    let undoHistory = UndoManager()
    /// The value of `text` this editor last wrote or showed. A different value
    /// in `text` was written elsewhere; a different string in the text view is
    /// an edit the user made here.
    private var syncedText: String
    /// True while ``adopt(_:in:)`` replaces the text. Ending a composition
    /// posts a change notification on the way, for text that is none of the
    /// user's.
    private var isAdopting = false
    private var reportedMarkedText = false
    private var reportedContentHeight: CGFloat = -1
    private weak var undoTextView: PlainTextView?

    init(
      text: Binding<String>,
      onMarkedTextChange: @escaping @MainActor (Bool) -> Void,
      onContentHeightChange: (@MainActor (CGFloat) -> Void)?
    ) {
      self.text = text
      self.syncedText = text.wrappedValue
      self.onMarkedTextChange = onMarkedTextChange
      self.onContentHeightChange = onContentHeightChange
    }

    /// Watches `textView`'s frame. The center drops a selector observer when
    /// it is deallocated, so nothing has to remove this one.
    func observeFrame(of textView: NSTextView) {
      NotificationCenter.default.addObserver(
        self, selector: #selector(textViewFrameDidChange(_:)),
        name: NSView.frameDidChangeNotification, object: textView)
    }

    func undoManager(for view: NSTextView) -> UndoManager? { undoHistory }

    /// Watches for undo and redo in `textView`. A text view laid out by
    /// TextKit 2 posts no change notification for either, so the restored text
    /// would otherwise never reach `text`. The center drops these observers
    /// with the coordinator, as it does the frame's.
    func observeUndo(of textView: PlainTextView) {
      undoTextView = textView
      for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
        NotificationCenter.default.addObserver(
          self, selector: #selector(undoHistoryDidChange(_:)), name: name, object: undoHistory)
      }
    }

    @objc
    private func undoHistoryDidChange(_ notification: Notification) {
      guard let textView = undoTextView else { return }
      textSettled(in: textView)
    }

    @objc
    private func textViewFrameDidChange(_ notification: Notification) {
      guard let textView = notification.object as? NSTextView else { return }
      reportContentHeight(of: textView)
    }

    /// Hands a changed text height to the editor. The hand-off waits a turn:
    /// this runs inside a view update or a layout pass, where SwiftUI state
    /// cannot change.
    func reportContentHeight(of textView: NSTextView) {
      guard let onContentHeightChange else { return }
      let height = plainTextEditorContentHeight(of: textView)
      guard height > 0, abs(height - reportedContentHeight) > 0.5 else { return }
      reportedContentHeight = height
      Task { @MainActor in onContentHeightChange(height) }
    }

    /// Hands a change in whether the text view shows marked text to the
    /// editor, a turn later for the same reason as the height.
    private func reportMarkedText(of textView: NSTextView) {
      let marked = textView.hasMarkedText()
      guard marked != reportedMarkedText else { return }
      reportedMarkedText = marked
      let onMarkedTextChange = onMarkedTextChange
      Task { @MainActor in onMarkedTextChange(marked) }
    }

    /// Shows `model` when it is a value this editor did not write. That ends a
    /// composition in progress and empties the undo history, whose steps
    /// describe the text being replaced. An unchanged `model` leaves the view
    /// alone.
    func adopt(_ model: String, in textView: PlainTextView) {
      defer { reportMarkedText(of: textView) }
      guard model != syncedText else { return }
      syncedText = model
      isAdopting = true
      defer { isAdopting = false }
      // The composition is ended first, so the assignment below replaces plain
      // text: what AppKit does when marked text is replaced, and in which
      // order, differs between its text systems.
      if textView.hasMarkedText() {
        textView.inputContext?.discardMarkedText()
        textView.unmarkText()
      }
      if textView.string != model { textView.string = model }
      textView.refreshWebLinks()
      undoHistory.removeAllActions()
    }

    /// Writes the text view's text to `text` when it holds no marked text and
    /// differs from what `text` was last known to hold. Nothing is written
    /// while `text` holds a value the editor has not shown yet: the next view
    /// update shows that value instead. A write the binding refuses leaves
    /// `text` as it was and the text view ahead of it, so the next change, or
    /// the loss of focus, writes again.
    func textSettled(in textView: PlainTextView) {
      reportMarkedText(of: textView)
      reportContentHeight(of: textView)
      guard !isAdopting, !textView.hasMarkedText() else { return }
      textView.refreshWebLinks(afterTyping: true)
      let current = textView.string
      let previous = syncedText
      guard current != previous, text.wrappedValue == previous else { return }
      syncedText = current
      text.wrappedValue = current
      if text.wrappedValue == previous { syncedText = previous }
    }

    func textDidChange(_ notification: Notification) {
      guard let textView = notification.object as? PlainTextView else { return }
      let previousHeight = reportedContentHeight
      textSettled(in: textView)
      if !isAdopting, reportedContentHeight > previousHeight { textView.revealInsertionPoint() }
    }
  }
}
