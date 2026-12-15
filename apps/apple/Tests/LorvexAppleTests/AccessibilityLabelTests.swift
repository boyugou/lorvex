import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

// MARK: - taskAccessibilityLabel

private func task(
  _ title: String, priority: LorvexTask.Priority = .p2, status: LorvexTask.Status = .open,
  dueDate: Date? = nil, estimatedMinutes: Int? = nil, tags: [String] = [],
  recurrence: TaskRecurrenceRule? = nil
) -> LorvexTask {
  LorvexTask(
    id: "a11y-\(title)", title: title, notes: "", priority: priority, status: status, dueDate: dueDate,
    estimatedMinutes: estimatedMinutes, tags: tags, recurrence: recurrence)
}

/// A stored due date for the local calendar day `offset` days from today: due
/// dates are calendar days materialized at UTC midnight.
private func dueDay(_ offset: Int) -> Date {
  let local = Calendar.current
  let day = local.dateComponents(
    [.year, .month, .day], from: local.date(byAdding: .day, value: offset, to: Date())!)
  let key = String(format: "%04d-%02d-%02d", day.year!, day.month!, day.day!)
  return LorvexDateFormatters.ymdUTC.date(from: key)!
}

/// The title leads, then a priority other than normal, named as the interface
/// names it rather than by its storage code.
@Test
func taskAccessibilityLabelLeadsWithTheTitle() {
  #expect(taskAccessibilityLabel(task("Write release notes", priority: .p1)) == "Write release notes: High priority")
  #expect(!taskAccessibilityLabel(task("Write release notes", priority: .p1)).contains("P1"))
}

/// Normal priority and the open status are what a task is unless it says
/// otherwise, so a plain open task is read by its title alone.
@Test
func taskAccessibilityLabelLeavesTheDefaultsUnsaid() {
  #expect(taskAccessibilityLabel(task("Water the plants")) == "Water the plants")
}

@Test
func taskAccessibilityLabelIncludesEstimateWhenPresent() {
  #expect(
    taskAccessibilityLabel(task("Design sprint", estimatedMinutes: 45))
      == "Design sprint: \(LorvexDurationFormat.minutes(45, style: .spoken))")
}

/// The estimate is spoken as a duration in the display language, so a
/// one-minute estimate takes the singular ("1 minute", not "1 minutes").
@Test
func taskAccessibilityLabelSpeaksTheEstimateAsADuration() {
  #expect(
    taskAccessibilityLabel(task("Quick check", estimatedMinutes: 1))
      .hasSuffix(LorvexDurationFormat.minutes(1, style: .spoken)))
  #expect(
    LorvexDurationFormat.minutes(1, style: .spoken, locale: Locale(identifier: "en_US"))
      == "1 minute")
}

@Test
func taskAccessibilityLabelIncludesTags() {
  let label = taskAccessibilityLabel(task("Review PR", priority: .p3, tags: ["eng", "review"]))
  #expect(label == "Review PR: Low priority, #eng, #review")
}

/// A status other than open is named the way the interface names it.
@Test
func taskAccessibilityLabelNamesAStatusOtherThanOpen() {
  #expect(
    taskAccessibilityLabel(task("Ship widget", priority: .p1, status: .inProgress))
      == "Ship widget: High priority, In Progress")
  #expect(taskAccessibilityLabel(task("Follow up", status: .someday)) == "Follow up: Someday")
  #expect(
    taskAccessibilityLabel(task("Sync notes", priority: .p3, status: .completed))
      == "Sync notes: Low priority, Completed")
}

/// A row's time on the day and what it shows beyond the task's own fields
/// are spoken after the priority and status, in the order the row gives them.
@Test
func taskAccessibilityLabelSpeaksTheRowsTimeAndDetails() {
  let label = taskAccessibilityLabel(
    task("Review the Q3 planning doc", priority: .p1, estimatedMinutes: 45, tags: ["work"]),
    timeLabel: "9:45 – 10:30 AM", details: ["Until 3:00 PM", "Blocked"])
  #expect(
    label
      == "Review the Q3 planning doc: High priority, 9:45 – 10:30 AM, Until 3:00 PM, Blocked, 45 minutes, #work"
  )
}

/// The due day is spoken in whole words, never in the abbreviation a row's
/// chip draws ("in 4d"), which VoiceOver would spell out letter by letter.
@Test
func taskAccessibilityLabelSpeaksTheDueDayInWholeWords() {
  #expect(taskAccessibilityLabel(task("Plan the trip", dueDate: dueDay(0))) == "Plan the trip: due today")
  #expect(taskAccessibilityLabel(task("Plan the trip", dueDate: dueDay(1))) == "Plan the trip: due tomorrow")
  #expect(taskAccessibilityLabel(task("Plan the trip", dueDate: dueDay(4))) == "Plan the trip: due in 4 days")
  #expect(taskAccessibilityLabel(task("Plan the trip", dueDate: dueDay(-3))) == "Plan the trip: overdue 3 days ago")
}

/// The Mac Tasks table draws the due day as its own cell, so the cell is
/// labeled with the same whole-word phrase a row's label uses, and an overdue
/// day is named rather than only tinted red.
@Test
func taskDueAccessibilityPhraseNamesAnOverdueDay() {
  #expect(taskDueAccessibilityPhrase(task("Plan", dueDate: dueDay(-3)), timeZone: .current) == "overdue 3 days ago")
  #expect(taskDueAccessibilityPhrase(task("Plan", dueDate: dueDay(0)), timeZone: .current) == "due today")
  #expect(taskDueAccessibilityPhrase(task("Plan"), timeZone: .current) == nil)
}

/// The table's Due cell and its estimate-and-tags line speak the list rows'
/// wording instead of the abbreviations they draw.
@Test
func tasksTableCellsSpeakTheListRowWording() throws {
  let source = try String(
    contentsOf: URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Sources/LorvexApple/Views/TasksTableWorkspaceView.swift"),
    encoding: .utf8)
  #expect(source.contains(".accessibilityLabel(taskDueAccessibilityPhrase(task, timeZone: productTimeZone) ?? label)"))
  #expect(source.contains("LorvexDurationFormat.minutes(minutes, style: .spoken)"))
  #expect(source.contains(".accessibilityLabel(secondarySpokenText ?? secondaryText)"))
}

/// The Tasks table marks an open task whose dependencies are unfinished the way
/// the list rows' badge does: the word "Blocked" with its lock, drawn and spoken,
/// in place of "Open".
@Test
func tasksTableStatusCellNamesABlockedOpenTask() throws {
  let source = try String(
    contentsOf: URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Sources/LorvexApple/Views/TasksTableWorkspaceView.swift"),
    encoding: .utf8)
  let cell = try #require(source.range(of: "private struct TaskTableStatusCell: View"))
  let body = String(source[cell.lowerBound...].prefix(1_200))
  #expect(body.contains("isBlocked && status == .open"))
  #expect(body.contains("TaskDisplayText.blocked"))
  #expect(body.contains(".accessibilityLabel(name)"))
}

/// The Tasks table mutes a Someday task's title as a list row does, and strikes
/// through only the finished and cancelled ones.
@Test
func tasksTableMutesASomedayTitleLikeTheListRows() throws {
  let source = try String(
    contentsOf: URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Sources/LorvexApple/Views/TasksTableWorkspaceView.swift"),
    encoding: .utf8)
  let cell = try #require(source.range(of: "private struct TaskTableTitleCell: View"))
  let end = try #require(source[cell.upperBound...].range(of: "\n}"))
  let body = String(source[cell.lowerBound..<end.upperBound])
  #expect(body.contains("private var isDormant: Bool { isInactive || task.status == .someday }"))
  #expect(body.contains(".foregroundStyle(isDormant ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))"))
  #expect(body.contains(".strikethrough(isInactive, color: .secondary)"))
}

/// The Mac list row draws the quiet repeat glyph the iPhone row draws, after
/// the due date, and leaves it to the spoken label to say "repeats".
@Test
func macTaskRowMarksARepeatingTask() throws {
  let source = try String(
    contentsOf: URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Sources/LorvexApple/Views/LorvexTaskRow.swift"),
    encoding: .utf8)
  let line = try #require(source.range(of: "private var metadataLine: some View"))
  let body = String(source[line.lowerBound...].prefix(5_500))
  #expect(body.contains("let repeats = task.recurrence != nil"))
  #expect(body.contains("Image(systemName: \"repeat\").foregroundStyle(.secondary).accessibilityHidden(true)"))
}

/// A repeating task says so, as its row shows a repeat glyph.
@Test
func taskAccessibilityLabelSpeaksARepeatingTask() {
  let repeating = task("Submit the weekly timesheet", priority: .p3, recurrence: TaskRecurrenceRule(freq: .weekly))
  #expect(taskAccessibilityLabel(repeating) == "Submit the weekly timesheet: Low priority, repeats")
}

// MARK: - memoryEntryAccessibilityLabel

@Test
func memoryEntryAccessibilityLabelCombinesTitleAndContent() {
  let entry = MemoryEntry(key: "project_goal", content: "Ship v1 by Q3", updatedAt: "2026-05-01")
  let label = memoryEntryAccessibilityLabel(entry)
  #expect(label == "Project goal: Ship v1 by Q3", "the row is read by its title, not its handle")
}

// MARK: - calendarEventAccessibilityLabel

// An event reads as its title, its clock times, and its place when it has
// one, never as the internal name of the calendar source it came from.
@Test
func calendarEventAccessibilityLabelReadsTitleTimeAndPlace() {
  var standup = CalendarTimelineEvent(
    id: "standup", title: "Standup", source: "eventkit", editable: false,
    startDate: "2026-10-02", startTime: "09:00", endDate: nil, endTime: "09:30",
    allDay: false, location: "Zoom", color: nil, eventType: "event", timezone: nil,
    isRecurring: false)
  let time = lorvexClockRangeLabel(start: "09:00", end: "09:30")
  #expect(calendarEventAccessibilityLabel(standup) == "Standup, \(time), Zoom")

  standup.location = nil
  #expect(calendarEventAccessibilityLabel(standup) == "Standup, \(time)")
}

// An event that runs into a later day reads as one span across its days.
@Test
func calendarEventAccessibilityLabelReadsAnOvernightEventAsASpan() throws {
  let flight = CalendarTimelineEvent(
    id: "flight", title: "Night flight", source: "lorvex", editable: true,
    startDate: "2026-10-02", startTime: "22:30", endDate: "2026-10-03", endTime: "01:30",
    allDay: false, location: nil, color: nil, eventType: "event", timezone: nil,
    isRecurring: false)
  let span = try #require(flight.timedSpanLabel)
  #expect(calendarEventAccessibilityLabel(flight) == "Night flight, \(span)")
}
