import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

/// The person closes the main window's inspector with its close button,
/// Escape, or a second click on its subject: the inspector slides out still
/// showing the subject, and the selection clears once it is out. The tests
/// report the split view's frames to the layout, and tell it the inspector
/// opened or closed, as the window does.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct InspectorCloseAfterSlideTests {
  /// The split view of a 1440 point window beside a 180 point sidebar, and
  /// what it leaves the workspace beside a task inspector at 492 points.
  private static let split: CGFloat = 1_259
  private static let beside: CGFloat = 766

  /// The time the click gate reads, moved by a test between clicks.
  private final class Clock {
    var time: TimeInterval = 1_000
  }

  private let clock = Clock()

  private static func frame(
    split: CGFloat = split, workspace: CGFloat, inspector: CGFloat? = nil, end: CGFloat? = nil
  ) -> MainWindowLayout.WorkspaceSplitLayout {
    MainWindowLayout.WorkspaceSplitLayout(
      width: split, dividerThickness: 1, workspaceWidth: workspace, inspectorWidth: inspector,
      inspectorEndWidth: end)
  }

  /// A store whose main window layout stands open on `subject`, selected
  /// by `select`. `waits` stands in for the layout's waits of
  /// ``MainWindowLayout/inspectorSlideAllowance``; without it they never
  /// end.
  private func openInspector(
    waits: LayoutWaits? = nil, events: [CalendarTimelineEvent] = [],
    select: (AppStore) -> Void
  ) async throws -> (AppStore, MainWindowLayout) {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    store.calendarTimeline = CalendarTimelineSnapshot(
      from: "2026-06-15", to: "2026-06-21", events: events, truncated: false, nextOffset: nil)
    let clock = clock
    store.inspectorClickGate = InspectorClickGate(now: { clock.time }, interval: { 0.5 })
    let layout = MainWindowLayout(wait: { duration in
      if let waits, duration == MainWindowLayout.inspectorSlideAllowance {
        await waits.wait()
      } else {
        try? await Task.sleep(for: .seconds(3_600))
      }
    })
    layout.screenDidChange(width: 1_728, inspectorOpen: false)
    layout.windowWidth = 1_440
    layout.sidebarWidth = 180
    layout.windowDidAppear(inspectorOpen: false)
    layout.workspaceSplitDidLayOut(Self.frame(workspace: Self.split), showsTask: false)
    store.mainWindowLayout = layout
    select(store)
    layout.inspectorDidChange(isOpen: true)
    layout.workspaceSplitDidLayOut(
      Self.frame(workspace: Self.beside, inspector: 492, end: 492), showsTask: true)
    #expect(layout.inspectorStandsOpen)
    return (store, layout)
  }

  private func presents(_ store: AppStore, _ layout: MainWindowLayout) -> Bool {
    layout.presentsInspector(wanted: store.isMainInspectorOpen)
  }

  /// Tells the layout the inspector closed, as the window does when
  /// ``MainWindowLayout/presentsInspector(wanted:)`` turns false, and
  /// reports a frame halfway through the slide out.
  private func slideHalfwayOut(_ layout: MainWindowLayout) {
    layout.inspectorDidChange(isOpen: false)
    layout.workspaceSplitDidLayOut(Self.frame(workspace: 1_000, inspector: 258), showsTask: false)
  }

  private func slideAllTheWayOut(_ layout: MainWindowLayout) {
    layout.workspaceSplitDidLayOut(Self.frame(workspace: Self.split), showsTask: false)
  }

  @Test(
    "A close the person makes keeps the subject selected while the inspector slides out, and clears it once it is out",
    arguments: [InspectorSubject.task("t"), .habit("h")])
  func theSelectionClearsOnceTheInspectorIsOut(subject: InspectorSubject) async throws {
    let (store, layout) = try await openInspector { store in
      switch subject {
      case .task(let id): store.selectedTaskID = id
      case .habit(let id): store.selectedHabitID = id
      case .event: Issue.record("not an argument")
      }
    }
    store.closeInspector(on: subject)
    #expect(store.mainInspectorSubject == subject)
    #expect(layout.inspectorSubjectClosing == subject)
    #expect(!presents(store, layout))

    slideHalfwayOut(layout)
    #expect(store.mainInspectorSubject == subject)
    #expect(!presents(store, layout))

    slideAllTheWayOut(layout)
    #expect(store.mainInspectorSubject == nil)
    #expect(layout.inspectorSubjectClosing == nil)
    #expect(!presents(store, layout))
  }

  @Test("Escape closes the open inspector after the slide")
  func escapeClosesAfterTheSlide() async throws {
    let (store, layout) = try await openInspector { $0.selectedTaskID = "t" }
    #expect(store.closeOpenInspector())
    #expect(store.selectedTaskID == "t")
    slideHalfwayOut(layout)
    slideAllTheWayOut(layout)
    #expect(store.selectedTaskID == nil)
    #expect(!store.closeOpenInspector())
  }

  @Test("An inspector that does not stand open, or another window's subject, closes at once")
  func closesAtOnceWhereNoInspectorStandsOpen() async throws {
    // No main window.
    let store = AppStore(core: try await makeSeededInMemoryCore())
    store.selectedTaskID = "t"
    store.closeInspector(on: .task("t"))
    #expect(store.selectedTaskID == nil)

    // An inspector still sliding in.
    let (sliding, layout) = try await openInspector { $0.selectedTaskID = "t" }
    sliding.closeInspector(on: .task("t"))
    slideHalfwayOut(layout)
    slideAllTheWayOut(layout)
    sliding.selectedTaskID = "u"
    layout.inspectorDidChange(isOpen: true)
    #expect(!layout.inspectorStandsOpen)
    sliding.closeInspector(on: .task("u"))
    #expect(sliding.selectedTaskID == nil)
    #expect(layout.inspectorSubjectClosing == nil)

    // A close asked for in another window that shares the selection.
    let (other, otherLayout) = try await openInspector { $0.selectedTaskID = "t" }
    otherLayout.eventIsInAnotherWindow = { true }
    other.closeInspector(on: .task("t"))
    #expect(other.selectedTaskID == nil)
    #expect(otherLayout.inspectorSubjectClosing == nil)

    // An event the main window's inspector does not show, because the main
    // window shows All Tasks while another window shows the event.
    let event = Self.event("e")
    let (unshown, unshownLayout) = try await openInspector(events: [event]) {
      $0.selectedTaskID = "t"
    }
    unshown.selection = .tasks
    unshown.selectedCalendarEventID = "e"
    unshown.closeInspector(on: .event("e"))
    #expect(unshown.selectedCalendarEventID == nil)
    #expect(unshownLayout.inspectorSubjectClosing == nil)
  }

  private static func event(_ id: String) -> CalendarTimelineEvent {
    CalendarTimelineEvent(
      id: id, title: "Event", source: "Work", editable: true,
      startDate: "2026-06-16", startTime: "09:00", endDate: "2026-06-16", endTime: "10:00",
      allDay: false, location: nil, color: nil, eventType: "event", timezone: nil,
      isRecurring: false)
  }

  @Test(
    "A second click on an event slides its inspector out, and the selection clears even once the event has left the loaded timeline"
  )
  func anEventClosesAfterTheSlide() async throws {
    let event = Self.event("e")
    let (store, layout) = try await openInspector(events: [event]) { store in
      store.selection = .today
      store.toggleEventInspector(event)
    }
    #expect(store.mainInspectorSubject == .event("e"))
    clock.time += 1
    store.toggleEventInspector(event)
    #expect(layout.inspectorSubjectClosing == .event("e"))
    #expect(store.selectedCalendarEventID == "e")
    slideHalfwayOut(layout)
    // Another week loads while the inspector slides out.
    store.calendarTimeline = CalendarTimelineSnapshot(
      from: "2026-06-22", to: "2026-06-28", events: [], truncated: false, nextOffset: nil)
    slideAllTheWayOut(layout)
    #expect(store.selectedCalendarEventID == nil)
  }

  @Test(
    "On a screen too narrow for three columns, the sidebar that comes back as the inspector slides out closes nothing")
  func theSidebarComingBackKeepsTheSubjectOnANarrowScreen() async throws {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    let layout = MainWindowLayout(wait: { _ in try? await Task.sleep(for: .seconds(3_600)) })
    layout.screenDidChange(width: 1_147, inspectorOpen: false)
    layout.windowWidth = 1_147
    layout.sidebarWidth = 180
    layout.windowDidAppear(inspectorOpen: false)
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 966, workspace: 966), showsTask: false)
    store.mainWindowLayout = layout
    store.selectedTaskID = "t"
    layout.inspectorDidChange(isOpen: true)
    #expect(layout.columnVisibility == .detailOnly)
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_147, workspace: 654, inspector: 492, end: 492), showsTask: true)
    #expect(layout.inspectorStandsOpen)

    store.closeInspector(on: .task("t"))
    layout.inspectorDidChange(isOpen: false)
    #expect(layout.columnVisibility == .all)
    // The window reports the sidebar's return with whether the selection
    // asks for the inspector, which it still does.
    #expect(store.isMainInspectorOpen)
    #expect(!layout.sidebarVisibilityDidChange(inspectorOpen: store.isMainInspectorOpen))
    #expect(store.selectedTaskID == "t")
    #expect(layout.inspectorSubjectClosing == .task("t"))
  }

  @Test(
    "On a screen too narrow for three columns, showing the sidebar slides the inspector out still showing its subject")
  func showingTheSidebarOnANarrowScreenSlidesTheInspectorOut() async throws {
    let store = AppStore(core: try await makeSeededInMemoryCore())
    let layout = MainWindowLayout(wait: { _ in try? await Task.sleep(for: .seconds(3_600)) })
    layout.screenDidChange(width: 1_147, inspectorOpen: false)
    layout.windowWidth = 1_147
    layout.sidebarWidth = 180
    layout.windowDidAppear(inspectorOpen: false)
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 966, workspace: 966), showsTask: false)
    store.mainWindowLayout = layout
    store.selectedTaskID = "t"
    layout.inspectorDidChange(isOpen: true)
    #expect(layout.columnVisibility == .detailOnly)
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 1_147, workspace: 654, inspector: 492, end: 492), showsTask: true)
    #expect(layout.inspectorStandsOpen)

    layout.columnVisibility = .all
    store.mainSidebarVisibilityDidChange(in: layout)

    #expect(store.selectedTaskID == "t")
    #expect(layout.inspectorSubjectClosing == .task("t"))
    #expect(layout.inspectorSubjectLeaving == .task("t"))
    #expect(!presents(store, layout))
    layout.inspectorDidChange(isOpen: false)
    layout.workspaceSplitDidLayOut(
      Self.frame(split: 966, workspace: 600, inspector: 200), showsTask: false)
    #expect(store.selectedTaskID == "t")
    layout.workspaceSplitDidLayOut(Self.frame(split: 966, workspace: 966), showsTask: false)
    #expect(store.selectedTaskID == nil)
    #expect(layout.inspectorSubjectClosing == nil)
    #expect(layout.columnVisibility == .all)
  }

  @Test("A subject selected again after another during the slide stays selected")
  func aSubjectSelectedAgainStays() async throws {
    let (store, layout) = try await openInspector { $0.selectedTaskID = "t" }
    store.toggleTaskInspector("t") { store.selectedTaskID = "t" }
    slideHalfwayOut(layout)
    clock.time += 1
    store.toggleTaskInspector("u") { store.selectedTaskID = "u" }
    #expect(layout.inspectorSubjectClosing == nil)
    clock.time += 1
    store.toggleTaskInspector("t") { store.selectedTaskID = "t" }
    #expect(store.selectedTaskID == "t")
    slideAllTheWayOut(layout)
    #expect(store.selectedTaskID == "t")
    #expect(presents(store, layout))
  }

  @Test("Opening the closing subject again, as Return on its row does, keeps it")
  func openingTheClosingSubjectAgainKeepsIt() async throws {
    let (store, layout) = try await openInspector { $0.selectedTaskID = "t" }
    store.closeInspector(on: .task("t"))
    slideHalfwayOut(layout)
    store.selectTaskFromList("t")
    #expect(layout.inspectorSubjectClosing == nil)
    // The inspector shows it all the way out and opens on it again.
    #expect(layout.inspectorSubjectLeaving == .task("t"))
    slideAllTheWayOut(layout)
    #expect(store.selectedTaskID == "t")
    #expect(layout.inspectorSubjectLeaving == nil)
    #expect(presents(store, layout))
  }

  @Test("A selection made in another window that leaves the main inspector's subject as it was keeps the close")
  func aSelectionElsewhereKeepsTheClose() async throws {
    let event = Self.event("e")
    let (store, layout) = try await openInspector(events: [event]) { store in
      store.selection = .tasks
      store.selectedTaskID = "t"
    }
    store.closeInspector(on: .task("t"))
    slideHalfwayOut(layout)
    // The Calendar window opens an event; the main window shows All Tasks.
    store.selectCalendarEvent(event)
    #expect(store.mainInspectorSubject == .task("t"))
    #expect(layout.inspectorSubjectClosing == .task("t"))
    slideAllTheWayOut(layout)
    #expect(store.selectedTaskID == nil)
    #expect(store.selectedCalendarEventID == "e")
  }

  @Test("A close the person did not make leaves nothing to show on the way out")
  func otherClosesShowNothingOnTheWayOut() async throws {
    let (store, layout) = try await openInspector { $0.selectedTaskID = "t" }
    store.dismissOpenInspector()
    layout.inspectorDidChange(isOpen: false)
    #expect(layout.inspectorSubjectLeaving == nil)
    #expect(layout.inspectorIsLeaving)
    store.selectedTaskID = "u"
    #expect(layout.inspectorSubjectLeaving == nil)
    slideAllTheWayOut(layout)
    #expect(!layout.inspectorIsLeaving)
    #expect(presents(store, layout))
  }

  @Test("A save that writes the closing task back as the selection does not keep it")
  func aSaveWritingTheSameTaskBackDoesNotKeepIt() async throws {
    let (store, layout) = try await openInspector { $0.selectedTaskID = "t" }
    store.closeInspector(on: .task("t"))
    slideHalfwayOut(layout)
    // The draft save a field's blur starts re-asserts the task it saved.
    store.selectedTaskID = "t"
    #expect(layout.inspectorSubjectClosing == .task("t"))
    slideAllTheWayOut(layout)
    #expect(store.selectedTaskID == nil)
  }

  @Test("A subject selected while the inspector slides out stays, and the inspector opens again for it")
  func aNewSelectionDuringTheSlideReopens() async throws {
    let (store, layout) = try await openInspector { $0.selectedTaskID = "t" }
    store.closeInspector(on: .task("t"))
    slideHalfwayOut(layout)
    store.selectedTaskID = "u"
    slideAllTheWayOut(layout)
    #expect(store.selectedTaskID == "u")
    #expect(presents(store, layout))
  }

  @Test("A click on the subject on its way out keeps it, and the inspector opens again")
  func aClickOnTheClosingSubjectKeepsIt() async throws {
    let (store, layout) = try await openInspector { $0.selectedTaskID = "t" }
    store.toggleTaskInspector("t") { store.selectedTaskID = "t" }
    #expect(layout.inspectorSubjectClosing == .task("t"))
    slideHalfwayOut(layout)
    // A click within the double-click interval is the second click of a
    // double-click, which keeps the close.
    clock.time += 0.2
    store.toggleTaskInspector("t") { store.selectedTaskID = "t" }
    #expect(layout.inspectorSubjectClosing == .task("t"))
    clock.time += 1
    store.toggleTaskInspector("t") { store.selectedTaskID = "t" }
    #expect(layout.inspectorSubjectClosing == nil)
    slideAllTheWayOut(layout)
    #expect(store.selectedTaskID == "t")
    #expect(presents(store, layout))
  }

  @Test("A close asked for again while one is pending runs once, at the end of the slide")
  func aRepeatedCloseRunsOnce() async throws {
    let (store, layout) = try await openInspector { $0.selectedTaskID = "t" }
    store.closeInspector(on: .task("t"))
    #expect(store.closeOpenInspector())
    #expect(layout.inspectorSubjectClosing == .task("t"))
    slideHalfwayOut(layout)
    #expect(store.selectedTaskID == "t")
    slideAllTheWayOut(layout)
    #expect(store.selectedTaskID == nil)
    #expect(!presents(store, layout))
  }

  @Test(
    "A subject selected during the slide gives the close up, and closing it before the slide is over clears it at once")
  func aSubjectSelectedDuringTheSlideClosesAtOnce() async throws {
    let (store, layout) = try await openInspector { $0.selectedTaskID = "t" }
    store.closeInspector(on: .task("t"))
    slideHalfwayOut(layout)
    store.selectedTaskID = "u"
    #expect(layout.inspectorSubjectClosing == nil)
    #expect(store.closeOpenInspector())
    #expect(store.selectedTaskID == nil)
    slideAllTheWayOut(layout)
    #expect(store.selectedTaskID == nil)
    #expect(!presents(store, layout))
  }

  @Test("A slide out no frame ends runs the close after the allowance")
  func theAllowanceEndsTheSlideAndRunsTheClose() async throws {
    let waits = LayoutWaits()
    let (store, layout) = try await openInspector(waits: waits) { $0.selectedTaskID = "t" }
    // The opening's allowance, which ends nothing once its slide is over.
    #expect(await waits.started(1))
    store.closeInspector(on: .task("t"))
    slideHalfwayOut(layout)
    // The close's own allowance and the slide out's.
    #expect(await waits.started(3))
    #expect(await waits.endNext())
    #expect(await waits.endNext())
    #expect(store.selectedTaskID == "t")
    #expect(await waits.endNext())
    #expect(store.selectedTaskID == nil)
    #expect(layout.inspectorSubjectClosing == nil)
  }

  @Test("A close no slide out follows, as in a window that draws nothing, runs after the allowance")
  func aCloseWithoutASlideRunsAfterTheAllowance() async throws {
    let waits = LayoutWaits()
    let (store, layout) = try await openInspector(waits: waits) { $0.selectedTaskID = "t" }
    #expect(await waits.started(1))
    store.closeInspector(on: .task("t"))
    #expect(await waits.started(2))
    #expect(await waits.endNext())
    #expect(store.selectedTaskID == "t")
    #expect(await waits.endNext())
    #expect(store.selectedTaskID == nil)
    #expect(layout.inspectorSubjectClosing == nil)
  }
}
