import LorvexCore
import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// Mobile multi-line plain-text editor for human-authored notes. Its text
/// starts on the row's own leading edge, in line with a neighboring
/// `TextField`'s, and the placeholder stands where the first typed character
/// will.
///
/// VoiceOver reaches the editor alone, named by `accessibilityLabel` (the
/// placeholder when none is given); the placeholder is a picture of that name
/// and is not a second element.
public struct MobilePlainTextEditor: View {
  @Binding private var text: String
  private let placeholder: String
  private let accessibilityLabel: String?
  private let minHeight: CGFloat
  private let externalRevision: Int
  private let editing: Binding<Bool>?
  private let initialTap: CGPoint?
  #if !os(iOS)
    @FocusState private var focused: Bool
  #endif

  /// How far the editor's text container sits in from the view's edge on each
  /// side (UIKit's default line-fragment padding). The editor reaches this far
  /// past the row so the text itself lands on the row's content edges.
  private static let textInset: CGFloat = 5
  /// The text container's inset from the view's top edge.
  private static let textTopInset: CGFloat = 8

  public init(
    text: Binding<String>,
    placeholder: String = "",
    accessibilityLabel: String? = nil,
    minHeight: CGFloat = 80,
    editing: Binding<Bool>? = nil,
    externalRevision: Int = 0,
    initialTap: CGPoint? = nil
  ) {
    self._text = text
    self.placeholder = placeholder
    self.accessibilityLabel = accessibilityLabel
    self.minHeight = minHeight
    self.externalRevision = externalRevision
    self.editing = editing
    self.initialTap = initialTap
  }

  public var body: some View {
    ZStack(alignment: .topLeading) {
      MobileTextViewShield {
        #if os(iOS)
          GrowingNotesEditor(
            text: $text, label: accessibilityLabel ?? placeholder, editing: editing, minHeight: minHeight,
            externalRevision: externalRevision, initialTap: initialTap
          )
          .frame(minHeight: minHeight)
        #else
          TextEditor(text: $text)
            .font(LorvexDesign.Typography.primaryText)
            .frame(minHeight: minHeight)
            .scrollContentBackground(.hidden)
            .focused($focused)
            .onChange(of: focused) { _, active in editing?.wrappedValue = active }
            .onChange(of: editing?.wrappedValue) { _, active in
              if let active { focused = active }
            }
            .padding(.horizontal, -Self.textInset)
            .accessibilityLabel(accessibilityLabel ?? placeholder)
        #endif
      }
      if text.isEmpty && !placeholder.isEmpty {
        Text(placeholder)
          .font(LorvexDesign.Typography.primaryText)
          .foregroundStyle(LorvexDesign.Palette.placeholderText)
          .padding(.top, Self.textTopInset)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
    }
  }
}

/// Keeps questions about alignment away from the text view inside.
///
/// A container asks its children where their text baselines are. While something animates, SwiftUI
/// lays out on a thread of its own, and on iOS 18 a text view answers there by resizing its text and
/// back again. That marks it for a layout, which the same thread then runs, and UIKit ends the app
/// because its views belong to the main thread. The first typed character was enough: it takes the
/// placeholder away.
struct MobileTextViewShield: Layout {
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    subviews.first?.sizeThatFits(proposal) ?? .zero
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
  }

  func explicitAlignment(
    of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) -> CGFloat? { nil }

  func explicitAlignment(
    of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) -> CGFloat? { nil }
}

#if os(iOS)
  /// UIKit owns the live text and selection during a typing session. On iOS 18 a
  /// SwiftUI TextEditor could reapply an older draft between successive keystrokes.
  /// A change made elsewhere is still shown (``MobileTypingSession``).
  /// Keep publishing on each change so navigating back saves the last character.
  private struct GrowingNotesEditor: UIViewRepresentable {
    @Binding var text: String
    let label: String
    let editing: Binding<Bool>?
    let minHeight: CGFloat
    let externalRevision: Int
    let initialTap: CGPoint?
    @Environment(\.isEnabled) private var isEnabled

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
      var parent: GrowingNotesEditor
      private var focusRequest: Task<Void, Never>?
      private var typing = MobileTypingSession()

      init(_ parent: GrowingNotesEditor) { self.parent = parent }

      func textViewDidChange(_ view: UITextView) {
        parent.text = view.text
        view.invalidateIntrinsicContentSize()
      }

      func textViewDidBeginEditing(_ view: UITextView) {
        parent.editing?.wrappedValue = true
      }

      func textViewDidEndEditing(_ view: UITextView) {
        if parent.editing?.wrappedValue == true { parent.editing?.wrappedValue = false }
      }

      /// Shows what the draft holds, unless that is an older one or a word is being composed. A caret
      /// at the end stays at the end.
      func followText(_ text: String, in view: UITextView) {
        guard view.markedTextRange == nil,
          typing.takes(revision: parent.externalRevision, focused: view.isFirstResponder),
          view.text != text
        else { return }
        let caret = view.selectedRange.location
        let wasAtEnd = caret >= view.text.utf16.count
        view.text = text
        let end = text.utf16.count
        view.selectedRange = NSRange(location: wasAtEnd ? end : min(caret, end), length: 0)
      }

      func followFocus(_ view: UITextView) {
        guard let requested = parent.editing?.wrappedValue else { return }
        focusRequest?.cancel()
        guard view.isFirstResponder != requested else { return }
        focusRequest = Task { @MainActor [weak view, weak self] in
          guard !Task.isCancelled, let view, view.window != nil, let self,
            parent.editing?.wrappedValue == requested
          else { return }
          if requested {
            // UIKit establishes its selection on focus. Replace it once, before
            // the keyboard follows the caret, using the current layout.
            let tap = parent.initialTap
            view.becomeFirstResponder()
            if let point = tap, view.isFirstResponder, view.markedTextRange == nil {
              view.layoutIfNeeded()
              if let caret = view.closestPosition(to: point) {
                view.selectedTextRange = view.textRange(from: caret, to: caret)
              }
            }
          } else {
            view.resignFirstResponder()
          }
        }
      }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
      let view = UITextView()
      view.font = .preferredFont(forTextStyle: .body)
      view.adjustsFontForContentSizeCategory = true
      view.textContainer.lineFragmentPadding = 0
      view.isScrollEnabled = false
      view.backgroundColor = .clear
      view.textColor = .label
      view.delegate = context.coordinator
      return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
      context.coordinator.parent = self
      view.accessibilityLabel = label
      if view.isEditable != isEnabled { view.isEditable = isEnabled }
      // A list can reuse the editor that created the note for a subsequent tap.
      // Apply this entry's origin on update, not just when the view is made.
      let inset = initialTap == nil ? UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0) : .zero
      if view.textContainerInset != inset { view.textContainerInset = inset }
      context.coordinator.followText(text, in: view)
      context.coordinator.followFocus(view)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: UITextView, context: Context) -> CGSize? {
      guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
      let height = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
      return CGSize(width: width, height: max(minHeight, ceil(height)))
    }
  }
#endif
