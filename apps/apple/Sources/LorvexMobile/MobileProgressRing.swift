import LorvexCore
import SwiftUI

/// A small determinate circular progress ring: a neutral track, an arc in
/// `tint` for the completed fraction, and at the center a check once complete
/// or, until then, an optional SF Symbol in `tint`. A ring that is skipped (a
/// habit set aside for the day) draws its track as dots and carries the skip
/// glyph in the secondary style, so the day reads as excused by shape and not
/// by color alone. Progress earlier days made toward a longer period still fills
/// the arc over the dots.
///
/// The track is the neutral tertiary style, not a faint wash of `tint`. The ring
/// is a habit's check-in control, and while nothing is logged its track is the
/// whole control; a hue at low alpha all but vanishes over a light card for
/// every hue, and over a dark card for deep ones such as indigo and blue, so the
/// unchecked state must not depend on the habit's color.
///
/// A plain trimmed `Circle` rather than `Gauge(.accessoryCircularCapacity)`:
/// that accessory style is built for watch complications and Lock Screen
/// widgets, and inside a regular iOS view it recurses into a stack overflow.
struct MobileProgressRing: View {
  /// Progress in 0...1.
  let value: Double
  var tint: Color = LorvexDesign.Palette.accent
  var size: CGFloat = 32
  var lineWidth: CGFloat = 4
  var isComplete: Bool = false
  /// SF Symbol drawn at the center until the ring is complete, for a ring that
  /// is the only mark identifying what it tracks. Nil leaves the center empty.
  var symbol: String? = nil
  /// Draws the ring as set aside for the day. Ignored once the ring is complete.
  var isSkipped: Bool = false
  /// How many check-ins the ring counts: a habit kept several times a day draws
  /// one arc per check-in (``LorvexRingSegments``), so the count reads without a
  /// number. Any other count is one continuous arc.
  var segments: Int = 1

  private var isShownSkipped: Bool { isSkipped && !isComplete }

  var body: some View {
    ZStack {
      if isShownSkipped {
        LorvexDottedRing(dotDiameter: lineWidth)
          .fill(.tertiary)
        if value > 0 {
          LorvexProgressArc(fraction: value, style: tint, lineWidth: lineWidth)
        }
      } else if LorvexRingSegments.isSegmented(segments) {
        LorvexRingSegments(
          segments: segments, fraction: value, tint: AnyShapeStyle(tint), lineWidth: lineWidth,
          diameter: size)
      } else {
        Circle()
          .stroke(.tertiary, lineWidth: lineWidth)
        LorvexProgressArc(fraction: value, style: tint, lineWidth: lineWidth)
      }
      if let center = isComplete ? "checkmark" : (isShownSkipped ? LorvexHabitSkip.glyph : symbol) {
        Image(systemName: center)
          .font(
            .system(  // lorvex-design-token: allow
              size: size * (isComplete ? 0.42 : 0.4),
              weight: isComplete ? .bold : .semibold)
          )
          .foregroundStyle(isShownSkipped ? Color.secondary : tint)
          .contentTransition(.symbolEffect(.replace))
      }
    }
    .frame(width: size, height: size)
    .reduceMotionAnimation(LorvexDesign.Motion.progress, value: value)
  }
}
