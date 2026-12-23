#if os(macOS)
  import AppKit
  import LorvexCore
  import SwiftUI
  import Testing
  @testable import LorvexApple

  @MainActor
  struct MacTaskMetadataTests {
    @Test func theScheduleGetsFirstChoiceOfWidth() throws {
      // Fixed-size stand-ins make the wrapping and drop thresholds exact.
      let row = TaskMetadataLayout(spacing: 14) {
        LorvexFlowLayout(spacing: 10, lineSpacing: 2) {
          Color.blue.frame(width: 70, height: 12)
          Color.red.frame(width: 60, height: 12)
        }
        ViewThatFits(in: .horizontal) {
          Color.gray.frame(width: 100, height: 12)
          Color.gray.frame(width: 40, height: 12)
          Color.clear.frame(width: 0, height: 0)
        }
      }
      func size(_ width: CGFloat) throws -> CGSize {
        let renderer = ImageRenderer(content: row)
        renderer.proposedSize = .init(width: width, height: nil)
        return try #require(renderer.nsImage).size
      }
      #expect(try size(254) == CGSize(width: 254, height: 12))
      #expect(try size(253) == CGSize(width: 194, height: 12))
      #expect(try size(193) == CGSize(width: 140, height: 12))
      #expect(try size(100) == CGSize(width: 70, height: 26))
    }

    // Check rendered text rather than assuming a particular system font width.
    @Test(arguments: [false, true])
    func estimatesAndTagsDropWhole(leading: Bool) throws {
      let labels = ["25 min", "文稿", "Review", "Calendar"]
      func line(_ values: [String]) -> some View {
        LorvexWholeLabelsLine(values, leadingSeparator: leading, spacing: LorvexDesign.Spacing.sm)
          .font(LorvexDesign.Typography.secondaryText)
      }
      /// How far the text reaches, and how dark it is in all. The edge of a letter can take another
      /// shade from one render to the next, so two pictures of one line are not equal byte for byte.
      func render(_ values: [String], width: CGFloat) throws -> (reach: Int, ink: Double) {
        let renderer = ImageRenderer(
          content: line(values)
            .frame(width: width, height: 28, alignment: .leading).background(.white)
            .environment(\.colorScheme, .light))
        let image = try #require(renderer.cgImage)
        var pixels = [UInt8](repeating: 255, count: image.width * image.height)
        try pixels.withUnsafeMutableBytes { buffer in
          let context = try #require(
            CGContext(
              data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
              bytesPerRow: image.width, space: CGColorSpaceCreateDeviceGray(),
              bitmapInfo: CGImageAlphaInfo.none.rawValue))
          context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        let dark = pixels.indices.filter { pixels[$0] < 224 }
        return (
          dark.map { $0 % image.width + 1 }.max() ?? 0,
          pixels.reduce(0) { $0 + Double(255 - $1) }
        )
      }
      var previous: CGFloat = 0
      for count in 0...labels.count {
        let prefix = Array(labels.prefix(count))
        let natural = NSHostingController(rootView: line(prefix))
          .sizeThatFits(in: CGSize(width: 800, height: 28)).width
        if count > 0 { #expect(natural > previous) }
        previous = natural
        let width = ceil(natural) + 2
        let actual = try render(labels, width: width)
        let expected = try render(prefix, width: width)
        #expect(abs(actual.reach - expected.reach) <= 1)
        #expect(abs(actual.ink - expected.ink) <= expected.ink * 0.02)
        #expect((expected.ink > 0) == (count > 0))
      }
    }
  }
#endif
