import SwiftUI
import Testing
@testable import LorvexApple

@MainActor
struct TaskListHoverTests {
  @Test func flickAndReversalOnlyHighlightTheLandingRow() {
    let list = TaskListHover()
    let rows = (0..<120).map { _ in TaskRowHover() }
    list.update(rows[0], inside: true)
    list.scrollPhaseChanged(.tracking)
    #expect(rows[0].visible)
    list.scrollPhaseChanged(.interacting)
    #expect(!rows[0].visible)
    var last = rows[0]
    for index in Array(1..<120) + Array((42..<119).reversed()) {
      if index == 119 { list.scrollPhaseChanged(.decelerating) }
      let next = rows[index]
      // Entry and exit can arrive in either order as lazy rows retire.
      list.update(next, inside: true)
      list.update(last, inside: false)
      #expect(!next.visible)
      last = next
    }
    list.scrollPhaseChanged(.idle)
    #expect(rows.indices.filter { rows[$0].visible } == [42])
    list.update(last, inside: false)
    #expect(!last.visible)
  }

  @Test func leavingTheListDuringMotionDoesNotRestoreAnOldHighlight() {
    let list = TaskListHover()
    let row = TaskRowHover()
    list.update(row, inside: true)
    list.scrollPhaseChanged(.animating)
    list.update(row, inside: false)
    list.scrollPhaseChanged(.idle)
    #expect(!row.visible)
    list.update(row, inside: true)
    #expect(row.visible)
  }

  @Test func listsAreIndependentAndAReopenedListIsInteractive() {
    let first = TaskListHover()
    let second = TaskListHover()
    let a = TaskRowHover()
    let b = TaskRowHover()
    first.update(a, inside: true)
    second.update(b, inside: true)
    first.scrollPhaseChanged(.interacting)
    #expect(!a.visible && b.visible)
    first.reset()
    first.scrollPhaseChanged(.idle)
    #expect(!a.visible)
    first.update(a, inside: true)
    #expect(a.visible)
    first.reset()
    #expect(!a.visible && b.visible)
  }
}
