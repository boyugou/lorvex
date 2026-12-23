import Foundation
import Testing

// The month grid's chips and day cells carry the same right-click menus as the
// week grid's blocks: an event's Open Details, Edit and Delete, a task's shared
// task menu, and, on a day cell, Create Event for that day.

private func source(_ path: String) throws -> String {
  let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
  return try String(contentsOf: root.appending(path: path), encoding: .utf8)
}

@Test
func monthChipsCarryTheSharedEventAndTaskMenus() throws {
  let cell = try source("Sources/LorvexApple/Views/CalendarMonthGridDayCell.swift")
  #expect(cell.contains("CalendarEventContextMenu("))
  #expect(cell.contains("event: event, select: onSelectEvent, edit: onEditEvent"))
  #expect(cell.contains("requestDelete: onDeleteEvent"))
  // An untimed and a timed task are one control, which opens the shared task menu.
  #expect(cell.contains(".contextMenu { WorkspaceTaskContextMenu(store: store, task: task) }"))
  #expect(cell.components(separatedBy: "      taskButton(\n").count == 3)
}

@Test
func aMonthDayCellCreatesAnEventFromItsMenuAndItsVoiceOverActions() throws {
  let cell = try source("Sources/LorvexApple/Views/CalendarMonthGridDayCell.swift")
  #expect(cell.contains("Button(Self.createEventTitle, systemImage: \"plus\", action: onCreateEvent)"))
  #expect(cell.contains(".accessibilityAction(named: Text(Self.createEventTitle), onCreateEvent)"))
  #expect(cell.contains("\"calendar.create_event\""))

  let grid = try source("Sources/LorvexApple/Views/CalendarMonthGridView.swift")
  #expect(grid.contains("onCreateEvent: { createEvent(day.date) }"))
  #expect(grid.contains("onEditEvent: editEvent"))
  #expect(grid.contains("onDeleteEvent: requestDeleteEvent"))
}

@Test
func theWorkspaceStartsAMonthDayEventTodayAtTheNextHourAndElsewhereAtNineAM() throws {
  let workspace = try source("Sources/LorvexApple/Views/CalendarWorkspaceView.swift")
  let month = try #require(workspace.range(of: "CalendarMonthGridView("))
  let call = workspace[month.upperBound...].prefix(520)
  #expect(call.contains("editEvent: { eventActions.beginEditing($0, store: store) }"))
  #expect(call.contains("requestDeleteEvent: { eventActions.requestDelete($0) }"))
  #expect(call.contains("createEvent: { createEvent(on: $0) }"))

  let create = try #require(workspace.range(of: "private func createEvent(on day: Date)"))
  let body = workspace[create.upperBound...].prefix(380)
  #expect(body.contains("calendar.isDate(day, inSameDayAs: logicalTodayAnchor)"))
  #expect(body.contains("eventActions.beginCreating(store: store)"))
  #expect(body.contains("eventActions.activeSheet = store.newCalendarEventDraft("))
  #expect(body.contains("date: day, minutes: 9 * 60, dayCalendar: calendar"))
}

@Test
func theWeekGridEventBlocksShareTheEventMenuWithTheMonthGrid() throws {
  let block = try source("Sources/LorvexApple/Views/CalendarWeekGridEventBlock.swift")
  #expect(block.contains("CalendarEventContextMenu("))
  #expect(block.contains("event: block.event, select: selectEvent, edit: editEvent"))
  #expect(!block.contains("func eventBlockContextMenu"))

  let menu = try source("Sources/LorvexApple/Views/CalendarEventContextMenu.swift")
  #expect(menu.contains("if event.editable {"))
  #expect(menu.contains("\"calendar.event.open_details\""))
}

@Test
func theWeekGridTaskBlocksAndPillsShareTheTaskMenu() throws {
  let chrome = try source("Sources/LorvexApple/Views/CalendarWeekGridChrome.swift")
  let menu = try #require(chrome.range(of: "func taskContextMenu("))
  let body = chrome[menu.upperBound...].prefix(700)
  #expect(body.contains("planLaterButtons(for: task, from: day)"))
  #expect(body.contains("WorkspaceTaskContextMenu(store: store, task: task)"))
  #expect(chrome.contains(".contextMenu { taskContextMenu(for: task, isDone: isDone, from: day.date) }"))

  let block = try source("Sources/LorvexApple/Views/CalendarWeekGridTaskBlock.swift")
  #expect(
    block.contains(".contextMenu { taskContextMenu(for: block.task, isDone: block.isDone, from: day.date) }"))
}

@Test
func theWeekGridAllDayPillsShareTheEventMenu() throws {
  let chrome = try source("Sources/LorvexApple/Views/CalendarWeekGridChrome.swift")
  let pill = try #require(chrome.range(of: "private func allDayEventPill("))
  let body = chrome[pill.upperBound...].prefix(1_100)
  #expect(body.contains("CalendarEventContextMenu("))
  #expect(body.contains("event: event, select: selectEvent, edit: editEvent, requestDelete: requestDeleteEvent"))
}

@Test
func todaysScheduleEventRowsShareTheEventMenuThroughTheMainWindowActions() throws {
  let schedule = try source("Sources/LorvexApple/Views/TodayScheduleSection.swift")
  #expect(schedule.contains("@Environment(\\.mainCalendarEventActions) private var eventActions"))
  let row = try #require(schedule.range(of: "TodayEventRow("))
  let body = schedule[row.upperBound...].prefix(900)
  #expect(body.contains("if let eventActions {"))
  #expect(body.contains("CalendarEventContextMenu("))
  #expect(body.contains("event: event, select: store.showEventInToday"))
  #expect(body.contains("edit: { editEvent($0, using: eventActions) }"))
  #expect(body.contains("requestDelete: eventActions.requestDelete"))

  // Editing from the menu closes an open task first: the inspector shows one subject.
  let edit = try #require(schedule.range(of: "private func editEvent("))
  let editBody = schedule[edit.upperBound...].prefix(220)
  #expect(editBody.contains("store.selectedTaskID = nil"))
  #expect(editBody.contains("actions.beginEditing(event, store: store)"))

  // The window hands Today's rows the same actions its sheet and dialogs present.
  let content = try source("Sources/LorvexApple/Views/ContentView.swift")
  let host = try #require(content.range(of: ".calendarEventActions(eventActions, store: store)"))
  #expect(content[host.upperBound...].prefix(80).contains(".environment(\\.mainCalendarEventActions, eventActions)"))
}
