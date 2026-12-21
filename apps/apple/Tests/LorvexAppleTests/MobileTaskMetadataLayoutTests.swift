import LorvexCore
import SwiftUI
import Testing

@testable import LorvexMobile

@MainActor
struct MobileTaskMetadataLayoutTests {
  private func measure(_ view: some View, width: CGFloat) throws -> CGSize {
    let renderer = ImageRenderer(content: view)
    renderer.proposedSize = .init(width: width, height: nil)
    return try #require(renderer.nsImage?.size)
  }

  @Test func assistantAndTimeGetSeparateLinesBeforeTheTimeTruncates() throws {
    let facts = MobileTaskMetadataLine(
      delegation: .withAssistant,
      timeLabel: "Until 12:30 PM", timeIsRunning: true, dueLabel: nil,
      isOverdue: false, repeats: false, calmLabels: [])
    let wide = try measure(facts, width: 500)
    let narrow = try measure(facts, width: 145)
    #expect(narrow.width <= 145)
    #expect(narrow.height > wide.height * 1.5)
  }

  @Test func longListNamesStayInsideSearchRows() throws {
    let facts = MobileTaskMetadataLine(
      timeLabel: nil, dueLabel: "Due tomorrow", isOverdue: false, repeats: false,
      calmLabels: ["paperwork"], searchList: "Conference travel and accommodations for next year")
    let tight = try measure(facts, width: 155)
    let large = try measure(facts.environment(\.dynamicTypeSize, .accessibility2), width: 155)
    #expect(tight.width <= 155)
    #expect(large.width <= 155)
    #expect(large.height > tight.height)
  }

  @Test func deadlineOutranksOptionalTags() throws {
    let facts = MobileTaskMetadataLine(
      timeLabel: "10:55 AM – 11:55 AM",
      dueLabel: "Due tomorrow", isOverdue: false, isDueSoon: true,
      repeats: true, calmLabels: [])
    let tagged = MobileTaskMetadataLine(
      timeLabel: facts.timeLabel, dueLabel: facts.dueLabel,
      isOverdue: false, isDueSoon: true, repeats: true,
      calmLabels: ["extra long label for the project", "work"])
    let wide = try measure(facts, width: 500)
    let tight = try measure(facts, width: 155)
    let withTags = try measure(tagged, width: 155)
    #expect(tight.height > wide.height)
    #expect(withTags.width <= 155)
    #expect(withTags.height == tight.height)
  }
}
