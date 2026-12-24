import AppKit
import LorvexCore
import SwiftUI
import Testing

@testable import LorvexApple

@MainActor
@Suite("Mac habit board")
struct HabitMomentumCardLayoutTests {
  private func card(streak: Int, target: Int, skipped: Bool) -> HabitMomentumCard {
    let milestone = HabitMilestoneInfo(
      metric: "streak", value: streak, currentMilestone: nil,
      nextMilestone: 10_000, progressToNext: 0.5)
    let habit = LorvexHabit(
      id: "test", name: "Practice piano scales and arpeggios", icon: nil, color: "#FFFFFF",
      cue: "After the evening walk, before dinner", frequencyType: "daily", targetCount: target,
      completionsToday: 0, totalCompletions: streak, completionRate30d: 0.5, archived: false,
      milestone: milestone, isSkipped: skipped)
    let stats = HabitStats(
      habitID: habit.id, currentStreak: streak, bestStreak: streak,
      totalCompletions: streak, completionsToday: 0, completionRate30d: 0.5, progressKind: "streak")
    return HabitMomentumCard(
      habit: habit, stats: stats, isSelected: false, adjust: { _ in }, reset: {}, toggleSkip: {},
      select: {}, edit: {}, archive: {}, delete: {}, canMoveUp: false, canMoveDown: false,
      moveUp: {}, moveDown: {})
  }

  private func size(width: CGFloat, streak: Int = 9_999, target: Int = 12, skipped: Bool = true) throws -> CGSize {
    let renderer = ImageRenderer(content: card(streak: streak, target: target, skipped: skipped))
    renderer.proposedSize = ProposedViewSize(width: width, height: nil)
    return try #require(renderer.nsImage).size
  }

  @Test("A long streak and milestone wrap inside the minimum board column")
  func compactColumn() throws {
    let narrow = try size(width: 220)
    let wide = try size(width: 320)
    #expect(narrow.width == 220)
    #expect(wide.width == 320)
    #expect(narrow.height > wide.height)
  }

  @Test("The stepper and skip status stay in the card when the footer is absent")
  func noStreak() throws {
    let plain = try size(width: 220, streak: 0, target: 1, skipped: false)
    let multi = try size(width: 220, streak: 0, skipped: false)
    let skipped = try size(width: 220, streak: 0)
    #expect(plain.width == 220 && multi.width == 220 && skipped.width == 220)
    #expect(multi.height > plain.height)
    #expect(skipped.height > multi.height)
  }

  @Test("One day this week shows a check only when clicking would undo today")
  func weeklyRingCenter() throws {
    func center(action: HabitRingAction, completed: Int) throws -> Data {
      let ring = HabitProgressRing(
        completed: completed, target: 3, tint: .blue, icon: "book", diameter: 38, checkIn: action
      ) {}
      let renderer = ImageRenderer(content: ring)
      renderer.scale = 2
      let image = try #require(renderer.cgImage)
      // Ignore the arc, which should still differ between 1/3 and 3/3.
      let glyph = try #require(image.cropping(to: CGRect(x: 18, y: 18, width: 40, height: 40)))
      return try #require(NSBitmapImageRep(cgImage: glyph).representation(using: .png, properties: [:]))
    }
    let today = try center(action: .undoToday, completed: 1)
    let earlier = try center(action: .checkIn, completed: 1)
    let goal = try center(action: .undoToday, completed: 3)
    #expect(today != earlier)
    #expect(today == goal)
  }

  @Test("The weekday remains visible when a habit color matches the page")
  func weekdayInk() throws {
    for scheme in [ColorScheme.light, .dark] {
      let background: Color = scheme == .light ? .white : .black
      for filled in [false, true] {
        let mark = HabitRhythmMark(
          cell: .init(filled: filled, isCurrent: true), label: "W", identity: background
        )
        .frame(width: 24)
        .background(background)
        .environment(\.colorScheme, scheme)
        let renderer = ImageRenderer(content: mark)
        renderer.scale = 2
        let pixels = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        // Sample only the middle. Neither the outline nor the completion
        // line at the bottom can pass in place of the letter.
        var ink = 0
        for y in (pixels.pixelsHigh / 4)..<(pixels.pixelsHigh * 3 / 4) {
          for x in (pixels.pixelsWide / 4)..<(pixels.pixelsWide * 3 / 4) {
            guard let color = pixels.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            if scheme == .light ? color.redComponent < 0.4 : color.redComponent > 0.6 { ink += 1 }
          }
        }
        #expect(ink > 10)
      }
    }
  }

  @Test("Partial weeks are distinct from each other, an empty week and a check in both Mac layouts")
  func weeklyMarks() throws {
    var habit = card(streak: 0, target: 1, skipped: false).habit
    habit.frequencyType = "times_per_week"
    habit.perPeriodTarget = 3
    let days = ["2026-12-21", "2026-12-22", "2026-12-23"]
    let today = try #require(LorvexDateFormatters.utcMidnight(ofDayKey: "2026-12-24"))
    for scheme in [ColorScheme.light, .dark] {
      var board = Set<Data>()
      var compact = Set<Data>()
      for count in 0...3 {
        let cells = HabitRhythmStrip.cells(
          completions: Set(days.prefix(count)), habit: habit, today: today, timeZone: .gmt)
        let cell = try #require(cells.last)
        let mark = HabitBoardMark(cell: cell, identity: .blue, loaded: true)
        let small = HabitRhythmMark(cell: cell, label: nil, identity: .blue)
        func render(_ view: some View) throws -> Data {
          let renderer = ImageRenderer(content: view.frame(width: 28).environment(\.colorScheme, scheme))
          renderer.scale = 2
          return try #require(renderer.nsImage?.tiffRepresentation)
        }
        board.insert(try render(mark))
        compact.insert(try render(small))
      }
      #expect(board.count == 4)
      #expect(compact.count == 4)
    }
  }

  @Test("Partial days keep the weekday in a compact window and fit a large goal on the board")
  func partialDays() throws {
    let habit = card(streak: 0, target: 1000, skipped: false).habit
    let today = try #require(LorvexDateFormatters.utcMidnight(ofDayKey: "2026-12-24"))
    for scheme in [ColorScheme.light, .dark] {
      var marks = Set<Data>()
      for count in [0, 1, 500, 999, 1000] {
        let cells = HabitRhythmStrip.cells(
          completions: [], dailyCounts: ["2026-12-24": count],
          habit: habit, today: today, timeZone: .gmt)
        let cell = try #require(cells.last)
        let board = HabitBoardMark(cell: cell, identity: .blue, loaded: true)
        let renderer = ImageRenderer(content: board.environment(\.colorScheme, scheme))
        renderer.proposedSize = .init(width: 30, height: nil)
        #expect(try #require(renderer.nsImage).size.width == 30)
        func compact(_ label: String) throws -> Data {
          let mark = HabitRhythmMark(cell: cell, label: label, identity: .blue)
          let renderer = ImageRenderer(content: mark.frame(width: 24).environment(\.colorScheme, scheme))
          renderer.scale = 2
          return try #require(renderer.nsImage?.tiffRepresentation)
        }
        let thursday = try compact("T")
        #expect(try compact("W") != thursday)
        marks.insert(thursday)
      }
      #expect(marks.count == 5)
    }
  }

  @Test("The board's columns follow the product day and ISO week through the new year")
  func boardPeriods() throws {
    var habit = card(streak: 2, target: 1, skipped: false).habit
    for (frequency, count, first, last) in [
      ("daily", 7, "2026-12-26", "2027-01-01"),
      ("weekly", 8, "2026-11-09", "2026-12-28"),
      ("times_per_week", 8, "2026-11-09", "2026-12-28"),
      ("monthly", 6, "2026-08-01", "2027-01-01"),
    ] {
      habit.frequencyType = frequency
      let board = try #require(HabitBoardLayout(width: 940, habit: habit, day: "2027-01-01"))
      let dates = board.columns.map { LorvexDateFormatters.ymdUTC.string(from: $0.date) }
      #expect(dates.count == count)
      #expect(dates.first == first)
      #expect(dates.last == last)
      #expect(board.spoken.count == dates.count)
      let cells = HabitRhythmStrip.cells(
        completions: Set(dates.suffix(1)), habit: habit, today: board.today, timeZone: .gmt)
      #expect(cells.count == board.columns.count)
      #expect(cells.last?.isCurrent == true)
      #expect(cells.dropLast().allSatisfy { !$0.isCurrent && !$0.filled })
    }
    let local = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let justAfterUTCNewYear = try #require(LorvexDateFormatters.utcMidnight(ofDayKey: "2027-01-01"))
    let dates = HabitRhythmStrip.periodStarts(habit: habit, today: justAfterUTCNewYear, timeZone: local)
    let last = try #require(dates.last)
    #expect(LorvexDateFormatters.ymdUTC.string(from: last) == "2026-12-01")
  }

  @Test("The longest habit fits with the history header at both board breakpoints")
  func boardSizing() throws {
    var row = card(streak: 9_999, target: 12, skipped: true)
    #expect(HabitBoardLayout(width: 515, habit: row.habit, day: "2026-12-16") == nil)
    for width: CGFloat in [516, 630, 789, 790, 1136] {
      let board = try #require(HabitBoardLayout(width: width, habit: row.habit, day: "2026-12-16"))
      row.board = board
      #expect(board.historyWidth / CGFloat(board.columns.count) >= 24)
      let renderer = ImageRenderer(
        content: VStack(spacing: 0) {
          HabitBoardDates(board: board)
          row
        })
      renderer.proposedSize = ProposedViewSize(width: width, height: nil)
      let image = try #require(renderer.nsImage)
      #expect(image.size.width == width)
      #expect(image.size.height > 74)
    }
  }

  #if DEBUG
    @Test("Offscreen accessibility frames leave their coordinate unknown without aborting the tour")
    func missingFrame() {
      #expect(MacAccessibilityTree.coordinate(.infinity) == "?")
      #expect(MacAccessibilityTree.coordinate(.nan) == "?")
      #expect(MacAccessibilityTree.coordinate(.greatestFiniteMagnitude) == "?")
      #expect(MacAccessibilityTree.coordinate(-1.75) == "-1")
    }
  #endif
}
