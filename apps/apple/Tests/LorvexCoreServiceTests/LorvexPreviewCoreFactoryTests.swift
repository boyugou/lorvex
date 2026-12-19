import Foundation
import Testing

@testable import LorvexCore

/// Pins the seeded preview-core fixture: every id and display value the
/// app-layer tests and previews reference must exist in the real store after
/// the seed replay, with the store's own derived state (list counts, habit
/// stats) agreeing with the fixture's described values.
@Suite("Preview core factory — seeded fixture contract")
struct LorvexPreviewCoreFactoryTests {
  @Test("seeded tasks are loadable by id with membership, children, and recurrence")
  func seededTasks() async throws {
    let core = try await LorvexPreviewCoreFactory.makeSeeded()

    let agenda = try await core.loadTask(id: LorvexPreviewSeedID.agendaTask)
    #expect(agenda.title == "Draft the team offsite agenda")
    #expect(agenda.status == .open)
    #expect(agenda.priority == .p1)
    #expect(agenda.listID == LorvexPreviewSeedID.appleNativeList)
    #expect(agenda.tags.sorted() == ["planning", "work"])
    #expect(
      agenda.checklistItems.map(\.id) == [
        LorvexPreviewSeedID.agendaChecklistConfirm, LorvexPreviewSeedID.agendaChecklistShare,
      ])
    #expect(agenda.checklistItems.first?.completedAt != nil)
    #expect(agenda.checklistItems.last?.completedAt == nil)

    let venue = try await core.loadTask(id: LorvexPreviewSeedID.venueTask)
    #expect(venue.listID == LorvexPreviewSeedID.inboxList)
    #expect(venue.dependsOn == [LorvexPreviewSeedID.agendaTask])
    #expect(venue.reminders.map(\.id) == [LorvexPreviewSeedID.venueReminder])
    // The reminder reads as coming up, 9:30 two days ahead on the seed's
    // clock, and is always more than a day away: one-day look-ahead tests
    // over the seed expect nothing.
    let reminderAt = try #require(venue.reminders.first.flatMap { TaskReminderDateTime.instant(from: $0.reminderAt) })
    var seedClock = Calendar(identifier: .gregorian)
    seedClock.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    #expect(seedClock.component(.hour, from: reminderAt) == 9)
    #expect(seedClock.component(.minute, from: reminderAt) == 30)
    #expect(reminderAt.timeIntervalSinceNow > 86_400)
    #expect(reminderAt.timeIntervalSinceNow < 3 * 86_400)

    let status = try await core.loadTask(id: LorvexPreviewSeedID.statusUpdateTask)
    #expect(status.recurrence?.freq == .weekly)
    #expect(status.recurrence?.byDay == ["MO"])

    let desk = try await core.loadTask(id: LorvexPreviewSeedID.standingDeskTask)
    #expect(desk.status == .someday)

    // The two terminal rows. `importRemoteTask` carries `completed` through on
    // its own; `cancelled` is replayed through the real cancel mutation, so
    // this also pins that the replay landed.
    let offsiteDates = try await core.loadTask(id: LorvexPreviewSeedID.offsiteDatesTask)
    #expect(offsiteDates.status == .completed)
    #expect(offsiteDates.listID == LorvexPreviewSeedID.appleNativeList)
    let secondMonitor = try await core.loadTask(id: LorvexPreviewSeedID.secondMonitorTask)
    #expect(secondMonitor.status == .cancelled)
    #expect(secondMonitor.listID == LorvexPreviewSeedID.inboxList)
  }

  @Test("seeded lists carry the live open/total counts")
  func seededLists() async throws {
    let core = try await LorvexPreviewCoreFactory.makeSeeded()
    let catalog = try await core.loadLists()
    // The someday task also lives in the Inbox: the real schema gives every
    // task a list (`list_id` defaults to the sentinel `'inbox'`), so it counts
    // toward the total but not the open bucket.
    let inbox = try #require(catalog.lists.first { $0.id == LorvexPreviewSeedID.inboxList })
    #expect(inbox.openCount == 1)
    #expect(inbox.totalCount == 3)
    let appleNative = try #require(catalog.lists.first { $0.id == LorvexPreviewSeedID.appleNativeList })
    #expect(appleNative.openCount == 2)
    #expect(appleNative.totalCount == 3)

    // The two halves of the progress rule, which the seed exists to show.
    // Abandoned work leaves the denominator, so the Inbox's cancelled row keeps
    // it at zero and no bar is drawn; `appleNativeList` has one finished task
    // of three and draws a third of a bar.
    #expect(inbox.progressFraction == 0)
    #expect(try #require(appleNative.progressFraction) == 1.0 / 3.0)
  }

  @Test("seeded habits reproduce the fixture's completion stats")
  func seededHabits() async throws {
    let core = try await LorvexPreviewCoreFactory.makeSeeded()
    let today = try #require(try await core.loadToday().logicalDay)
    let habits = try await core.loadHabits(date: today)
    let review = try #require(habits.habits.first { $0.id == LorvexPreviewSeedID.dailyReviewHabit })
    #expect(review.completionsToday == 1)
    #expect(review.totalCompletions == 12)
    let walk = try #require(habits.habits.first { $0.id == LorvexPreviewSeedID.eveningWalkHabit })
    #expect(walk.completionsToday == 0)
    #expect(walk.totalCompletions == 8)

    // The habits are seeded as long-standing, so each rate is a real trailing
    // 30-day figure (12 and 8 of 30 due days). Seeded at the current instant
    // they would instead be scored over the one day of the seed and read a
    // flat 100% and 0% beside their streaks.
    #expect(abs(review.completionRate30d - 12.0 / 30.0) < 0.02)
    #expect(abs(walk.completionRate30d - 8.0 / 30.0) < 0.02)
  }

  /// At 23:30 on 2026-11-11 in Los Angeles, ten days after clocks went back,
  /// stepping back in 24-hour steps put the 10th and 11th days before both on
  /// November 1, so the seed logged 11 check-ins where it meant 12.
  @Test("seeded check-in days are calendar days, across a clock change")
  func seedDaysAreCalendarDays() throws {
    let zone = try #require(TimeZone(identifier: "America/Los_Angeles"))
    let now = try #require(ISO8601DateFormatter().date(from: "2026-11-12T07:30:00Z"))
    let days = (0...11).map { LorvexPreviewCoreFactory.seedDay(daysAgo: $0, now: now, timeZone: zone) }
    #expect(days.first == "2026-11-11")
    #expect(days[10] == "2026-11-01")
    #expect(days[11] == "2026-10-31")
    #expect(Set(days).count == days.count)
  }

  @Test("seeded calendar event renders in its timeline window")
  func seededCalendar() async throws {
    let core = try await LorvexPreviewCoreFactory.makeSeeded()
    let timeline = try await core.loadCalendarTimeline(from: "2026-05-22", to: "2026-05-29")
    let event = try #require(timeline.events.first { $0.id == LorvexPreviewSeedID.migrationReviewEvent })
    #expect(event.title == "Swift migration review")
    #expect(event.startTime == "15:00")
    #expect(event.location == "Conference Room B")
  }

  @Test("seeded memory loads both entries with their content")
  func seededMemory() async throws {
    let core = try await LorvexPreviewCoreFactory.makeSeeded()
    let memory = try await core.loadMemory()
    let notes = try #require(memory.entries.first { $0.key == "notes_for_ai" })
    #expect(notes.content.contains("framework"))
    let laptop = try #require(memory.entries.first { $0.key == "new_laptop" })
    #expect(laptop.content.contains("export the database"))
  }

  @Test("seeded daily review is loadable at its historical date")
  func seededReview() async throws {
    let core = try await LorvexPreviewCoreFactory.makeSeeded()
    let review = try #require(try await core.loadDailyReview(date: "2026-05-22"))
    #expect(review.summary.contains("offsite"))
    #expect(review.mood == 4)
    #expect(review.linkedTaskIDs == [LorvexPreviewSeedID.agendaTask])
    #expect(review.linkedListIDs == [LorvexPreviewSeedID.appleNativeList])
  }
}
