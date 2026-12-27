#if os(macOS)
  import AppKit
  import LorvexCore
  import SwiftUI
  import Testing

  @testable import LorvexApple

  /// The glyph before a workspace header's title sits in a column of one width,
  /// so the titles of all workspaces start on one edge, whatever the width of
  /// their symbols.
  @MainActor
  @Suite struct WorkspaceHeaderGlyphTests {
    private static let face = LorvexDesign.Typography.sectionHeader
    private static let column = WorkspaceHeaderTitleMetrics.glyphColumnWidth

    /// The display scales a Mac draws at. A symbol's width rounds to the pixel
    /// grid, so it differs between them: the brain is 22 pt at 1x and 23 pt at
    /// 2x, and the checklist is 22 pt at 1x and 21.5 pt at 2x.
    private static let scales: [CGFloat] = [1, 2]

    /// The symbols the workspace headers draw: each workspace's sidebar symbol,
    /// and the folder a list without an icon of its own shows.
    private static let headerSymbols = SidebarSelection.allCases.map(\.systemImage) + ["folder"]

    private static func width(_ view: some View, scale: CGFloat) -> CGFloat {
      NSHostingController(rootView: view.environment(\.displayScale, scale))
        .sizeThatFits(in: CGSize(width: 10_000, height: 1_000))
        .width
    }

    private static func bareWidth(_ symbol: String, scale: CGFloat) -> CGFloat {
      width(Image(systemName: symbol).font(face), scale: scale)
    }

    /// Guards the other tests: drawn at their own widths the workspace symbols
    /// differ, which is the drift the column removes.
    @Test func bareSymbolsDifferInWidth() {
      for scale in Self.scales {
        let widths = Set(Self.headerSymbols.map { Self.bareWidth($0, scale: scale) })
        #expect(widths.count > 1, "bare widths at \(scale)x: \(widths.sorted())")
      }
    }

    /// A title starts one glyph column and one gap after the header's leading
    /// edge, so equal columns put every title on one edge.
    @Test func everyWorkspaceSymbolFillsOneColumn() {
      for scale in Self.scales {
        for symbol in Self.headerSymbols {
          let glyph = Self.width(WorkspaceHeaderGlyph(icon: symbol), scale: scale)
          #expect(
            abs(glyph - Self.column) < 0.01,
            "\(symbol) takes \(glyph) pt at \(scale)x, the column is \(Self.column) pt")
        }
      }
    }

    /// The column is the glyph's frame; a workspace symbol wider than it would
    /// widen its own header's column and move that title off the shared edge.
    @Test func theColumnHoldsTheWidestWorkspaceSymbol() {
      for scale in Self.scales {
        for symbol in Self.headerSymbols {
          let glyph = Self.bareWidth(symbol, scale: scale)
          #expect(
            glyph <= Self.column,
            "\(symbol) is \(glyph) pt wide at \(scale)x, the column is \(Self.column) pt")
        }
      }
    }

    /// A list's own icon may be wider than the column; it widens its column
    /// instead of being cut off.
    @Test func aWiderIconWidensItsColumn() {
      let wide = "🍎🍎🍎"
      for scale in Self.scales {
        let natural = Self.width(Text(wide).font(Self.face), scale: scale)
        #expect(natural > Self.column)
        #expect(Self.width(WorkspaceHeaderGlyph(icon: wide), scale: scale) >= natural)
        #expect(Self.width(WorkspaceHeaderGlyph(icon: "🍎"), scale: scale) >= Self.column)
      }
    }

    /// The first ink at or after `start`, in points from the view's leading
    /// edge, of `view` drawn `width` wide.
    private func ink(_ view: some View, width: CGFloat, from start: Int = 0) throws -> CGFloat {
      let renderer = ImageRenderer(
        content: view.frame(width: width).background(.white).environment(\.colorScheme, .light))
      renderer.scale = 2
      let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
      for x in (start * 2)..<image.pixelsWide {
        for y in stride(from: 0, to: image.pixelsHigh, by: 2) {
          let color = try #require(image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
          if color.brightnessComponent < 0.5 { return CGFloat(x) / 2 }
        }
      }
      return .infinity
    }

    /// A pane wider than the lane's cap used to center the rows and not the
    /// header, so rows and titles drifted apart as the window grew and moved
    /// when an inspector opened.
    @Test(arguments: [700, 1208, 1700] as [CGFloat])
    func everyTitleStartsOnTheRowsTextColumn(paneWidth: CGFloat) async throws {
      let task = try await makeInMemoryCore().createTask(title: "HHH", notes: "")
      // Past the glyph and the completion circle, which end before the text.
      let gutter = Int(WorkspaceTaskColumns.textLeading) - 8
      let title = try ink(
        WorkspacePlanHeaderChrome {
          WorkspaceHeaderIdentity(title: "HHH", subtitle: "", icon: "checklist", accessibilityIdentifier: "test")
        }, width: paneWidth, from: gutter)
      let row = try ink(
        WorkspaceTaskColumn { LorvexTaskRow(task: task).padding(.horizontal, WorkspaceTaskColumns.edge) },
        width: paneWidth, from: gutter)
      for edge in [title, row] {
        #expect((0...2.5).contains(edge - WorkspaceTaskColumns.textLeading), "\(edge) at \(paneWidth)")
      }
    }

    private enum MarkerRow { case first, last, only }

    /// Read the marker and the first letter on the same line. Checking the
    /// date alone misses a label that places its icon on the text column.
    private func inkColumns(_ view: some View, width: CGFloat, row: MarkerRow) throws -> [CGFloat] {
      let renderer = ImageRenderer(
        content: view.frame(width: width, alignment: .leading).background(.white).environment(\.colorScheme, .light))
      renderer.scale = 2
      let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
      let third = image.pixelsHigh / 3
      let rows =
        switch row {
        case .first: 0..<third
        case .last: (image.pixelsHigh - third)..<image.pixelsHigh
        case .only: 0..<image.pixelsHigh
        }
      let text = WorkspaceTaskColumns.textLeading
      return try (0..<Int((text + 12) * 2)).filter { x in
        try rows.contains { y in
          let color = try #require(image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
          return min(color.redComponent, color.greenComponent, color.blueComponent) < 0.8
        }
      }.map { CGFloat($0) / 2 }
    }

    private func checkMarkerRow(_ view: some View, width: CGFloat, row: MarkerRow) throws {
      let columns = try inkColumns(view, width: width, row: row)
      let text = WorkspaceTaskColumns.textLeading
      let center = WorkspaceTaskColumns.markerLeading + WorkspaceTaskColumns.markerWidth / 2
      let marker = columns.prefix { $0 < text - 6 }
      let first = try #require(marker.first)
      let last = try #require(marker.last)
      #expect(abs((first + last) / 2 - center) <= 1.5)
      let letter = try #require(columns.dropFirst(marker.count).first)
      #expect((0...2.5).contains(letter - text))
    }

    @Test(arguments: [440, 760] as [CGFloat])
    func datesAlignWithTheVisibleMarkerAndReviewLabelsStayCompact(width: CGFloat) async throws {
      let task = try await makeInMemoryCore().createTask(title: "HHH", notes: "")
      let page = LorvexCalmToday(
        items: [.init(task: task)], leadID: nil, doneToday: 0, remainingMeetings: 0,
        workMinutes: nil, overbooked: nil)
      let today = LorvexDayHeading(
        logicalDay: "2026-12-27", page: page, facts: ["HHH"], nowMinutes: nil,
        delegated: "", done: "", open: { _ in }
      ).padding(.horizontal, TodayPageMetrics.columnLeadingInset)
      try checkMarkerRow(today, width: width, row: .last)

      let review = ReviewHeading(date: "Sunday", identifier: "review.date") {
        ReviewHeadingLabel("HHH")
      }.padding(.leading, ReviewPageLayout.leading)
      let todayDate = try #require(inkColumns(today, width: width, row: .first).first)
      let reviewDate = try #require(inkColumns(review, width: width, row: .last).first)
      let label = try inkColumns(review, width: width, row: .first)
      let book = try #require(label.first)
      for start in [todayDate, reviewDate, book] {
        #expect(abs(start - WorkspaceTaskColumns.dateLeading) <= 3)
      }
      // The book and its caption form a single label, not a task row.
      let caption = try #require(label.first { $0 > book + WorkspaceTaskColumns.sectionIconWidth })
      #expect(caption < WorkspaceTaskColumns.textLeading - LorvexDesign.Spacing.xs)
    }

    @Test func routineSetupUsesTheTaskColumns() throws {
      let setup = TodayHabitRoutine(
        catalog: .init(habits: []), day: "2026-12-27", nowMinutes: 540,
        checkIn: { _ in }, undoOne: { _ in }, skip: { _ in }, save: { _, _ in }
      ).padding(.horizontal, TodayPageMetrics.columnLeadingInset)
      try checkMarkerRow(setup, width: 440, row: .only)
    }

    @Test func todayReviewAndHabitsUseTheSameColumns() {
      #expect(TodayPageMetrics.columnLeadingInset == WorkspaceTaskColumns.edge)
      #expect(ReviewPageLayout.leading == WorkspaceTaskColumns.dateLeading)
      #expect(WorkspaceTaskColumns.dateLeading == 34)
      #expect(WorkspaceTaskColumns.textLeading == 68)
      #expect(
        WorkspaceTaskColumns.edge + HabitBoardMetrics.ringInset + HabitBoardMetrics.ringDiameter
          + HabitBoardMetrics.nameSpacing == WorkspaceTaskColumns.textLeading)
    }
  }
#endif
