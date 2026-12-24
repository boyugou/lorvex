import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

/// On the Mac, Cancel and Escape ask before a create or edit sheet loses words. What a sheet
/// offers to pick, such as a color, a time or a rhythm, closes in one step.
@MainActor
@Suite("Cancel in a Mac draft sheet")
struct DraftSheetCancelTests {
  @Test("a list's name and description are writing, its icon and color are not")
  func list() {
    let stored = LorvexList(
      id: "list", name: "Apple Platform", color: "#007AFF", icon: "apple.logo",
      description: "Ship the native apps", openCount: 3, totalCount: 5, updatedAt: "2026-05-23T09:00:00Z")
    for draft in [ListDraft(), ListDraft(editing: stored)] {
      let (name, description) = (draft.name, draft.description)
      draft.icon = "hammer"
      draft.color = "#FF9500"
      draft.name += " "
      draft.description += "\n"
      #expect(!draft.holdsWriting)
      draft.name = "Errands"
      #expect(draft.holdsWriting)
      draft.name = name
      draft.description = "Everything for the trip"
      #expect(draft.holdsWriting)
      draft.description = description
      #expect(!draft.holdsWriting)
    }
  }

  @Test("a new habit's name and encouragement are writing, its rhythm and goal are not")
  func habit() {
    let draft = HabitDraft()
    draft.cadenceMode = .monthly
    draft.milestoneTargetText = "21"
    draft.reminderTimes = ["07:30"]
    draft.name = "  "
    #expect(!draft.holdsWriting)
    draft.name = "Read"
    #expect(draft.holdsWriting)
    draft.name = ""
    draft.cue = "Before breakfast"
    #expect(draft.holdsWriting)
  }

  @Test("an event's title, place and notes are writing, its time and color are not")
  func event() {
    let day = Date(timeIntervalSince1970: 1_800_000_000)
    let stored = CalendarTimelineEvent(
      id: "event", title: "Design review", source: "lorvex", editable: true, startDate: "2027-01-15",
      startTime: "10:00", endDate: nil, endTime: "11:00", allDay: false, location: "Studio",
      notes: "Bring the deck", color: nil, eventType: "event", timezone: nil, isRecurring: false)
    let new = CalendarEventDraft(timing: .nextHourBlock(after: day, calendar: .current))
    for draft in [new, CalendarEventDraft(editing: stored, fallbackDay: day, fallbackTimeZone: .current)] {
      draft.timing.allDay = true
      draft.color = "#FF9500"
      draft.title += " "
      #expect(!draft.holdsWriting)
      for field in [\CalendarEventDraft.title, \.location, \.notes] {
        let opened = draft[keyPath: field]
        draft[keyPath: field] = "Bring a field notebook"
        #expect(draft.holdsWriting)
        draft[keyPath: field] = opened
      }
      #expect(!draft.holdsWriting)
    }
  }
}
