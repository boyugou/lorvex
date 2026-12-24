import CoreSpotlight
import Foundation
import Testing

@testable import LorvexApple
@testable import LorvexCore

@Test
func spotlightTaskDocumentNamesItsDueDayWithoutATime() throws {
  let due = try #require(LorvexDateFormatters.utcMidnight(ofDayKey: "2026-12-27"))
  let dated = SpotlightDocument(task: .init(id: "a", title: "Submit the timesheet", dueDate: due))
  let open = SpotlightDocument(task: .init(id: "a", title: "Submit the timesheet", dueDate: nil))

  let attributes = dated.searchableItem(inGroup: 3).attributeSet
  #expect(attributes.title == "Submit the timesheet")
  #expect(attributes.contentDescription == "Due Dec 27, 2026")
  #expect(attributes.dueDate == nil, "the system adds 12:00 AM to it")
  #expect(open.searchableItem(inGroup: 3).attributeSet.contentDescription == nil)
  #expect(dated.fingerprint != open.fingerprint)
}

@Test
func spotlightListDocumentIndexesNameOnly() {
  let list = LorvexList(
    id: "list-abc",
    name: "Work Projects",
    color: nil,
    icon: nil,
    description: "All work-related projects",
    openCount: 3,
    totalCount: 5,
    updatedAt: "2026-05-24"
  )
  let doc = SpotlightDocument(list: list)

  #expect(doc.identifier == "lorvex-list:list-abc")
  #expect(doc.title == "Work Projects")
  #expect(doc.route.url == URL(string: "lorvex://list/list-abc")!)

  // The free-text description must not reach the system index.
  let attributes = doc.searchableItem(inGroup: 3).attributeSet
  #expect(attributes.title == "Work Projects")
  #expect(attributes.contentDescription == nil)
}

@Test
func spotlightHabitDocumentIndexesNameOnly() {
  let habit = LorvexHabit(
    id: "habit-run",
    name: "Morning Run",
    icon: nil,
    color: nil,
    cue: "After alarm goes off",
    frequencyType: "daily",
    targetCount: 1,
    completionsToday: 0,
    totalCompletions: 42,
    completionRate30d: 0.9,
    archived: false
  )
  let doc = SpotlightDocument(habit: habit)

  #expect(doc.identifier == "lorvex-habit:habit-run")
  #expect(doc.title == "Morning Run")
  #expect(doc.route.url == URL(string: "lorvex://habit/habit-run")!)

  // The free-text cue must not reach the system index.
  let attributes = doc.searchableItem(inGroup: 3).attributeSet
  #expect(attributes.title == "Morning Run")
  #expect(attributes.contentDescription == nil)
}

@Test
func spotlightDailyReviewDocumentIndexesDateTitleOnly() {
  let review = DailyReviewEntry(
    date: "2026-05-24",
    summary: "Productive day shipping Spotlight indexing.",
    mood: 4,
    energyLevel: 3,
    wins: nil,
    blockers: nil,
    learnings: nil,
    timezone: nil,
    updatedAt: nil,
    linkedTaskIDs: [],
    linkedListIDs: []
  )
  let doc = SpotlightDocument(review: review)

  #expect(doc.identifier == "lorvex-review:2026-05-24")
  #expect(doc.title == "Daily Review May 24, 2026")
  #expect(doc.route.url == URL(string: "lorvex://review/2026-05-24")!)

  // The personal review summary must not reach the system index.
  let attributes = doc.searchableItem(inGroup: 3).attributeSet
  #expect(attributes.title == "Daily Review May 24, 2026")
  #expect(attributes.contentDescription == nil)
}

@Test
func spotlightCalendarEventDocumentIndexesTitleOnly() {
  let event = CalendarSearchIndexEntry(eventID: "event-planning", title: "Planning Block")
  let doc = SpotlightDocument(event: event)

  #expect(doc.identifier == "lorvex-calendar-event:event-planning")
  #expect(doc.title == "Planning Block")
  #expect(doc.route.url == URL(string: "lorvex://event/event-planning")!)

  // The event time, location, and source must not reach the system index.
  let attributes = doc.searchableItem(inGroup: 3).attributeSet
  #expect(attributes.title == "Planning Block")
  #expect(attributes.contentDescription == nil)
  #expect(attributes.keywords == nil)
}
