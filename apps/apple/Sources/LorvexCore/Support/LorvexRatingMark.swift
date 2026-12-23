import SwiftUI

/// Pictorial cues accompany the words on a journal scale. Neither meaning nor
/// selection depends on a color. The parent button supplies the spoken value.
public struct LorvexRatingMark: View {
  let kind: LorvexRatingScale.Illustration
  let level: Int
  let selected: Bool
  let size: CGFloat
  @Environment(\.colorSchemeContrast) private var contrast

  public init(kind: LorvexRatingScale.Illustration, level: Int, selected: Bool, size: CGFloat = 26) {
    self.kind = kind
    self.level = level
    self.selected = selected
    self.size = size
  }

  public var body: some View {
    Canvas { context, size in
      // The entire drawing uses a 28-point square, including the inset around it.
      context.scaleBy(x: size.width / 28, y: size.height / 28)
      let ink: Color = .primary.opacity(selected || contrast == .increased ? 1 : 0.78)
      let weight: CGFloat = selected || contrast == .increased ? 1.8 : 1.45
      switch kind {
      case .mood:
        let circle = Path(ellipseIn: CGRect(x: 2, y: 2, width: 24, height: 24))
        context.fill(circle, with: .color(LorvexDesign.Palette.mood.opacity(selected ? 0.32 : 0.13)))
        context.stroke(circle, with: .color(ink), lineWidth: weight)
        let stroke = StrokeStyle(lineWidth: weight, lineCap: .round)
        for x: CGFloat in [10, 18] {
          var eye = Path()
          if level == 5 || level == 1 {
            eye.move(to: CGPoint(x: x - 1.7, y: 12))
            eye.addQuadCurve(
              to: CGPoint(x: x + 1.7, y: 12),
              control: CGPoint(x: x, y: level == 5 ? 8 : 14.5))
          } else {
            eye.move(to: CGPoint(x: x, y: 10.8))
            eye.addLine(to: CGPoint(x: x, y: 12))
          }
          context.stroke(eye, with: .color(ink), style: stroke)
        }
        let curve = CGFloat(level - 3)
        let y = 18 - curve
        var mouth = Path()
        mouth.move(to: CGPoint(x: 9, y: y))
        mouth.addQuadCurve(to: CGPoint(x: 19, y: y), control: CGPoint(x: 14, y: y + curve * 4))
        context.stroke(mouth, with: .color(ink), style: stroke)
      case .energy:
        // A battery from empty to full. The outline and charge remain legible
        // without the tint, even on a low-contrast display.
        let casing = CGRect(x: 1, y: 7.5, width: 23, height: 13)
        let casingRadius: CGFloat = 3.5
        let shell = Path(roundedRect: casing, cornerRadius: casingRadius)
        context.stroke(shell, with: .color(ink), lineWidth: weight)
        let tip = CGRect(x: casing.maxX + 2, y: casing.midY - 2.5, width: 1.8, height: 5)
        let terminal = Path(roundedRect: tip, cornerRadius: tip.width / 2)
        context.fill(terminal, with: .color(ink))
        if level > 1 {
          var charge = casing.insetBy(dx: 2.5, dy: 2.5)
          charge.size.width *= CGFloat(level - 1) / 4
          let fill = Path(roundedRect: charge, cornerRadius: casingRadius - 2)
          // Its ink edge shows the charge where the yellow alone would fade
          // into a white card.
          context.fill(fill, with: .color(contrast == .increased ? ink : LorvexDesign.Palette.energy))
          context.stroke(fill, with: .color(ink), lineWidth: 0.8)
        }
      }
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}
