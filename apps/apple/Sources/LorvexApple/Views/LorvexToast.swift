import LorvexCore
import SwiftUI

/// A lightweight in-app toast that displays `message` as a brief pill banner
/// above or below the workspace. Dismisses automatically after
/// `duration` seconds or when tapped.
struct LorvexToast: ViewModifier {
  let message: String?
  let edge: VerticalEdge
  let duration: Double
  let dismiss: () -> Void

  func body(content: Content) -> some View {
    content
      // The toast is a transient overlay that never pulls VoiceOver focus, so
      // its text would otherwise go unspoken. Post an announcement when a new
      // message arrives so assistive tech hears it. Attached to the always-
      // present host content (not the conditional overlay) so the nil→message
      // transition is observed.
      .onChange(of: message) { _, newValue in
        guard let newValue else { return }
        AccessibilityNotification.Announcement(newValue).post()
      }
      .overlay(alignment: edge == .top ? .top : .bottom) {
        if let message {
          Text(message)
            .font(LorvexDesign.Typography.secondaryText)
            // `.primary` tracks the system material's light/dark + tint
            // automatically, so the label stays readable across every accent
            // color choice, including light accents like Yellow or Mint.
            .foregroundStyle(.primary)
            .padding(.horizontal, LorvexDesign.Spacing.cardPadding)
            .padding(.vertical, LorvexDesign.Spacing.s)
            // A toast floats over the workspace, so it wears system Liquid Glass on
            // macOS 26 (and a bordered material capsule on earlier releases).
            .lorvexFloatingGlass(in: Capsule())
            .padding(.vertical, LorvexDesign.Spacing.l)
            // Scope animation to the toast-only branch so a `message` change
            // doesn't animate descendant changes in the host content tree.
            .reduceMotionAnimation(LorvexDesign.Motion.standard, value: message)
            .transition(.move(edge: edge == .top ? .top : .bottom).combined(with: .opacity))
            .onTapGesture { dismiss() }
            .task(id: message) {
              try? await Task.sleep(for: .seconds(duration))
              dismiss()
            }
            .accessibilityLabel(message)
            .accessibilityIdentifier("lorvex.toast")
        }
      }
  }
}

extension View {
  /// Overlays an auto-dismissing toast banner driven by an optional message.
  ///
  /// - Parameters:
  ///   - message: The text to display. Pass `nil` to hide the toast.
  ///   - duration: Seconds before the toast auto-dismisses. Defaults to 3.5.
  ///   - dismiss: Called when the toast should be cleared (auto-dismiss or tap).
  func lorvexToast(
    message: String?, edge: VerticalEdge = .bottom, duration: Double = 3.5, dismiss: @escaping () -> Void
  )
    -> some View
  {
    modifier(LorvexToast(message: message, edge: edge, duration: duration, dismiss: dismiss))
  }
}
