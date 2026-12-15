#if os(macOS)
import AppKit
import LorvexCore
import SwiftUI
import Testing

@MainActor
struct MacTaskMetadataTests {
  // Check rendered text rather than assuming a particular system font width.
  @Test(arguments: [false, true])
  func estimatesAndTagsDropWhole(leading: Bool) throws {
    let labels = ["25 min", "文稿", "Review", "Calendar"]
    func line(_ values: [String]) -> some View {
      LorvexWholeLabelsLine(values, leadingSeparator: leading, spacing: LorvexDesign.Spacing.sm)
        .font(LorvexDesign.Typography.secondaryText)
    }
    func render(_ values: [String], width: CGFloat) throws -> Data {
      let renderer = ImageRenderer(content: line(values)
        .frame(width: width, height: 28, alignment: .leading).background(.white)
        .environment(\.colorScheme, .light))
      let image = try #require(renderer.cgImage)
      return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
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
      #expect(actual == expected)
    }
  }
}
#endif
