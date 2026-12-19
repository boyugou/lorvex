import SwiftUI

extension EnvironmentValues {
  /// Title emphasis travels with the row, including its native navigation link.
  @Entry public var lorvexFeaturedTask = false
}

/// The date and workload share one composition across phone, tablet and Mac.
/// The illustration gets only the space the text left unused.
public struct LorvexDayHeading: View {
  let date: String
  let facts: [String]
  let nowMinutes: Int?

  public init(date: String, facts: [String], nowMinutes: Int?) {
    self.date = date
    self.facts = facts
    self.nowMinutes = nowMinutes
  }

  public var body: some View {
    #if os(iOS)
      // The workload often fills a phone's entire width, even for a short date.
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.sm) {
        withLandscape { dateText }
        workload
      }
    #else
      withLandscape {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.sm) {
          dateText
          workload
        }
      }
    #endif
  }

  private var dateText: some View {
    Text(verbatim: date)
      .font(LorvexDesign.Typography.pageTitle)
      .accessibilityAddTraits(.isHeader)
      .accessibilityIdentifier("today.date")
  }

  private var workload: some View {
    LorvexFactsLine(facts)
      .font(LorvexDesign.Typography.secondaryText)
      .foregroundStyle(.secondary)
      .accessibilityIdentifier("today.headline")
  }

  private func withLandscape<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    HStack(spacing: 0) {
      content()
        .fixedSize(horizontal: false, vertical: true)
        .layoutPriority(1)
      Color.clear
        .frame(maxWidth: .infinity)
        .overlay {
          if let nowMinutes {
            LorvexDayLandscape(minutes: nowMinutes)
              .padding(.leading, LorvexDesign.Spacing.s)
          }
        }
        .accessibilityHidden(true)
    }
    .fixedSize(horizontal: false, vertical: true)
  }
}

/// A small ink landscape in the margin. Its light follows the product clock.
/// All coordinates are in the illustration's 180 × 68 design space.
public struct LorvexDayLandscape: View {
  private let minutes: Int

  public init(minutes: Int) { self.minutes = minutes }

  /// The evening journal shares Today's landscape at rest, including when
  /// the entry is read on a different morning.
  public static var night: Self { Self(minutes: 0) }
  @Environment(\.colorScheme) private var scheme

  public var body: some View {
    Canvas { context, size in
      let scale = min(1, size.width / 180, size.height / 68)
      guard scale >= 0.4 else { return }
      context.translateBy(x: size.width - 180 * scale, y: (size.height - 68 * scale) / 2)
      context.scaleBy(x: scale, y: scale)
      let sky = LorvexDesign.Palette.Sky.self
      let night = minutes < 360 || minutes >= 1200
      let ink = scheme == .dark ? sky.mist : sky.ridge
      let sun = night ? sky.moon : (minutes < 660 || minutes >= 1020 ? sky.dusk : sky.gold)
      let x: CGFloat = night ? 111 : 66 + CGFloat(minutes - 360) / 14
      let y: CGFloat = night ? 19 : 18 + pow((x - 96) / 8, 2)
      let disk = CGRect(x: x - 13, y: y - 13, width: 26, height: 26)
      context.fill(Path(ellipseIn: disk.insetBy(dx: -6, dy: -6)), with: .color(sun.opacity(0.13)))
      context.fill(Path(ellipseIn: disk), with: .color(sun))
      if night {
        for (x, y) in [(58, 14), (73, 22), (133, 9), (148, 19)] {
          context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2, height: 2)), with: .color(ink))
        }
      } else {
        for (x, y) in [(39, 23), (50, 16)] {
          var bird = Path()
          bird.move(to: CGPoint(x: x, y: y))
          bird.addRelativeArc(
            center: CGPoint(x: x, y: y + 5), radius: 5,
            startAngle: .degrees(-90), delta: .degrees(63))
          bird.addQuadCurve(to: CGPoint(x: x + 10, y: y - 1), control: CGPoint(x: x + 6, y: y - 1))
          context.stroke(bird, with: .color(ink), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }
      }

      // Receding slopes leave an inlet for the reflected light.
      func ridge(_ points: [CGPoint], opacity: Double) {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        context.fill(path, with: .color(ink.opacity(opacity)))
      }
      ridge(
        [
          .init(x: 20, y: 47), .init(x: 69, y: 29), .init(x: 95, y: 41),
          .init(x: 136, y: 22), .init(x: 174, y: 47),
        ], opacity: 0.22)
      ridge(
        [
          .init(x: 6, y: 47), .init(x: 45, y: 33), .init(x: 60, y: 38),
          .init(x: 75, y: 36), .init(x: 112, y: 47),
        ], opacity: 0.49)
      ridge(
        [
          .init(x: 100, y: 47), .init(x: 135, y: 35), .init(x: 145, y: 36),
          .init(x: 157, y: 31), .init(x: 179, y: 47),
        ], opacity: 0.77)
      for (i, length) in [31, 19, 9].enumerated() {
        let rect = CGRect(x: x - CGFloat(length) / 2, y: CGFloat(50 + i * 5), width: CGFloat(length), height: 2)
        context.fill(Path(ellipseIn: rect), with: .color(sun.opacity(0.83)))
      }
      for (x, y, width) in [(23, 50, 38), (42, 55, 15), (131, 51, 31), (126, 56, 15)] {
        context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: width, height: 2)), with: .color(ink.opacity(0.35)))
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}
