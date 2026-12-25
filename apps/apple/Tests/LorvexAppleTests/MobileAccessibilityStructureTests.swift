import Foundation
import LorvexCore
import Testing

@testable import LorvexMobile

/// The VoiceOver structure of phone surfaces whose elements are built from
/// several views: a block that reads twice, a decorative glyph that reads as
/// "Selected", an editor without a name. A unit test cannot host the
/// accessibility tree, so the modifiers that give each surface its structure
/// are pinned in the source, and the labels and the reading order are pinned
/// as values.
@Suite("Mobile VoiceOver structure")
@MainActor
struct MobileAccessibilityStructureTests {
  private static func source(_ relativePath: String) throws -> String {
    let root = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
    return try String(contentsOf: root.appending(path: relativePath), encoding: .utf8)
  }

  /// Whether `second` appears in `source` after `first`, within `limit`
  /// characters of it: how a modifier is pinned to the view it follows.
  private static func follows(
    _ second: String, _ first: String, in source: String, within limit: Int = 600
  ) -> Bool {
    guard let start = source.range(of: first) else { return false }
    let tail = source[start.upperBound...].prefix(limit)
    return tail.contains(second)
  }

  private static func task(_ status: LorvexTask.Status, title: String = "Reply to the investor email")
    -> LorvexTask
  {
    LorvexTask(
      id: "task-1", title: title, notes: "", priority: .p2, status: status, dueDate: nil,
      plannedDate: nil, plannedTime: nil, estimatedMinutes: nil, tags: [])
  }

  // MARK: Values

  @Test("a block in a week names its day after its own label; a one-day grid names none")
  func blockLabelNamesTheDayOfAWeekOnly() throws {
    var calendar = Calendar(identifier: .gregorian)
    let zone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    calendar.timeZone = zone
    let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 8)))
    let day = LorvexDateFormatters.string(date, dateStyle: .full, timeZone: zone)

    #expect(
      MobileCalendarBlockLabel.appendingDay(
        "Standup from 9:00 AM to 9:30 AM", of: date, calendar: calendar)
        == "Standup from 9:00 AM to 9:30 AM, \(day)")
    #expect(
      MobileCalendarBlockLabel.appendingDay("Standup", of: nil, calendar: calendar) == "Standup")
  }

  @Test("blocks read in time order: the earlier a block starts, the higher its sort priority")
  func earlierBlocksReadFirst() {
    let starts = [0, 9 * 60, 9 * 60 + 45, 14 * 60, 24 * 60 - 1]
    let priorities = starts.map { MobileCalendarDayColumn.accessibilitySortPriority(startMin: $0) }
    #expect(priorities == priorities.sorted(by: >))
    #expect(Set(priorities).count == starts.count)
    #expect(priorities.allSatisfy { $0 > 0 })
  }

  @Test("a day is named by its full date, after Today on today only")
  func dayNameSaysTodayOnlyOnToday() throws {
    var calendar = Calendar(identifier: .gregorian)
    let zone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    calendar.timeZone = zone
    let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 8)))
    let full = LorvexDateFormatters.string(date, dateStyle: .full, timeZone: zone)

    #expect(MobileCalendarDayName.spoken(date, isToday: false, calendar: calendar) == full)
    let today = MobileCalendarDayName.spoken(date, isToday: true, calendar: calendar)
    #expect(today != full)
    #expect(today.hasSuffix(full))
  }

  @Test("the completion circle names its task while the task can be completed")
  func completionCircleNamesItsTask() {
    let title = "Reply to the investor email"
    for status in [LorvexTask.Status.open, .inProgress, .someday] {
      let label = MobileTaskCompletionCircle.spokenLabel(for: Self.task(status, title: title))
      #expect(label.contains(title), "\(status)")
      #expect(label != title)
    }
    // Without a reopen action the disabled circle only announces the state.
    #expect(
      !MobileTaskCompletionCircle.spokenLabel(for: Self.task(.completed)).contains("investor"))
    #expect(
      !MobileTaskCompletionCircle.spokenLabel(for: Self.task(.cancelled)).contains("investor"))
  }

  @Test("a finished task's check names the task it reopens")
  func reopenCheckNamesItsTask() {
    let title = "Book the dentist appointment"
    let label = MobileTodayDoneRow.reopenLabel(for: Self.task(.completed, title: title))
    #expect(label.contains(title))
    #expect(label.hasPrefix(MobileTodayCalmCopy.reopen))
  }

  @Test("completion history uses the workspace zone for both date and clock")
  func completionHistoryDayAndTime() throws {
    var task = Self.task(.completed)
    task.completedAt = "2027-01-01T07:45:00.000Z"
    let west = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let east = try #require(TimeZone(identifier: "Asia/Tokyo"))
    for (zone, day, minutes) in [(west, "2026-12-31", 1425), (east, "2027-01-01", 1005)] {
      let date = try #require(task.completionDay(timeZone: zone))
      #expect(LorvexDateFormatters.ymdUTC.string(from: date) == day)
      let time = try #require(task.completionTime(timeZone: zone))
      #expect(time == lorvexClockTimeLabel(minutes: minutes))
      let row = MobileTaskRowContent(
        task: task, timeLabel: time, listName: "Studio", timeZone: zone, rowDay: day)
      #expect(row.spokenLabel.components(separatedBy: "Studio").count == 2)
      #expect(row.spokenLabel.components(separatedBy: time).count == 2)
    }
    task.status = .open
    #expect(task.completionTime(timeZone: west) == nil)
    task.status = .completed
    task.completedAt = "unknown"
    #expect(task.completionTime(timeZone: west) == nil)
    #expect(task.completionDay(timeZone: west) == nil)
  }

  @Test("identical titles retain their own lists, including a renamed inbox")
  func mobileTaskListNames() throws {
    let store = MobileStore(core: try makeInMemoryCore())
    var task = Self.task(.open)
    task.listID = nil
    #expect(store.owningListName(for: task) == LorvexListNaming.localizedInboxName)
    let inbox = LorvexList(
      id: LorvexListNaming.inboxID, name: "Incoming", color: nil, icon: nil, description: nil,
      openCount: 1, totalCount: 1, updatedAt: "")
    var other = inbox
    other.id = "studio"
    other.name = "Studio"
    store.lists = ListCatalogSnapshot(lists: [inbox, other])
    #expect(store.owningListName(for: task) == "Incoming")
    var copy = task
    copy.listID = other.id
    let row = MobileTaskRowContent(task: task, listName: store.owningListName(for: task))
    let second = MobileTaskRowContent(task: copy, listName: store.owningListName(for: copy))
    #expect(row.spokenLabel.contains("Incoming"))
    #expect(second.spokenLabel.contains("Studio"))
    copy.listID = "unknown"
    #expect(store.owningListName(for: copy) == nil)
  }

  @Test("a selectable task row reads as its list row does, with no loose fragments")
  func selectableRowReadsAsItsTask() throws {
    let task = LorvexTask(
      id: "task-2", title: "Review the planning doc", notes: "Prepare the agenda for Friday",
      priority: .p1, status: .open, dueDate: nil,
      plannedDate: PlannedDayBridge.storageDate(forLogicalDay: "2030-01-09"), plannedTime: 585..<630,
      estimatedMinutes: 45, tags: ["work"])
    let zone = try #require(TimeZone(secondsFromGMT: 0))
    let time = lorvexClockRangeLabel(startMinutes: 585, endMinutes: 630)
    let match = try #require(task.mobileSearchMatch(for: "agenda"))

    let label = MobileTaskRowContent(
      task: task, isBlocked: true, searchMatch: match, timeZone: zone
    ).spokenLabel

    #expect(
      label
        == taskAccessibilityLabel(
          task, details: [match.text, MobileTaskDisplayText.blocked], timeZone: zone))
    #expect(label.hasPrefix("Review the planning doc: "))
    // What the row's text alone would leave out or speak badly: the priority, the estimate,
    // the metadata's separators.
    #expect(label.contains(task.priority.localizedPhrase))
    #expect(label.contains(LorvexDurationFormat.minutes(45, style: .spoken)))
    #expect(label.contains(MobileTaskDisplayText.blocked))
    #expect(label.components(separatedBy: time).count == 2)
    #expect(!label.contains("·"))
  }

  // MARK: Structure of the calendar

  @Test("an event block is one element and a button, since every event opens its editor or its detail")
  func eventBlockIsOneElement() throws {
    let block = try Self.source("Sources/LorvexMobile/MobileCalendarEventBlock.swift")
    #expect(Self.follows(".accessibilityLabel(", ".accessibilityElement(children: .ignore)", in: block))
    #expect(block.contains(".accessibilityAddTraits(.isButton)"))
    #expect(block.contains(".accessibilityAction { onTapEvent(block.event) }"))
    #expect(block.contains(".accessibilitySortPriority(Self.accessibilitySortPriority("))
    let task = try Self.source("Sources/LorvexMobile/MobileCalendarTaskBlock.swift")
    #expect(task.contains(".accessibilitySortPriority(Self.accessibilitySortPriority("))
  }

  @Test("each day column is one container, and the hour labels are not stops")
  func dayColumnGroupsItsBlocksAndHidesTheHourLabels() throws {
    let column = try Self.source("Sources/LorvexMobile/MobileCalendarDayColumn.swift")
    #expect(Self.follows(".accessibilityHidden(true)", "MobileCalendarHourGutter(", in: column, within: 300))
    #expect(column.contains(".accessibilityElement(children: .contain)"))
  }

  @Test("the all-day strip hides empty days and names its pills as single elements")
  func allDayStripStructure() throws {
    let chrome = try Self.source("Sources/LorvexMobile/MobileCalendarDayChrome.swift")
    #expect(chrome.contains(".mobileCalendarPageReachability(hidden: isFree)"))
    #expect(
      Self.follows(
        ".accessibilityAddTraits(.isButton)",
        ".onTapGesture { onTapEvent(event) }", in: chrome, within: 1500))
  }

  @Test("only the visible week of the week strip pager is reachable by VoiceOver")
  func weekStripPagerHidesTheNeighborWeeks() throws {
    let strip = try Self.source("Sources/LorvexMobile/MobileCalendarWeekStrip.swift")
    #expect(strip.contains(".accessibilityHidden(week != visibleWeek)"))
  }

  @Test("only the visible page of a calendar pager is reachable by VoiceOver")
  func pagersHideTheirNeighborPages() throws {
    // The month pager hides each page as a whole. The day pager cannot: an explicit "not hidden" on
    // a page makes the all-day strip's empty drop-target cells reachable as nameless stops, so the
    // pager only tells each page whether it is the visible one, and the page's headers, all-day
    // label, and time grid hide themselves.
    let month = try Self.source("Sources/LorvexMobile/MobileCalendarMonthView.swift")
    #expect(month.contains(".accessibilityHidden(offset != monthOffset)"))
    let day = try Self.source("Sources/LorvexMobile/MobileCalendarDayView.swift")
    #expect(day.contains(".environment(\\.mobileCalendarPageIsReachable, offset == dayOffset)"))
    #expect(!day.contains(".accessibilityHidden(offset != dayOffset)"))
    let column = try Self.source("Sources/LorvexMobile/MobileCalendarDayColumn.swift")
    #expect(column.components(separatedBy: ".mobileCalendarPageReachability()").count - 1 == 2)
    let chrome = try Self.source("Sources/LorvexMobile/MobileCalendarDayChrome.swift")
    #expect(
      Self.follows(
        ".mobileCalendarPageReachability()",
        ".frame(width: gutterWidth - MobileCalendarHourGutter.labelInset, alignment: .trailing)",
        in: chrome, within: 120))
  }

  @Test("a day's header is one heading: the grid's column header and the agenda's day name")
  func dayHeadersAreOneHeading() throws {
    let chrome = try Self.source("Sources/LorvexMobile/MobileCalendarDayChrome.swift")
    #expect(
      Self.follows(
        ".accessibilityAddTraits(.isHeader)", ".accessibilityElement(children: .ignore)", in: chrome,
        within: 200))
    let agenda = try Self.source("Sources/LorvexMobile/MobileCalendarAgendaPanel.swift")
    #expect(
      Self.follows(
        ".accessibilityAddTraits(.isHeader)", ".accessibilityElement(children: .combine)", in: agenda,
        within: 100))
  }

  // MARK: Other surfaces

  @Test("the notes editor is named, and its placeholder is not a second element")
  func notesEditorIsNamed() throws {
    let editor = try Self.source("Sources/LorvexMobile/MobilePlainTextEditor.swift")
    #expect(editor.contains(".accessibilityLabel(accessibilityLabel ?? placeholder)"))
    #expect(Self.follows(".accessibilityHidden(true)", "Text(placeholder)", in: editor, within: 400))
    let capture = try Self.source("Sources/LorvexMobile/MobileCaptureView.swift")
    #expect(Self.follows("accessibilityLabel: notesScope", "MobilePlainTextEditor(", in: capture, within: 200))
    #expect(
      Self.follows("localized: \"capture.notes.a11y\"", "accessibilityLabel: notesScope", in: capture, within: 120))
    #expect(Self.follows("localized: \"capture.lines.more\"", "if plan.body != nil", in: capture, within: 130))
    #expect(Self.follows("localized: \"capture.lines.shared\"", "private var notesScope:", in: capture))
    #expect(Self.follows(".accessibilityHidden(true)", "Text(notesScope)", in: capture, within: 220))
    #expect(!capture.contains(".accessibilityLabel(\n        String(\n          localized: \"capture.notes.a11y\""))
  }

  @Test("decorative glyphs are not read")
  func decorativeGlyphsAreHidden() throws {
    let moved = try Self.source("Sources/LorvexCore/Support/LorvexReviewMovedList.swift")
    #expect(
      Self.follows(".accessibilityHidden(true)", "Image(systemName: \"checkmark.circle.fill\")", in: moved, within: 300)
    )
    let tile = try Self.source("Sources/LorvexMobile/MobileIconTile.swift")
    #expect(Self.follows(".accessibilityHidden(true)", "Image(systemName:", in: tile, within: 240))
  }

  @Test("a selectable task row's checkbox is not read, and each select button carries the label")
  func selectableRowStructure() throws {
    let row = try Self.source("Sources/LorvexMobile/MobileTaskWorkspaceSelectableRow.swift")
    #expect(Self.follows(".accessibilityHidden(true)", "Image(systemName: isBatchSelected", in: row, within: 300))
    #expect(row.components(separatedBy: ".accessibilityLabel(content.spokenLabel)").count - 1 == 2)
    #expect(row.contains(".accessibilityHint(selectionHint)"))
  }

  @Test("detail pages mark their titles and their section titles as headings")
  func detailTitlesAreHeadings() throws {
    let writing = try Self.source("Sources/LorvexMobile/MobileTaskWritingFields.swift")
    let field = try #require(writing.range(of: "TextField("))
    let title = try #require(writing[field.upperBound...].range(of: #".accessibilityIdentifier("task.detail.title")"#))
    #expect(writing[field.upperBound..<title.lowerBound].contains(".accessibilityAddTraits(.isHeader)"))

    let titles = [
      ("MobileHabitDetailPanel.swift", "Text(userContent: habit.name)"),
      ("MobileMemoryDetailPanel.swift", "Text(userContent: entry.displayTitle)"),
      ("MobileHabitVisualizationSection.swift", "habits.detail.visualization.title"),
      ("MobileHabitReminderList.swift", "habits.detail.reminders"),
    ]
    for (file, anchor) in titles {
      let source = try Self.source("Sources/LorvexMobile/\(file)")
      #expect(Self.follows(".accessibilityAddTraits(.isHeader)", anchor, in: source, within: 400), "\(file)")
    }
  }

  @Test("the heatmap's element is an overlay of the card, not its far-flung content")
  func heatmapElementHasTheCardsFrame() throws {
    let source = try Self.source("Sources/LorvexMobile/MobileHabitVisualizationSection.swift")
    // The panels above the heatmap hide glyphs of their own, so the pin reads
    // the heatmap panel's code alone.
    let start = try #require(source.range(of: "private struct MobileHabitHeatmapPanel"))
    let panel = String(source[start.lowerBound...])
    #expect(Self.follows(".overlay {", ".accessibilityHidden(true)", in: panel, within: 200))
    #expect(Self.follows(".accessibilityLabel(heatmapAccessibilityLabel)", "Color.clear", in: panel, within: 200))
  }

  @Test("the facts line is static text and the review's section action has a full-size tap target")
  func factsLineAndSectionAction() throws {
    let facts = try Self.source("Sources/LorvexCore/Support/LorvexFactsLine.swift")
    #expect(
      Self.follows(
        ".accessibilityAddTraits(.isStaticText)", ".accessibilityElement(children: .ignore)", in: facts, within: 100))
    let list = try Self.source("Sources/LorvexCore/Support/LorvexReviewTaskList.swift")
    #expect(list.contains(".padding(.vertical, -Self.actionTapPadding)"))
    #expect(list.contains("actionTapPadding: CGFloat = 13"))
  }

  // MARK: Text sizes

  @Test("capture titles and recognized details can wrap at every text size")
  func capturePreviewLineWrapsAtAccessibilitySizes() throws {
    let preview = try Self.source("Sources/LorvexMobile/MobileCapturePreview.swift")
    for label in ["Text(preview.addsLine)", "Text(userContent: result.title)", "Text(userContent: word.label)"] {
      #expect(
        Self.follows(".fixedSize(horizontal: false, vertical: true)", label, in: preview, within: 200), "\(label)")
    }
    #expect(!preview.contains(".lineLimit("))
    #expect(preview.contains("Toggle(isOn: $keepsOriginalTitle)"))
    #expect(preview.contains(".toggleStyle(.switch)"))
  }

  // MARK: Tap targets

  @Test("the circles and the ring reach a 44 pt tap target without moving the layout")
  func circlesAndRingPadTheirTapTarget() throws {
    // A circle that acts pads its label, takes the padding back outside the button, and so keeps
    // the row laid out around the circle's own size.
    let rows = try Self.source("Sources/LorvexMobile/MobileTaskRows.swift")
    let circle = "struct MobileTaskCompletionCircle"
    #expect(Self.follows(".padding(MobileTaskCircleFrame.tapOutset)", circle, in: rows, within: 2500))
    #expect(Self.follows(".padding(-MobileTaskCircleFrame.tapOutset)", circle, in: rows, within: 2500))
    let today = try Self.source("Sources/LorvexMobile/MobileTodayPage.swift")
    #expect(Self.follows("MobileTaskCompletionCircle(", "struct MobileTodayDoneRow", in: today, within: 600))
    let ring = try Self.source("Sources/LorvexMobile/MobileHabitCompletionRing.swift")
    #expect(ring.contains("max(0, (44 - size) / 2)"))
    #expect(Self.follows(".padding(-tapOutset)", ".padding(tapOutset)", in: ring, within: 400))
    // The circle is 26 pt at the default text size; the outset makes it 44 pt across.
    #expect(26 + 2 * MobileTaskCircleFrame.tapOutset >= 44)
  }

  @Test("Add Reminder and the schedule header's menu pad their tap target without moving the layout")
  func smallButtonsPadTheirTapTarget() throws {
    let reminders = try Self.source("Sources/LorvexMobile/MobileHabitReminderList.swift")
    #expect(
      Self.follows(
        ".padding(.vertical, -Self.addTapPadding)", ".padding(.vertical, Self.addTapPadding)",
        in: reminders, within: 300))
    let schedule = try Self.source("Sources/LorvexMobile/MobileTodayScheduleSheet.swift")
    #expect(Self.follows(".padding(-tapOutset)", ".padding(tapOutset)", in: schedule, within: 200))
    #expect(schedule.contains("MobileTodayScheduleMenu(store: store, tapOutset: 12)"))
  }

  @Test("the dependency field lists each dependency as its own list row and pads the remove control")
  func dependencyFieldRowsAndRemoveControl() throws {
    let field = try Self.source("Sources/LorvexMobile/MobileDependencyField.swift")
    // A stack around the rows made the whole field one list row, about 26 pt tall per dependency;
    // as direct children of the section each takes the list's own row height and separator.
    #expect(!field.contains("VStack"))
    // The remove glyph is 17 pt across; a 13 pt outset on each side makes its target about 44 pt.
    #expect(field.contains("removeTapOutset: CGFloat = 13"))
    #expect(
      Self.follows(
        ".padding(-Self.removeTapOutset)", ".padding(Self.removeTapOutset)", in: field, within: 200))
  }

  @Test("a tag chip's remove control pads its tap target without moving the layout")
  func tagChipRemovePadsItsTapTarget() throws {
    let field = try Self.source("Sources/LorvexMobile/MobileTagTokenField.swift")
    // The glyph is about 13 pt across; a 10 pt outset on each side makes the target about 33 pt.
    #expect(field.contains("removeTapOutset: CGFloat = 10"))
    #expect(
      Self.follows(
        ".padding(-Self.removeTapOutset)", ".padding(Self.removeTapOutset)", in: field, within: 200))
  }

  @Test("a habit reminder row reads its time and whether it is off, with the menu as its own button")
  func habitReminderRowKeepsItsMenuOutsideTheCombinedElement() throws {
    let list = try Self.source("Sources/LorvexMobile/MobileHabitReminderList.swift")
    let start = try #require(list.range(of: "private func reminderRow("))
    let end = try #require(list.range(of: "private static var offLabel"))
    let row = String(list[start.upperBound..<end.lowerBound])
    // Combining the whole row folded the menu into the time's element, so VoiceOver read the time
    // twice and the menu not at all; the bell and the time are combined before the menu is drawn.
    let combine = try #require(row.range(of: ".accessibilityElement(children: .combine)"))
    let menu = try #require(row.range(of: "rowMenu(policy)"))
    #expect(combine.lowerBound < menu.lowerBound)
    // The bell and the strikethrough show a switched-off reminder only to the eye.
    #expect(row.contains(".accessibilityValue(policy.enabled ? \"\" : Self.offLabel)"))
    #expect(row.contains(".accessibilityHidden(true)"))
  }

  @Test("the reminder time sheet is titled and sized as the other editor sheets are")
  func habitReminderTimeSheetMatchesTheEditorSheets() throws {
    let list = try Self.source("Sources/LorvexMobile/MobileHabitReminderList.swift")
    // An inline title that steps down for a long translation, not a large title in a short sheet.
    #expect(list.contains(".mobileSheetTitle("))
    #expect(!list.contains(".navigationTitle("))
    // One row does not need the half-height sheet's room.
    #expect(list.contains(".mobileCompactEditorSheetPresentation(cardHeight: Self.timeSheetHeight)"))
  }

  @Test("the Habits header on Today answers a tap across its whole width")
  func todayHabitsHeaderTakesATapAcrossItsWidth() throws {
    let page = try Self.source("Sources/LorvexMobile/MobileTodayPage.swift")
    let start = try #require(page.range(of: "store.routePath.append(.workspace(.habits))"))
    let end = try #require(page.range(of: "\"today.habits.all\""))
    let header = page[start.upperBound..<end.lowerBound]
    // The label is a plain button's, which answers only where it draws: the words and the
    // chevron. A trailing spacer carries the content shape across the row, as the Done header's does.
    #expect(header.contains("Spacer(minLength: 0)"))
    #expect(header.contains(".contentShape(Rectangle())"))
  }

  @Test("the review rows are thumb-sized on iOS and the completion circle pads its tap target")
  func reviewRowsAreThumbSized() throws {
    let support = "Sources/LorvexCore/Support/"
    let metrics = try Self.source(support + "LorvexReviewRowMetrics.swift")
    // One row of text lifts to 40 pt (10 pt above and below a 20 pt line), a 44 pt pitch with the
    // 4 pt between rows; a pointer keeps the small padding the caller passes.
    let ios = try #require(metrics.range(of: "#if os(iOS)"))
    let rowPadding = try #require(metrics.range(of: "max(pointerPadding, 10)"))
    let circleOutset = try #require(metrics.range(of: "return 12"))
    #expect(ios.lowerBound < rowPadding.lowerBound)
    #expect(rowPadding.lowerBound < circleOutset.lowerBound)
    // The 17 pt glyph and a 12 pt outset on each side make a target about 41 pt across.
    #expect(17 + 2 * 12 >= 40)

    let taskList = try Self.source(support + "LorvexReviewTaskList.swift")
    let circle = "private func circle("
    #expect(Self.follows(".padding(outset)", circle, in: taskList, within: 1000))
    #expect(Self.follows(".padding(-outset)", ".padding(outset)", in: taskList, within: 300))
    let open = "private func openButton("
    #expect(
      Self.follows(
        ".padding(.vertical, LorvexReviewRowMetrics.rowPadding(LorvexDesign.Spacing.xxs))", open,
        in: taskList, within: 800))

    // ReviewRecentDayTests measures the weekly journal button itself (at least 44 pt).
    let rowPaddings = [
      "LorvexReviewMovedList.swift": "LorvexDesign.Spacing.xxs",
      "LorvexReviewAheadRow.swift": "LorvexDesign.Spacing.xxs",
      "LorvexReviewWeekAhead.swift": "LorvexDesign.Spacing.xxs",
    ]
    for (file, spacing) in rowPaddings {
      let page = try Self.source(support + file)
      #expect(
        page.contains(".padding(.vertical, LorvexReviewRowMetrics.rowPadding(\(spacing)))"),
        "\(file) pads its rows by the review row metric")
    }
  }

  @Test("a review list is a container, so its rows and its section action keep their own identifiers")
  func reviewListsKeepTheirRowIdentifiers() throws {
    // An identifier on a stack that is not a container replaces the identifiers of the elements
    // inside it: every row of the list then read as the list itself.
    for file in [
      "LorvexReviewTaskList.swift", "LorvexReviewMovedList.swift", "LorvexReviewTomorrow.swift",
      "LorvexReviewWeekAhead.swift", "LorvexReviewHabitList.swift",
    ] {
      let list = try Self.source("Sources/LorvexCore/Support/\(file)")
      #expect(
        Self.follows(
          ".accessibilityIdentifier(identifier)", ".accessibilityElement(children: .contain)",
          in: list, within: 60),
        "\(file) is a container that carries the list's identifier")
    }
  }

  @Test("the Today briefing toggle pads its tap target and keeps its identifier")
  func briefingTogglePadsItsTapTarget() throws {
    // ReviewRatingTests measures the journal's add-section buttons on iOS.
    let today = try Self.source("Sources/LorvexMobile/MobileTodayPage.swift")
    #expect(today.contains("briefingToggleTapPadding: CGFloat = 13"))
    #expect(
      Self.follows(
        ".padding(.vertical, -Self.briefingToggleTapPadding)",
        ".padding(.vertical, Self.briefingToggleTapPadding)", in: today, within: 300))
    // The briefing card is a container, and an identifier on it would replace the toggle's: the
    // text carries "today.briefing" and the card carries none.
    let start = try #require(today.range(of: "private func briefingView("))
    let end = try #require(today.range(of: "// MARK: The day at a glance"))
    let briefing = String(today[start.upperBound..<end.lowerBound])
    let text = try #require(briefing.range(of: ".accessibilityIdentifier(\"today.briefing\")"))
    let toggle = try #require(briefing.range(of: ".accessibilityIdentifier(\"today.briefing.toggle\")"))
    #expect(text.lowerBound < toggle.lowerBound)
    #expect(!briefing[toggle.upperBound...].contains(".accessibilityIdentifier("))
  }

  @Test("habit detail keeps pane actions large and confirms deletion")
  func habitDetailPaneActions() throws {
    let panel = try Self.source("Sources/LorvexMobile/MobileHabitDetailPanel.swift")
    // HabitDayTests measures the primary action on iOS at standard and accessibility sizes.
    // A navigation bar sizes its own buttons; a pane's header does not.
    let pane = try Self.source("Sources/LorvexMobile/MobileDetailPresentation.swift")
    #expect(
      Self.follows(".buttonStyle(PaneActionButtonStyle())", "struct MobileDetailPaneActions", in: pane, within: 400))
    #expect(
      Self.follows(".frame(minWidth: 44, minHeight: 44)", "struct PaneActionButtonStyle", in: pane, within: 500))
    #expect(Self.follows(".mobileDeleteConfirmation(", "private var moreActions", in: panel, within: 1400))
  }
}
