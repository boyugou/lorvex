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
          cell: .init(filled: filled, isCurrent: true), label: "W", identity: background)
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
}
