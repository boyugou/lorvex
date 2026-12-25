import Foundation
import LorvexCore
import SwiftUI
import Testing

/// What a row says under a task's title, on every surface.
@Suite("Task facts")
struct LorvexTaskFactsTests {
  private let zone = TimeZone.gmt
  private let words = LorvexTaskFactWords(
    started: "Started", blocked: "Blocked", handoff: { $0 == .withAssistant ? "With assistant" : "Assistant replied" },
    hiddenUntil: { "Hidden until \($0)" })

  private func day(_ key: String) throws -> Date {
    try #require(LorvexDateFormatters.ymdUTC.date(from: key))
  }

  private func task(
    _ status: LorvexTask.Status = .open, due: Date? = nil, planned: Date? = nil
  ) -> LorvexTask {
    LorvexTask(
      id: "t", title: "Book the venue", notes: "", priority: .p1, status: status, dueDate: due,
      plannedDate: planned, estimatedMinutes: nil, tags: [])
  }

  @Test("A checklist stays in step with edits and never impersonates the task's completion")
  func checklist() throws {
    let today = try day("2026-12-24")
    var row = task(due: today)
    func facts(featured: Bool = false) -> [LorvexTaskFact] {
      LorvexTaskFact.row(
        row, plan: nil, words: words, list: "Work", isFeatured: featured, now: today, timeZone: zone)
    }
    #expect(facts().map(\.kind) == [.due, .list])
    row.checklistItems = [
      .init(id: "a", taskID: row.id, position: 0, text: "Review", completedAt: nil),
      .init(id: "b", taskID: row.id, position: 1, text: "Send", completedAt: nil),
    ]
    #expect(facts(featured: true).map(\.kind) == [.due, .checklist, .list])
    #expect(facts()[1].text == "0/2")
    row.checklistItems[0].completedAt = "2026-12-24T10:00:00Z"
    #expect(facts()[1].text == "1/2")
    #expect(facts()[1].tone == .quiet)
    #expect(taskAccessibilityLabel(row, timeZone: zone).contains("Checklist, 1 of 2 completed"))
    row.status = .inProgress
    #expect(!facts(featured: true).contains { $0.kind == .checklist })
    #expect(!taskAccessibilityLabel(row, timeZone: zone, isFeatured: true).contains("Checklist"))
    #expect(facts().contains { $0.kind == .checklist && $0.text == "1/2" })
    row.delegation = .init(state: .returned)
    #expect(facts(featured: true).contains { $0.kind == .checklist && $0.text == "1/2" })
    row.delegation = nil
    row.checklistItems[1].completedAt = "2026-12-24T10:01:00Z"
    #expect(facts(featured: true).contains { $0.kind == .checklist && $0.text == "2/2" })
    for status in [LorvexTask.Status.completed, .cancelled] {
      row.status = status
      #expect(!facts().contains { $0.kind == .checklist })
      #expect(!taskAccessibilityLabel(row, timeZone: zone).contains("Checklist"))
    }
  }

  @Test("A deadline counts back for a week, names the days ahead, and is urgent only while work is left")
  func deadlines() throws {
    let today = try day("2026-12-22")
    let expected: [(String, String, LorvexTaskFact.Tone)] = [
      ("2026-12-10", "Due Dec 10", .overdue), ("2026-12-16", "Due 6 days ago", .overdue),
      ("2026-12-20", "Due 2 days ago", .overdue), ("2026-12-21", "Due yesterday", .overdue),
      ("2026-12-22", "Due today", .dueSoon), ("2026-12-23", "Due tomorrow", .dueSoon),
      ("2026-12-24", "Due Thursday", .quiet), ("2026-12-28", "Due Monday", .quiet),
      ("2026-12-29", "Due Dec 29", .quiet), ("2027-01-04", "Due Jan 4, 2027", .quiet),
    ]
    for (key, text, tone) in expected {
      let fact = try #require(LorvexTaskFact.due(day(key), isActive: true, now: today, timeZone: zone))
      #expect(fact.text == text)
      #expect(fact.tone == tone)
      #expect(fact.symbol == (tone == .overdue ? "flag.fill" : "flag"))
      let done = try #require(LorvexTaskFact.due(day(key), isActive: false, now: today, timeZone: zone))
      #expect(done.text == text && done.tone == .quiet && done.symbol == "flag")
    }
    #expect(LorvexTaskFact.due(nil, isActive: true, now: today, timeZone: zone) == nil)
  }

  @Test("The deadline counts from today in the product time zone")
  func productZone() throws {
    // UTC+14 and UTC-11: 25 hours apart, so never on the same day.
    let kiritimati = try #require(TimeZone(identifier: "Pacific/Kiritimati"))
    let pagoPago = try #require(TimeZone(identifier: "Pacific/Pago_Pago"))
    let now = try #require(ISO8601DateFormatter().date(from: "2026-12-22T10:30:00Z"))
    let due = try day("2026-12-23")
    #expect(LorvexTaskFact.due(due, isActive: true, now: now, timeZone: kiritimati)?.text == "Due today")
    #expect(LorvexTaskFact.due(due, isActive: true, now: now, timeZone: pagoPago)?.text != "Due today")
  }

  @Test("A row says why it looks the way it does, then when, then where")
  func order() throws {
    let today = try day("2026-12-22")
    var row = task(.inProgress, due: try day("2026-12-23"), planned: try day("2026-12-21"))
    row.plannedTime = 540..<585
    let plan = LorvexTaskRowPlan(row, now: today, timeZone: zone, dayInHeading: "2026-12-22")
    let facts = LorvexTaskFact.row(
      row, plan: plan, words: words, isBlocked: true, timeLabel: "Until 12:30 PM", timeIsRunning: true,
      pushedLabel: "Pushed 3 times", list: "Travel", now: today, timeZone: zone)
    #expect(facts.map(\.kind) == [.started, .blocked, .time, .planned, .pushed, .due, .list])
    #expect(Set(facts.map(\.symbol)).count == facts.count, "every fact has a symbol of its own")
    #expect(facts[2].tone == .accent)
    #expect(facts[3].text?.hasPrefix("Yesterday · ") == true)
    #expect(LorvexTaskFact.row(task(), plan: nil, words: words, timeZone: zone).isEmpty)

    row = task()
    row.recurrence = TaskRecurrenceRule(freq: .weekly)
    #expect(
      LorvexTaskFact.row(row, plan: nil, words: words, list: "Travel", timeZone: zone).map(\.kind) == [.list, .repeats])
  }

  @Test("Under a heading that names the day, a saved time is all a plan adds")
  func plannedUnderItsHeading() throws {
    let today = try day("2026-12-22")
    var row = task(planned: today)
    #expect(LorvexTaskRowPlan(row, now: today, timeZone: zone, dayInHeading: "2026-12-22") == nil)
    row.plannedTime = 540..<585
    let plan = try #require(LorvexTaskRowPlan(row, now: today, timeZone: zone, dayInHeading: "2026-12-22"))
    #expect(
      LorvexTaskFact.planned(plan)
        == LorvexTaskFact(
          .planned, symbol: "clock", text: lorvexClockRangeLabel(startMinutes: 540, endMinutes: 585)))
    let elsewhere = try #require(LorvexTaskRowPlan(row, now: today, timeZone: zone))
    #expect(LorvexTaskFact.planned(elsewhere).symbol == "calendar")
    #expect(elsewhere.rowWork.hasPrefix("Today · "))
  }

  @Test("A task planned for the day it is due names that day once")
  func plannedForItsDeadline() throws {
    let today = try day("2026-12-22")
    let yesterday = try day("2026-12-21")
    var row = task(due: yesterday, planned: yesterday)
    func facts() -> [LorvexTaskFact] {
      LorvexTaskFact.row(
        row, plan: LorvexTaskRowPlan(row, now: today, timeZone: zone), words: words, now: today, timeZone: zone)
    }
    #expect(facts().map(\.text) == ["Due yesterday"])
    row.plannedTime = 540..<585
    #expect(facts().map(\.kind) == [.planned, .due])
    #expect(facts().map(\.text) == [lorvexClockRangeLabel(startMinutes: 540, endMinutes: 585), "Due yesterday"])
    #expect(facts().map(\.symbol) == ["clock", "flag.fill"])
  }

  @Test("A completed task says the day it was completed in place of its plan and deadline")
  func completed() throws {
    let now = try #require(ISO8601DateFormatter().date(from: "2026-12-22T10:30:00Z"))
    var row = task(.completed, due: try day("2026-12-24"), planned: try day("2026-12-20"))
    func facts(in zone: TimeZone = .gmt, heading: String? = nil) -> [String?] {
      LorvexTaskFact.row(
        row, plan: LorvexTaskRowPlan(row, now: now, timeZone: zone), words: words, dayInHeading: heading, now: now,
        timeZone: zone
      ).map(\.text)
    }
    row.completedAt = "2026-12-21T23:30:00.000Z"
    #expect(facts() == ["Yesterday"])
    #expect(LorvexTaskFact.finished(row, now: now, timeZone: zone)?.symbol == "checkmark")
    #expect(facts(in: try #require(TimeZone(identifier: "Asia/Tokyo"))) == ["Today"])
    #expect(facts(heading: "2026-12-21").isEmpty, "the heading names the day")
    row.completedAt = "2026-12-03T09:00:00.000Z"
    #expect(facts() == ["Dec 3"])
    #expect(row.completionLabel(timeZone: zone)?.hasPrefix("Completed · Dec 3, 2026") == true)
    #expect(taskAccessibilityLabel(row, timeZone: zone).hasPrefix("Book the venue: High priority, Completed, Dec 3"))

    row.completedAt = nil
    #expect(facts() == ["Dec 20", "Due Thursday"])
    row.status = .open
    #expect(row.completionLabel(timeZone: zone) == nil)
  }

  @Test("A hide-until day is said while the task is unfinished")
  func hiddenUntil() throws {
    let today = try day("2026-12-22")
    var row = task()
    row.availableFrom = try day("2026-12-28")
    func kinds() -> [LorvexTaskFact.Kind] {
      LorvexTaskFact.row(row, plan: nil, words: words, now: today, timeZone: zone).map(\.kind)
    }
    #expect(kinds() == [.hidden])
    row.status = .completed
    #expect(kinds().isEmpty)
  }

  @Test("A review says where unfinished work has moved, and a finished task's deadline is no longer urgent")
  func review() {
    func facts(
      status: String = "open", due: String = "2026-12-21", planned: String?, tomorrow: String? = "2026-12-23"
    ) -> [LorvexTaskFact] {
      ReviewTaskSummary(
        id: "t", title: "Book the venue", status: status, deferCount: 0, dueDate: due, plannedDate: planned
      ).facts(today: "2026-12-22", tomorrow: tomorrow)
    }
    let overdue = LorvexTaskFact(.due, symbol: "flag.fill", text: "Due yesterday", tone: .overdue)
    #expect(facts(planned: nil) == [overdue])
    #expect(facts(planned: "2026-12-22") == [overdue], "today's plan is why the task is on the page")
    #expect(
      facts(planned: "2026-12-23") == [LorvexTaskFact(.planned, symbol: "calendar", text: "Tomorrow"), overdue])
    #expect(facts(planned: "2026-12-23", tomorrow: nil) == [overdue])
    #expect(facts(due: "2026-12-23", planned: "2026-12-23").map(\.text) == ["Due tomorrow"])
    #expect(facts(status: "completed", planned: nil).map(\.tone) == [.quiet])
  }

  @Test("A task another one waits on says that it is started and when it is due, until it is done")
  func dependencies() throws {
    let today = try day("2026-12-22")
    func kinds(_ task: LorvexTask) -> [LorvexTaskFact.Kind] {
      LorvexTaskFact.dependency(task, words: words, now: today, timeZone: zone).map(\.kind)
    }
    #expect(kinds(task()).isEmpty)
    #expect(kinds(task(.inProgress)) == [.started])
    #expect(kinds(task(.inProgress, due: today)) == [.started, .due])
    #expect(kinds(task(.completed, due: today)).isEmpty)
    #expect(taskDependencyAccessibilityValue(task(), timeZone: zone) == "Open")
  }
}

@MainActor
@Suite("The facts line in tight rows")
struct LorvexTaskFactsLineTests {
  private let time = LorvexTaskFact.time("10:55 AM – 11:55 AM")
  private let due = LorvexTaskFact(.due, symbol: "flag", text: "Due tomorrow", tone: .dueSoon)

  private func measure(_ view: some View, width: CGFloat) throws -> CGSize {
    let renderer = ImageRenderer(content: view)
    renderer.proposedSize = .init(width: width, height: nil)
    return try #require(renderer.nsImage?.size)
  }

  @Test("Facts take a second line before one is cut")
  func factsWrapWhole() throws {
    let line = LorvexTaskFactsLine([time, due, .repeats])
    let wide = try measure(line, width: 500)
    let narrow = try measure(line, width: 155)
    #expect(narrow.width <= 155)
    #expect(narrow.height > wide.height * 1.5)
  }

  @Test("A checklist wraps with its count before the deadline or title has to give up space")
  func checklistAndDeadline() throws {
    let progress = LorvexTaskFact(.checklist, symbol: "checklist", text: "19/20")
    let line = LorvexTaskFactsLine([time, due, progress], labels: ["planning", "work"])
    let wide = try measure(line, width: 500)
    let tight = try measure(line, width: 160)
    // Accessibility text flows as a sentence. Compare like layouts because
    // the regular layout also includes spacing between whole facts.
    let sentence = line.environment(\.dynamicTypeSize, .accessibility2)
    let large = try measure(sentence, width: 160)
    let largeWide = try measure(sentence, width: 500)
    #expect(tight.width <= 160 && large.width <= 160)
    #expect(tight.height > wide.height)
    #expect(large.height > largeWide.height)
  }

  @Test("Tags give way to the deadline")
  func labelsDropFirst() throws {
    let plain = try measure(LorvexTaskFactsLine([time, due]), width: 155)
    let tagged = try measure(
      LorvexTaskFactsLine([time, due], labels: ["extra long label for the project", "work"]), width: 155)
    #expect(tagged.width <= 155)
    #expect(tagged.height == plain.height)
  }

  @Test("A long list name stays inside the row, and large text wraps it")
  func longListNames() throws {
    let line = LorvexTaskFactsLine(
      [due, .list("Conference travel and accommodations for next year")], labels: ["paperwork"])
    let tight = try measure(line, width: 155)
    let large = try measure(line.environment(\.dynamicTypeSize, .accessibility2), width: 155)
    #expect(tight.width <= 155)
    #expect(large.width <= 155)
    #expect(large.height > tight.height)
  }
}
