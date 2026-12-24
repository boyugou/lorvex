import LorvexCore
import SwiftUI

/// Shared layout for confirmations above the tab bar.
struct MobileActionBanner: View {
  let message: String
  var detail: String? = nil
  let buttonTitle: String
  let identifier: String
  let action: () -> Void
  var dismissReceipt: (() -> Void)?
  private var isCaptureReceipt: Bool { dismissReceipt != nil }
  @AccessibilityFocusState(for: .voiceOver) private var messageFocused: Bool
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  /// The widest the banner grows, so on an iPad it stays a compact card
  /// instead of spanning the screen.
  private static let maxWidth: CGFloat = 520

  private var shape: RoundedRectangle {
    RoundedRectangle(cornerRadius: LorvexDesign.Radius.card, style: .continuous)
  }

  var body: some View {
    Group {
      if dynamicTypeSize.isAccessibilitySize {
        VStack(alignment: .leading, spacing: 0) {
          messageText
          // The button's own side padding is its tap area; pull it back so
          // the word lines up with the message above.
          HStack(spacing: 0) {
            actionButton.padding(.leading, -LorvexDesign.Spacing.m)
            if let dismissReceipt {
              Spacer(minLength: 0)
              closeButton(dismissReceipt)
            }
          }
        }
      } else {
        HStack(spacing: 0) {
          messageText
          actionButton.layoutPriority(1)
          if let dismissReceipt { closeButton(dismissReceipt) }
        }
      }
    }
    .padding(.leading, LorvexDesign.Spacing.l)
    .padding(.trailing, LorvexDesign.Spacing.s)
    .padding(.vertical, isCaptureReceipt ? LorvexDesign.Spacing.s : LorvexDesign.Spacing.xs)
    .frame(maxWidth: Self.maxWidth)
    .background(.regularMaterial, in: shape)
    .overlay { shape.stroke(Color.primary.opacity(0.08), lineWidth: 1) }
    .shadow(color: .black.opacity(0.10), radius: 10, y: 3)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(identifier + ".banner")
  }

  private var messageText: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
      Text(verbatim: message)
        .font(LorvexDesign.Typography.primaryText)
        .foregroundStyle(.primary)
        .lineLimit(isCaptureReceipt || !dynamicTypeSize.isAccessibilitySize ? 2 : nil)
      if let detail {
        Text(verbatim: detail)
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
          .lineLimit(isCaptureReceipt || !dynamicTypeSize.isAccessibilitySize ? 2 : nil)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityFocused($messageFocused)
    .task(id: voiceOverEnabled) {
      // Dismissing the sheet returns the system focus to Today or its tab bar.
      // Put the receipt and its following Open button into the reading order.
      guard isCaptureReceipt, voiceOverEnabled else { return }
      await Task.yield()
      guard !Task.isCancelled else { return }
      messageFocused = true
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func closeButton(_ dismiss: @escaping () -> Void) -> some View {
    Button(action: dismiss) {
      Image(systemName: "xmark")
        .font(.subheadline.weight(.semibold))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .foregroundStyle(.secondary)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(MobileL10n.dismiss)
    .accessibilityIdentifier(identifier + ".dismiss")
  }

  private var actionButton: some View {
    Button(action: action) {
      Text(verbatim: buttonTitle)
        .font(LorvexDesign.Typography.primaryEmphasis)
        .foregroundStyle(LorvexDesign.Palette.accent)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, LorvexDesign.Spacing.m)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(identifier + ".button")
  }
}

/// While the schedule is visible, its confirmation belongs beside the
/// schedule controls, in both the sheet and the wide Today layout.
struct MobileScheduleUndoHost {
  let id: UUID
  let isSheet: Bool

  func presents(_ offer: MobileUndoOffer) -> Bool {
    isSheet || offer.isSchedule
  }
}

extension EnvironmentValues {
  @Entry var scheduleUndoHost: Binding<MobileScheduleUndoHost?> = .constant(nil)
}

/// Keeps both actions reachable when a capture follows an undoable change.
private struct MobileActionBannerOverlay: ViewModifier {
  @State private var scheduleHost: MobileScheduleUndoHost?
  let receipt: MobileCaptureReceipt?
  let day: @MainActor () -> String
  let open: (MobileCaptureReceipt) -> Void
  let dismissReceipt: (MobileCaptureReceipt) -> Void
  let offer: MobileUndoOffer?
  let undo: () -> Void
  let dismiss: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  /// The tab bar plus a small gap above the bottom safe area. The bar
  /// keeps one height at every text size, so this does not scale with Dynamic
  /// Type: a scaled value floats the banner in the middle of the screen at
  /// accessibility sizes.
  private static let tabBarClearance: CGFloat = 64

  /// How long a message waits for its button.
  private static let lifetime = Duration.seconds(10)
  /// VoiceOver goes through a screen one element at a time, so its way to Undo is longer. The offer
  /// still ends: what it puts back may have been changed again by then.
  private static let voiceOverUndoLifetime = Duration.seconds(30)

  private struct UndoTimer: Equatable {
    let offer: UUID?
    let voiceOver: Bool
  }

  private var bottomPadding: CGFloat {
    horizontalSizeClass == .compact ? Self.tabBarClearance : LorvexDesign.Spacing.l
  }

  private var bannerTransition: AnyTransition {
    reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
  }

  /// The messages lie over a scrollable list. A downward swipe clears one without using its button.
  private func dismissingSwipe(_ dismiss: @escaping () -> Void) -> some Gesture {
    DragGesture(minimumDistance: 12).onEnded { drag in
      let delta = drag.translation
      if delta.height > 32, delta.height > abs(delta.width) { dismiss() }
    }
  }

  func body(content: Content) -> some View {
    content
      .environment(\.scheduleUndoHost, $scheduleHost)
      .overlay(alignment: .bottom) {
        VStack(spacing: LorvexDesign.Spacing.s) {
          if let offer, scheduleHost?.presents(offer) != true {
            MobileActionBanner(
              message: offer.message, buttonTitle: MobileUndoCopy.undo, identifier: "mobile.undo", action: undo
            )
            .transition(bannerTransition)
            .simultaneousGesture(dismissingSwipe(dismiss))
            .accessibilityAction(.escape, dismiss)
          }
          if let receipt {
            MobileActionBanner(
              message: receipt.title, detail: receipt.detail(on: day()), buttonTitle: MobileCaptureReceipt.open,
              identifier: "capture.receipt", action: { open(receipt) }, dismissReceipt: { dismissReceipt(receipt) }
            )
            .transition(bannerTransition)
            .simultaneousGesture(dismissingSwipe { dismissReceipt(receipt) })
            .accessibilityAction(.escape) { dismissReceipt(receipt) }
            .id(receipt.id)
            .task(id: voiceOverEnabled) {
              // Keep Open reachable while someone explores the screen with VoiceOver.
              guard !voiceOverEnabled,
                (try? await Task.sleep(for: Self.lifetime)) != nil
              else { return }
              dismissReceipt(receipt)
            }
          }
        }
        // One timer and one announcement across sheet dismissal and resizing.
        .task(id: offer?.id) {
          if let offer { AccessibilityNotification.Announcement(offer.message).post() }
        }
        .task(id: UndoTimer(offer: offer?.id, voiceOver: voiceOverEnabled)) {
          guard offer != nil,
            (try? await Task.sleep(for: voiceOverEnabled ? Self.voiceOverUndoLifetime : Self.lifetime)) != nil
          else { return }
          dismiss()
        }
        .reduceMotionAnimation(LorvexDesign.Motion.quick, value: receipt?.id)
        .padding(.horizontal)
        .padding(.bottom, bottomPadding)
      }
  }
}

extension View {
  func lorvexMobileActionBanners(
    receipt: MobileCaptureReceipt?, day: @escaping @MainActor () -> String,
    open: @escaping (MobileCaptureReceipt) -> Void,
    dismissReceipt: @escaping (MobileCaptureReceipt) -> Void, undoOffer: MobileUndoOffer?,
    undo: @escaping () -> Void, dismissUndo: @escaping () -> Void
  ) -> some View {
    modifier(
      MobileActionBannerOverlay(
        receipt: receipt, day: day, open: open, dismissReceipt: dismissReceipt, offer: undoOffer, undo: undo,
        dismiss: dismissUndo))
  }
}
