import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

private func paletteTask(
  _ title: String, notes: String = "", status: LorvexTask.Status = .open, tags: [String] = []
) -> LorvexTask {
  LorvexTask(
    id: title, title: title, notes: notes, aiNotes: nil, priority: .p2, status: status, dueDate: nil,
    estimatedMinutes: nil, tags: tags)
}

private func paletteList(_ name: String) -> LorvexList {
  LorvexList(
    id: name, name: name, color: nil, icon: nil, description: nil, openCount: 0, totalCount: 0,
    updatedAt: "2026-09-29T00:00:00Z")
}

/// 2026-09-22 is a Tuesday: weekday 3 in the Gregorian convention.
private func preview(_ line: String) -> LorvexCapturePreview {
  LorvexCapturePreview(
    parse: LorvexCaptureParser.parse(
      line, lists: [.init(id: "l1", name: "Offsite")], todayWeekday: 3, today: "2026-09-22",
      languages: ["en-US", "zh-Hans"]),
    logicalDay: "2026-09-22")
}

/// What Return does with a typed line: the first row of the palette it opens.
struct CommandPaletteIntentTests {
  private func groups(
    _ line: String, _ tasks: [LorvexTask], lists: [LorvexList] = []
  ) -> [CommandPaletteGroup] {
    CommandPaletteResults.groups(query: line, tasks: tasks, lists: lists, capturePreview: preview)
  }

  private func creates(_ line: String, _ tasks: [LorvexTask], lists: [LorvexList] = []) -> Bool {
    groups(line, tasks, lists: lists).first?.isNewTask ?? false
  }

  @Test("A search opens its best match, and New Task closes the list")
  func aSearchLeadsWithItsMatches() {
    let found = groups("offsite", [paletteTask("Book the offsite venue"), paletteTask("Pick the offsite dates")])
    #expect(found.map(\.title) == ["Tasks", "New Task"])
    #expect(found.first?.results.first?.localizedTitle == "Book the offsite venue")
  }

  @Test("A line that finds nothing is a new task, however short")
  func aLineThatFindsNothingIsANewTask() {
    #expect(creates("fig", [paletteTask("Buy milk")]))
    #expect(creates("Repot the fig tree", []))
  }

  @Test(
    "A detail capture reads out of the line makes it a new task even beside matches",
    arguments: [
      "offsite venue tomorrow", "offsite venue 3pm", "offsite venue 20 min", "offsite venue every monday",
      "venue #Offsite", "offsite venue p1", "offsite venue #menu",
    ])
  func aDetailMakesANewTask(line: String) {
    let everyWord = paletteTask(
      "Venue", notes: "offsite tomorrow 3pm 20 min every monday p1 #Offsite #menu")
    #expect(!preview(line).words.isEmpty)
    #expect(creates(line, [everyWord]))
  }

  @Test("A title that holds the whole line opens, though a word in it reads as a repeat or a day")
  func aTitleTypedWholeOpens() {
    #expect(!preview("weekly review").words.isEmpty || !preview("review friday").words.isEmpty)
    #expect(!creates("weekly review", [paletteTask("Weekly review with Dana")]))
    #expect(!creates("review friday", [paletteTask("Review Friday agenda")]))
  }

  @Test("A sentence whose words are only spread over the notes is a new task")
  func aSentenceMatchedOnlyInNotesIsANewTask() {
    let notes = paletteTask("Pick the offsite dates", notes: "Check the team calendar and set the week with Sam.")
    let found = groups("set the calendar with the team", [notes])
    #expect(found.map(\.title) == ["New Task", "Tasks"])
    // One or two words are a search wherever they are found.
    #expect(!creates("calendar", [notes]))
    #expect(!creates("team calendar", [notes]))
  }

  @Test("A sentence whose words are all in one title is a search, in any order")
  func aSentenceMatchedInATitleOpens() {
    #expect(!creates("venue offsite the", [paletteTask("Book the offsite venue")]))
  }

  @Test("A sentence in a script without spaces finds only text that holds it whole")
  func aLineWithoutSpaces() {
    #expect(creates("明天和设计团队开会", [paletteTask("设计团队周会")]))
    #expect(!creates("设计团队", [paletteTask("设计团队周会")]))
  }

  @Test("Writing a finished task's title again is a new task, and the finished one is still listed")
  func aFinishedTitleTypedAgain() {
    let done = paletteTask("Buy milk", status: .completed)
    let found = groups("buy milk", [done])
    #expect(found.map(\.title) == ["New Task", "Tasks"])
    #expect(!creates("milk", [done]))
    #expect(!creates("buy milk", [done, paletteTask("Buy milk and bread")]))
  }

  @Test("Places the line begins lead, and places that hold it inside a word follow the tasks")
  func placesLeadOnlyWhenTheLineBeginsThem() {
    let tasks = [paletteTask("Native ads plan")]
    #expect(
      groups("nat", tasks, lists: [paletteList("Apple Native")]).map(\.title) == ["Lists", "Tasks", "New Task"])
    #expect(
      groups("ative", tasks, lists: [paletteList("Apple Native")]).map(\.title) == ["Tasks", "Lists", "New Task"])
  }

  @Test("A place whose name only holds the line never comes before one it begins")
  func begunPlacesComeFirst() {
    #expect(groups("al", []).first?.results.map(\.localizedTitle).first == "Go to All Tasks")
    #expect(
      groups("le", [], lists: [paletteList("Learning")]).prefix(2).map(\.title) == ["Lists", "Navigation"])
  }
}
