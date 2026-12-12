#if DEBUG
  import Foundation
  import Testing

  @testable import LorvexCore

  /// Check both the named tour entries and the long review four days before the tour.
  @Suite("Stress seed")
  struct LorvexStressSeedTests {
    @Test("seeds the named tour entries and the long daily review")
    func seedsTheTourAnchors() async throws {
      let service = try SwiftLorvexCoreService.inMemory()
      // Review writes are only allowed within a week of the workspace's current day.
      let today = try #require(try await service.loadToday().logicalDay)
      await LorvexStressSeed.apply(to: service, today: today, timezone: "America/Los_Angeles")

      let titles = try await service.loadTasksForDataExport().map(\.title)
      for (stop, prefix) in LorvexStressSeed.inspectorTasks {
        #expect(
          titles.contains { $0.hasPrefix(prefix) },
          "\(stop) needs a task whose title starts “\(prefix)”")
      }
      let lists = try await service.loadLists().lists.map(\.name)
      #expect(lists.contains { $0.hasPrefix(LorvexStressSeed.longListNamePrefix) })
      let habits = try await service.loadHabits(date: today).habits.map(\.name)
      #expect(habits.contains { $0.hasPrefix(LorvexStressSeed.longHabitNamePrefix) })

      // A failed seed write only logs a warning. Check what the tour can actually read.
      let reviewDay = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: -4))
      let review = try #require(try await service.loadDailyReview(date: reviewDay))
      #expect(review.summary.count > 200)
      #expect(review.mood == 2)
      #expect(review.energyLevel == 2)
      for section in [review.wins, review.blockers, review.learnings] {
        #expect((section?.count ?? 0) > 100)
      }
    }
  }
#endif
