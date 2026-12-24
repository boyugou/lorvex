import CoreGraphics

#if os(iOS)
  import LorvexCore
  import UIKit

  /// Keeps what is being written above the keyboard.
  ///
  /// A field that grows with its text brings the line with the caret into view when it gets the
  /// keyboard, and not after that: on iOS 26 every further line of a task's notes went behind the
  /// keyboard, in a `TextEditor` and in a growing `TextField` alike. This follows each change of a
  /// text view anywhere in the app and scrolls the page it stands in, by as little as it takes: to
  /// the whole field while there is room for it, and to the line with the caret when there is not.
  @MainActor
  final class MobileCaretFollower: NSObject {
    static let shared = MobileCaretFollower()

    private weak var editor: UITextView?
    private var isFollowing = false

    func start() {
      guard !isFollowing else { return }
      isFollowing = true
      let center = NotificationCenter.default
      center.addObserver(
        self, selector: #selector(wrote(_:)), name: UITextView.textDidBeginEditingNotification, object: nil)
      center.addObserver(self, selector: #selector(wrote(_:)), name: UITextView.textDidChangeNotification, object: nil)
      center.addObserver(
        self, selector: #selector(keyboardCame), name: UIResponder.keyboardDidShowNotification, object: nil)
    }

    @objc private func wrote(_ notification: Notification) {
      editor = notification.object as? UITextView
      guard notification.name == UITextView.textDidChangeNotification else { return }
      // The row takes its new height after this change.
      Task { self.follow() }
    }

    @objc private func keyboardCame() { follow() }

    private func follow() {
      guard let editor, editor.isFirstResponder, let page = Self.page(of: editor),
        let caret = editor.selectedTextRange.map({ editor.caretRect(for: $0.end) }), !caret.isNull, !caret.isInfinite
      else { return }
      page.layoutIfNeeded()
      // SwiftUI counts the keyboard among the page's insets.
      let room = page.bounds.inset(by: page.adjustedContentInset)
      guard !room.isNull else { return }
      let offset = MobileCaretFollowing.offset(
        from: page.contentOffset.y, visible: room.minY...room.maxY,
        field: Self.span(editor.bounds, of: editor, in: page),
        caret: Self.span(caret, of: editor, in: page), margin: LorvexDesign.Spacing.m)
      let end = page.contentSize.height + page.adjustedContentInset.bottom - page.bounds.height
      let target = min(offset, max(end, page.contentOffset.y))
      guard abs(target - page.contentOffset.y) > 0.5 else { return }
      page.setContentOffset(
        CGPoint(x: page.contentOffset.x, y: target), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    /// The scrolling page the field is a part of. The text view scrolls too, and is not it.
    private static func page(of editor: UITextView) -> UIScrollView? {
      sequence(first: editor as UIView, next: \.superview).dropFirst().lazy
        .compactMap { $0 as? UIScrollView }.first { $0.isScrollEnabled }
    }

    private static func span(_ rect: CGRect, of view: UIView, in page: UIView) -> ClosedRange<CGFloat> {
      let rect = page.convert(rect, from: view)
      return rect.minY...rect.maxY
    }
  }
#endif

/// Where a page scrolls to for the field being written in, apart from the views so it can be tested.
enum MobileCaretFollowing {
  /// The offset that shows `field`, or the caret's line when the field is taller than the room.
  /// All spans are in the page's own coordinates; `visible` is what shows at `offset`.
  static func offset(
    from offset: CGFloat, visible: ClosedRange<CGFloat>, field: ClosedRange<CGFloat>, caret: ClosedRange<CGFloat>,
    margin: CGFloat
  ) -> CGFloat {
    let room = visible.upperBound - visible.lowerBound
    let fits = field.upperBound - field.lowerBound + 2 * margin <= room
    let shown = fits ? field : caret
    guard shown.upperBound - shown.lowerBound <= room else { return offset }
    if shown.upperBound + margin > visible.upperBound {
      return offset + shown.upperBound + margin - visible.upperBound
    }
    if shown.lowerBound < visible.lowerBound {
      return offset + shown.lowerBound - margin - visible.lowerBound
    }
    return offset
  }
}
