import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

struct TaskReadingLayoutTests {
  typealias Columns = TaskReadingLayout.Columns

  @Test func smallPanesGiveTheTitleItsOwnLine() {
    let limit = TaskReadingLayout.minimumReadingWidth + LorvexDesign.Spacing.l + TaskReadingLayout.contextWidth
    let narrow = Columns(width: limit - 1, listWidth: 240)
    #expect(narrow.stacked)
    #expect(narrow.context == limit - 1)
    #expect(narrow.reading == limit - 1)
    let wide = Columns(width: limit, listWidth: 240)
    #expect(!wide.stacked)
    #expect(wide.reading == TaskReadingLayout.minimumReadingWidth)
    #expect(wide.context == TaskReadingLayout.contextWidth)
  }

  @Test func singleListGivesBackTheContextColumn() {
    for width: CGFloat in [0, 280, 480, 1100] {
      let columns = Columns(width: width, listWidth: nil)
      #expect(columns.reading == width)
      #expect(!columns.stacked)
      #expect(columns.context == 0)
    }
  }

  @Test func actionsFitWithoutMovingText() {
    typealias Metrics = WorkspaceSelectableTaskRowMetrics
    #expect(Metrics.reservedWidth(today: false) >= Metrics.controlSize + Metrics.batchControlTrailingPadding)
    #expect(
      Metrics.reservedWidth(today: true) == Metrics.reservedWidth(today: false)
        + 2 * (Metrics.controlSize + Metrics.trailingControlSpacing))
  }

  @MainActor @Test func shortListDoesNotRequireAnotherLineWhenBothFit() throws {
    // Same title, deadline and actions as a day row. The name is small
    // enough to fit beside it even when a whole fixed column would not.
    let actions = WorkspaceSelectableTaskRowMetrics.reservedWidth(today: true)
    let row = TaskReadingLayout(actionsWidth: actions) {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        Text(verbatim: "Reply to Maya about the catering quote")
          .font(LorvexDesign.Typography.primaryEmphasis)
          .fixedSize(horizontal: false, vertical: true)
        LorvexTaskFactsLine([
          .handoff(.assistantReplied, label: "Assistant replied"),
          .init(.due, symbol: "flag", text: "Due today", tone: .dueSoon),
        ])
      }
      Text(verbatim: "Inbox").font(LorvexDesign.Typography.secondaryText)
    }
    func height(_ width: CGFloat) throws -> CGFloat {
      let renderer = ImageRenderer(content: row)
      renderer.proposedSize = .init(width: width, height: nil)
      return try #require(renderer.nsImage).size.height
    }
    let wide = try height(680)
    #expect(try height(380 + actions) == wide)
    #expect(try height(180 + actions) > wide)
  }

  @Test func partialWidthListsKeepOnlyTheSpaceTheyUse() {
    let width: CGFloat = 365
    let short = Columns(width: width, listWidth: 60)
    #expect(!short.stacked)
    #expect(short.reading == width - 60 - LorvexDesign.Spacing.l)
    #expect(short.context == 60)
    #expect(Columns(width: width, listWidth: 120).stacked)
  }
}
