import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

private func makeTask(
  id: String, title: String, notes: String = "", aiNotes: String? = nil, tags: [String] = []
) -> LorvexTask {
  LorvexTask(
    id: id,
    title: title,
    notes: notes,
    aiNotes: aiNotes,
    priority: .p2,
    status: .open,
    dueDate: nil,
    estimatedMinutes: nil,
    tags: tags
  )
}

private func makeList(id: String, name: String) -> LorvexList {
  LorvexList(
    id: id, name: name, color: "#0A84FF", icon: "folder", description: nil,
    openCount: 0, totalCount: 0, updatedAt: "2026-09-29T00:00:00Z")
}

@Test
func emptyQueryListsAllNavigationAndActionsWithoutTasksOrCapture() {
  let groups = CommandPaletteResults.groups(
    query: "   ",
    tasks: [makeTask(id: "1", title: "Write report")]
  )
  let titles = groups.map(\.title)
  #expect(titles == ["Navigation", "Actions"])

  let nav = groups.first { $0.title == "Navigation" }?.results ?? []
  #expect(nav.count == SidebarSelection.mainNavigationItems.count)
  #expect(nav.first == .navigate(.today))

  let actions = groups.first { $0.title == "Actions" }?.results ?? []
  #expect(actions.count == AppCommand.allCases.count)
}

@Test
func aQueryLeadsWithTheTasksItMatchesAndClosesWithNewTask() {
  let tasks = [
    makeTask(id: "1", title: "Write report"),
    makeTask(id: "2", title: "Buy milk"),
    makeTask(id: "3", title: "Report to manager", tags: ["work"]),
  ]
  let groups = CommandPaletteResults.groups(query: "report", tasks: tasks)

  #expect(groups.map(\.title) == ["Tasks", "New Task"])
  #expect(groups.first?.results == [.openTask(tasks[0]), .openTask(tasks[2])])
  #expect(groups.last?.results == [.createTask(line: "report", preview: .empty)])
}

@Test
func aTaskWhoseOnlyMatchIsItsAssistantContextIsListed() {
  let tasks = [
    makeTask(id: "1", title: "Plan trip", aiNotes: "Prefers morning flights"),
    makeTask(id: "2", title: "Buy milk"),
  ]
  let groups = CommandPaletteResults.groups(query: "flights", tasks: tasks)
  let taskGroup = groups.first { $0.title == "Tasks" }?.results ?? []
  #expect(taskGroup == [.openTask(tasks[0], excerpt: tasks[0].searchMatch(for: "flights"))])
}

@Test
func aTaskResultQuotesWhereTheQueryMatchedWhenItsTitleDoesNot() {
  let tasks = [
    makeTask(id: "1", title: "Quarterly planning", notes: "Call Dana about the budget review"),
    makeTask(id: "2", title: "Review the budget", notes: "Budget numbers are in the sheet"),
    makeTask(id: "3", title: "Errands", tags: ["budget"]),
  ]
  let groups = CommandPaletteResults.groups(query: "budget", tasks: tasks)
  let taskGroup = groups.first { $0.title == "Tasks" }?.results ?? []
  let excerpts = taskGroup.map { result -> LorvexTaskSearchMatch? in
    if case .openTask(_, _, _, _, let excerpt) = result { return excerpt }
    return nil
  }
  #expect(excerpts.count == 3)
  #expect(excerpts[0]?.field == .notes)
  #expect(excerpts[0]?.text == "Call Dana about the budget review")
  #expect(excerpts[1] == nil)
  // The palette row shows no tags, so a tag match is quoted too.
  #expect(excerpts[2]?.field == .tags)
}

@Test
func taskMatchesAreCappedAtTheResultLimit() {
  let tasks = (0..<20).map { makeTask(id: "\($0)", title: "alpha task \($0)") }
  let groups = CommandPaletteResults.groups(query: "alpha", tasks: tasks)
  let taskGroup = groups.first { $0.title == "Tasks" }?.results ?? []
  #expect(taskGroup.count == CommandPaletteResults.taskResultLimit)
}

// 2026-09-22 is a Tuesday: weekday 3 in the Gregorian convention.
private func capturePreview(_ line: String) -> LorvexCapturePreview {
  LorvexCapturePreview(
    parse: LorvexCaptureParser.parse(
      line, lists: [], todayWeekday: 3, today: "2026-09-22", languages: ["en-US"]),
    logicalDay: "2026-09-22")
}

@Test
func theNewTaskRowNamesTheTitleAndDetailsTheLineWillCreate() throws {
  let groups = CommandPaletteResults.groups(
    query: "Call mom tomorrow 5pm", tasks: [], capturePreview: capturePreview)
  let capture = try #require(groups.first?.results.first)

  guard case .createTask(let line, let preview) = capture else {
    Issue.record("expected a capture row, got \(capture)")
    return
  }
  // The row creates what the line reads as: the title without its details,
  // and the details as words, the same ones the quick-add rows show.
  #expect(groups.first?.results.last == .createOriginalTitle(line))
  #expect(line == "Call mom tomorrow 5pm")
  #expect(preview.title == "Call mom")
  #expect(preview.words.map(\.id) == ["when", "time"])
  #expect(capture.localizedTitle.contains("“Call mom”"))
  #expect(!capture.localizedTitle.contains("tomorrow"))
}

@Test
func aPlainTitleKeepsItsTypedTextInTheNewTaskRow() throws {
  let groups = CommandPaletteResults.groups(
    query: "Write report", tasks: [], capturePreview: capturePreview)
  let capture = try #require(groups.first?.results.first)

  #expect(capture == .createTask(line: "Write report", preview: .empty))
  #expect(capture.localizedTitle.contains("“Write report”"))
}

@Test
func aPastedLineBreakReadsAsASpaceInTheNewTaskRow() throws {
  let groups = CommandPaletteResults.groups(
    query: "Write report\nfor Maya\n", tasks: [], capturePreview: capturePreview)
  let capture = try #require(groups.first?.results.first)

  let title = capture.localizedTitle
  let hasBreak = title.contains(where: \.isNewline)
  #expect(title.contains("“Write report for Maya”"))
  #expect(!hasBreak)
}

@Test
func navigationFiltersByDestinationTitle() {
  let groups = CommandPaletteResults.groups(query: "calendar", tasks: [])
  let nav = groups.first { $0.title == "Navigation" }?.results ?? []
  #expect(nav == [.navigate(.calendar)])
  // No task matches and no task group when the pool is empty.
  #expect(!groups.contains { $0.title == "Tasks" })
}

@Test(arguments: ["activity", "Assistant Act"])
func assistantActivityIsFoundByItsName(query: String) {
  let groups = CommandPaletteResults.groups(query: query, tasks: [])
  #expect(CommandPaletteResults.flatResults(groups).first == .openWindow(.assistantActivity))
}

@Test
func flatResultsConcatenatesEveryGroupInOrder() {
  let task = makeTask(id: "1", title: "Write report")
  let groups = CommandPaletteResults.groups(query: "report", tasks: [task])
  let flat = CommandPaletteResults.flatResults(groups)
  #expect(flat == [.openTask(task), .createTask(line: "report", preview: .empty)])
}

@Test
func taskSubtitleNamesTheListDueDayAndAnUnusualStatus() {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
  let now = Date(timeIntervalSince1970: 1_790_000_000)
  let names = ["l1": "Apple Native"]

  let plain = makeTask(id: "1", title: "Write report")
  #expect(CommandPaletteResults.taskSubtitle(plain, listNames: names, now: now, timeZone: calendar.timeZone) == nil)

  var filed = makeTask(id: "2", title: "Ship")
  filed.listID = "l1"
  filed.dueDate = now
  #expect(
    CommandPaletteResults.taskSubtitle(filed, listNames: names, now: now, timeZone: calendar.timeZone)
      == "Apple Native · Due today")

  // The row draws this one as a date beside a red flag.
  filed.dueDate = now.addingTimeInterval(-20 * 86_400)
  #expect(
    CommandPaletteResults.taskSubtitle(filed, listNames: names, now: now, timeZone: calendar.timeZone)
      == "Apple Native · overdue 20 days ago")
  filed.dueDate = now

  filed.status = .inProgress
  #expect(
    CommandPaletteResults.taskSubtitle(filed, listNames: names, now: now, timeZone: calendar.timeZone)
      == "Apple Native · Due today · Started")

  // A finished task says so instead of when it was due.
  filed.status = .completed
  #expect(
    CommandPaletteResults.taskSubtitle(filed, listNames: names, now: now, timeZone: calendar.timeZone)
      == "Apple Native · Completed")
}

@Test
func aTaskSaysWhatItSaysInEveryTaskRowUntilItIsFinished() throws {
  let zone = try #require(TimeZone(secondsFromGMT: 0))
  // 2026-09-21, a Monday.
  let now = Date(timeIntervalSince1970: 1_790_000_000)
  func kinds(_ task: LorvexTask) -> [LorvexTaskFact.Kind] {
    CommandPaletteResults.taskFacts(task, now: now, timeZone: zone).map(\.kind)
  }

  var task = makeTask(id: "1", title: "Ship")
  #expect(kinds(task).isEmpty)
  #expect(CommandPaletteResults.taskLabels(task).isEmpty)

  task.dueDate = try #require(PlannedDayBridge.storageDate(forLogicalDay: "2026-09-18"))
  task.plannedDate = try #require(PlannedDayBridge.storageDate(forLogicalDay: "2026-09-22"))
  task.delegation = LorvexTaskDelegation(state: .assistant)
  task.status = .inProgress
  #expect(kinds(task) == [.started, .handoff, .planned, .due])
  #expect(CommandPaletteResults.taskLabels(task).isEmpty)

  // The palette mixes finished and set-aside tasks with open work, so a word
  // tells them apart.
  task.status = .someday
  #expect(CommandPaletteResults.taskLabels(task) == [LorvexTask.Status.someday.localizedName])
  task.status = .completed
  #expect(kinds(task).isEmpty)
  #expect(CommandPaletteResults.taskLabels(task) == [LorvexTask.Status.completed.localizedName])
}

@Test
func archivedListsNameTheirTasksButAreNotOfferedAsPlaces() {
  var archived = makeList(id: "old", name: "Old Projects")
  archived.archivedAt = "2026-09-01T00:00:00Z"
  var task = makeTask(id: "1", title: "Old report")
  task.listID = "old"
  let groups = CommandPaletteResults.groups(query: "old", tasks: [task], lists: [archived])
  #expect(!groups.contains { $0.title == "Lists" })
  let taskGroup = groups.first { $0.title == "Tasks" }?.results ?? []
  guard case .openTask(_, _, let subtitle, let label, _) = taskGroup.first else {
    Issue.record("expected the task")
    return
  }
  #expect(label?.name == "Old Projects")
  #expect(subtitle == "Old Projects")
}

/// Return runs the first row, so a query that starts a destination's name is a
/// jump there rather than a task that shares the word.
@Test
func queryThatBeginsADestinationLeadsWithTheJump() {
  let groups = CommandPaletteResults.groups(
    query: "hab", tasks: [makeTask(id: "1", title: "Habit tracker idea")])
  #expect(groups.map(\.title) == ["Navigation", "Tasks", "New Task"])
  #expect(CommandPaletteResults.flatResults(groups).first == .navigate(.habits))
}

@Test
func listsMatchByNameAndLeadWhenTheQueryBeginsOneOfItsWords() {
  let lists = [makeList(id: "l1", name: "Groceries"), makeList(id: "l2", name: "Apple Native")]
  let groups = CommandPaletteResults.groups(query: "nat", tasks: [], lists: lists)
  #expect(groups.first?.title == "Lists")
  #expect(
    groups.first?.results == [
      .openList(id: "l2", name: "Apple Native", icon: "folder", colorHex: "#0A84FF")
    ])
  #expect(groups.last?.title == "New Task")
}

@Test
func queryInsideANameLeadsWithTheListWhenNothingElseMatches() {
  let groups = CommandPaletteResults.groups(
    query: "ple", tasks: [], lists: [makeList(id: "l1", name: "Apple Native")])
  #expect(groups.map(\.title) == ["Lists", "New Task"])
}

@Test
func listsAppearOnlyForATypedQuery() {
  let groups = CommandPaletteResults.groups(
    query: "  ", tasks: [], lists: [makeList(id: "l1", name: "Apple Native")])
  #expect(!groups.contains { $0.title == "Lists" })
}

@Test
func beginsNameOrWordIgnoresCaseAndDiacritics() {
  #expect(CommandPaletteResults.beginsNameOrWord("Habits", query: "HAB"))
  #expect(CommandPaletteResults.beginsNameOrWord("Apple Native", query: "nat"))
  #expect(CommandPaletteResults.beginsNameOrWord("Café Notes", query: "cafe"))
  #expect(!CommandPaletteResults.beginsNameOrWord("Apple Native", query: "tive"))
}

@Test
func finishedTaskRowsLeadWithACheck() {
  var done = makeTask(id: "1", title: "Report draft")
  done.status = .completed
  let open = makeTask(id: "2", title: "Report review")
  let groups = CommandPaletteResults.groups(query: "report", tasks: [done, open])
  let tasks = groups.first { $0.title == "Tasks" }?.results ?? []
  #expect(tasks.map(\.systemImage) == ["checkmark.circle", "circle"])
}
