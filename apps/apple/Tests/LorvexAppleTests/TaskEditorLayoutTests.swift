import AppKit
import LorvexCore
import SwiftUI
import Testing

@testable import LorvexMobile

@MainActor
@Suite("Planning in Edit Task")
struct TaskEditorLayoutTests {
  @Test func dateAndTimeUseASecondLineOnlyWhenNeeded() {
    for title in ["Due Date", "计划日期", "Verfügbar ab"] {
      let row = MobileDateTimeLabel(
        title: title, value: "December 31, 2026, 11:45 PM", dayAndTime: ("December 31, 2026", "11:45 PM"))
      let host = NSHostingController(rootView: row)
      let wide = host.sizeThatFits(in: CGSize(width: 425, height: 600))
      let compact = host.sizeThatFits(in: CGSize(width: 160, height: 600))
      #expect(wide.height == 44)
      #expect(compact.width <= 160)
      #expect(compact.height > wide.height)
      #expect(compact.height < 150)
    }
  }

  @Test func choosingAPriorityKeepsTheSameRowHeight() {
    for width: CGFloat in [284, 350, 420] {
      for priority in LorvexTask.Priority.allCases {
        let control = MobileEditPriority(selection: .constant(priority))
        let size = NSHostingController(rootView: control).sizeThatFits(in: CGSize(width: width, height: 600))
        #expect(size.width <= width)
        #expect(size.height == 44)
      }
    }
  }

  @Test func movingAPlanKeepsTheTimeAndClearingItLeavesTheDeadlineAlone() throws {
    let task = LorvexTask(
      id: "field-test", title: "Plan", notes: "", priority: .p2, status: .open,
      dueDate: PlannedDayBridge.storageDate(forLogicalDay: "2027-01-03"),
      estimatedMinutes: 30, tags: [], dependsOn: [])
    var draft = MobileTaskEditDraft(task: task)
    let first = try #require(PlannedDayBridge.displayDate(forLogicalDay: "2026-12-31"))
    let next = try #require(PlannedDayBridge.displayDate(forLogicalDay: "2027-01-01"))
    var choices = 0
    let picker = MobileTaskDayPicker(
      title: "Plan", hint: "", today: first,
      hasDay: Binding(get: { draft.hasPlannedDate }, set: { draft.hasPlannedDate = $0 }),
      date: Binding(get: { draft.plannedDate }, set: { draft.plannedDate = $0 }),
      didChoose: { choices += 1 })
    #expect(!draft.hasPlannedDate)
    #expect(choices == 0)
    picker.choose(first)
    draft.plannedTime = 600..<630
    picker.choose(next)
    #expect(draft.hasPlannedDate)
    #expect(draft.plannedDate == next)
    #expect(draft.plannedTime == 600..<630)
    picker.choose(nil)
    #expect(!draft.hasPlannedDate)
    #expect(draft.plannedTime == nil)
    #expect(draft.dueDateForSave == task.dueDate)
    #expect(choices == 3)
  }
}
