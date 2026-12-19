import AppKit
import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

@MainActor
struct JournalRatingLayoutTests {
  private func size(
    kind: LorvexRatingScale.Illustration, labels: [String], width: CGFloat,
    selected: Int?, typeSize: DynamicTypeSize = .large
  ) throws -> CGSize {
    let view = LorvexRatingScale(
      value: .constant(selected), levelLabel: { labels[$0 - 1] },
      accessibilityLabel: { String($0) }, identifierPrefix: "journal.rating",
      illustration: kind
    )
    .environment(\.dynamicTypeSize, typeSize)
    let renderer = ImageRenderer(content: view)
    renderer.proposedSize = ProposedViewSize(width: width, height: nil)
    return try #require(renderer.nsImage).size
  }

  @Test("A check mark never changes the space taken up by a journal rating")
  func stableSelection() throws {
    let labels = ["Rough", "Hard", "Okay", "Good", "Great"]
    let unanswered = try size(kind: .mood, labels: labels, width: 355, selected: nil)
    #expect(unanswered.width == 355)
    #expect(unanswered.height >= 44 && unanswered.height < 80)
    for level in 1...5 {
      #expect(try size(kind: .mood, labels: labels, width: 355, selected: level) == unanswered)
    }
  }

  @Test("Long names and large type reflow within the available width")
  func translatedLabels() throws {
    let labels = ["Erschöpft", "Niedrig", "Stabil", "Gut", "Voll"]
    let regular = try size(kind: .energy, labels: labels, width: 500, selected: 3)
    let narrow = try size(kind: .energy, labels: labels, width: 170, selected: 3)
    let large = try size(kind: .energy, labels: labels, width: 500, selected: 3, typeSize: .accessibility2)
    #expect(regular.height < 80)
    #expect(narrow.width <= 170)
    #expect(narrow.height > regular.height)
    #expect(large.width <= 500)
    #expect(large.height >= 5 * 44)
  }

  @Test("A long energy label puts both questions above their five choices at the split width")
  func bothRowsAdaptTogether() throws {
    let short = ["Mies", "Schwierig", "Okay", "Gut", "Großartig"]
    let long = ["Erschöpft", "Niedrig", "Stabil", "Gut", "Voller Energie"]
    let pair = JournalRatingLayout(largeText: false) {
      Text("Gefühl")
      LorvexRatingScale(
        value: .constant(4), levelLabel: { short[$0 - 1] },
        accessibilityLabel: { String($0) }, identifierPrefix: "mood", illustration: .mood)
      Divider()
      Text("Energie")
      LorvexRatingScale(
        value: .constant(2), levelLabel: { long[$0 - 1] },
        accessibilityLabel: { String($0) }, identifierPrefix: "energy", illustration: .energy)
    }
    func pairSize(_ width: CGFloat) throws -> CGSize {
      let renderer = ImageRenderer(content: pair)
      renderer.proposedSize = ProposedViewSize(width: width, height: nil)
      return try #require(renderer.nsImage).size
    }

    let wide = try pairSize(660)
    let split = try pairSize(495)
    #expect(split.width == 495)
    #expect(split.height > wide.height + 25)
    #expect(split.height < wide.height + 55)
  }
}
