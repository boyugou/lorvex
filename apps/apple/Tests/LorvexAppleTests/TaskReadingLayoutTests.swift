import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

struct TaskReadingLayoutTests {
  typealias Columns = TaskReadingLayout.Columns

  @Test func smallPanesGiveTheTitleItsOwnLine() {
    let limit = TaskReadingLayout.minimumReadingWidth + LorvexDesign.Spacing.l + TaskReadingLayout.contextWidth
    let narrow = Columns(width: limit - 1, hasContext: true)
    #expect(narrow.stacked)
    #expect(narrow.context == limit - 1)
    #expect(narrow.reading == limit - 1)
    let wide = Columns(width: limit, hasContext: true)
    #expect(!wide.stacked)
    #expect(wide.reading == TaskReadingLayout.minimumReadingWidth)
    #expect(wide.context == TaskReadingLayout.contextWidth)
  }

  @Test func singleListGivesBackTheContextColumn() {
    for width: CGFloat in [0, 280, 480, 1100] {
      let columns = Columns(width: width, hasContext: false)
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
}
