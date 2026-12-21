import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

@Suite("Inspector property label column")
@MainActor
struct InspectorPropertyMetricsTests {
  @Test("English field names keep the minimum column")
  func englishNamesKeepTheMinimum() {
    let width = InspectorPropertyMetrics.labelWidth(
      fitting: ["Priority", "Due", "Planned", "List", "Duration", "Tags"])
    #expect(width == InspectorPropertyMetrics.minimumLabelWidth)
  }

  @Test("a wider translated name widens the column to fit it")
  func widerNameWidensTheColumn() {
    let width = InspectorPropertyMetrics.labelWidth(fitting: ["Προτεραιότητα", "Λίστα"])
    #expect(width > InspectorPropertyMetrics.minimumLabelWidth)
    #expect(width <= InspectorPropertyMetrics.maximumLabelWidth)
  }

  @Test("a name wider than the maximum is capped so the value keeps its room")
  func overlongNameIsCapped() {
    let width = InspectorPropertyMetrics.labelWidth(
      fitting: [String(repeating: "Wiederholungsregel ", count: 3)])
    #expect(width == InspectorPropertyMetrics.maximumLabelWidth)
  }

  @Test("no labels give the minimum")
  func noLabels() {
    #expect(InspectorPropertyMetrics.labelWidth(fitting: []) == InspectorPropertyMetrics.minimumLabelWidth)
  }
}

extension InspectorPropertyMetricsTests {
  @Test("The deadline and its lateness fit beside short field names in a 320 pt inspector")
  func chineseDeadline() {
    let single = panelHeight(value: "今天", labels: [])
    let deadline = panelHeight(value: "12 月 17 日 · 逾期 3 天", labels: [])
    #expect(single > 0)
    #expect(abs(deadline - single) < 1)
  }

  @Test("Adding a fifth short action keeps the checklist in place")
  func shortActions() {
    let labels = ["优先级", "重复", "提醒", "依赖于"]
    let four = panelHeight(value: "今天", labels: labels)
    let five = panelHeight(value: "今天", labels: labels + ["隐藏至"])
    #expect(four > panelHeight(value: "今天", labels: []))
    #expect(abs(five - four) < 1)
  }

  @Test("A narrow panel balances the last line and preserves order")
  func actionWrapping() {
    #expect(InspectorPropertyMetrics.actionLines(widths: [], available: 256) == [])
    #expect(InspectorPropertyMetrics.actionLines(widths: [54, 51, 48, 44, 64], available: 256).map(\.count) == [3, 2])
    #expect(InspectorPropertyMetrics.actionLines(widths: [50, 50, 50, 50, 50], available: 276).map(\.count) == [5])
    #expect(InspectorPropertyMetrics.actionLines(widths: [200, 190], available: 0).map(\.count) == [1, 1])
  }

  @Test("A longer label borrows space without shrinking the other hit targets")
  func mixedWidths() throws {
    let sizes: [CGFloat] = [34, 36, 56, 42, 48]
    let lines = InspectorPropertyMetrics.actionLines(widths: sizes, available: 256)
    try #require(lines.count == 1)
    #expect(lines[0].count == sizes.count)
    let gaps = CGFloat(sizes.count - 1) * LorvexDesign.Spacing.xs
    let occupied = lines[0].reduce(CGFloat.zero, +) + gaps
    #expect(abs(occupied - 256) < 0.01)
    #expect(zip(lines[0], sizes).allSatisfy { $0 >= max(40, $1) })
  }

  private func panelHeight(value: String, labels: [String]) -> CGFloat {
    let panel = InspectorProperties(
      rows: [.init(id: "due", systemImage: "flag", label: "截止日期", value: value)],
      additions: labels.map { .init(id: $0, systemImage: "bell", label: $0) },
      idPrefix: "propertyTest",
      menuFieldIDs: ["优先级", "重复"]
    ) { _ in
      EmptyView()
    } menuItems: { _, _ in
      Text("Choice")
    }
    let host = NSHostingView(
      rootView: panel.frame(width: 320 - 2 * LorvexDesign.Spacing.m).fixedSize(horizontal: false, vertical: true))
    host.frame.size = host.fittingSize
    host.layoutSubtreeIfNeeded()
    return host.fittingSize.height
  }
}
