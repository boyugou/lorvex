#if os(macOS)
  import SwiftUI

  private enum LorvexIconButtonMetrics {
    static let hitSize: CGFloat = 28
  }

  /// The app's one icon-only button: a glyph in the secondary style inside a
  /// 28-point circular hit area that fills faintly while the pointer is over it.
  /// Panel chrome uses it (an inspector's close and pin buttons, a pager's
  /// arrows), so every bare icon control has the same size, weight, and hover.
  /// `label` is the tooltip and the VoiceOver name; the glyph alone never names
  /// the action.
  public struct LorvexIconButton: View {
    let systemImage: String
    let label: String
    var accessibilityIdentifier: String? = nil
    let action: () -> Void

    @State private var isHovering = false

    public init(
      systemImage: String, label: String, accessibilityIdentifier: String? = nil, action: @escaping () -> Void
    ) {
      self.systemImage = systemImage
      self.label = label
      self.accessibilityIdentifier = accessibilityIdentifier
      self.action = action
    }

    public var body: some View {
      Button(action: action) {
        Image(systemName: systemImage)
          .font(LorvexDesign.Typography.secondaryText.weight(.semibold))
          .foregroundStyle(.secondary)
          .frame(width: LorvexIconButtonMetrics.hitSize, height: LorvexIconButtonMetrics.hitSize)
          .background(Circle().fill(.quaternary.opacity(isHovering ? 1 : 0)))
          .contentShape(Circle())
      }
      .buttonStyle(.plain)
      .onHover { isHovering = $0 }
      .reduceMotionAnimation(LorvexDesign.Motion.fade, value: isHovering)
      .help(label)
      .accessibilityLabel(label)
      .accessibilityIdentifier(accessibilityIdentifier ?? "")
    }
  }
#endif
