import Foundation
import LorvexCore
@testable import LorvexMobile
import Testing

@Suite("Review period navigation")
struct MobileReviewPeriodTests {
  @Test("A week crossing New Year and an old daily link carry their years")
  func headings() {
    let locale = Locale(identifier: "en_US")
    let today = "2027-01-02"
    #expect(MobileReviewCalmCopy.shortDayHeading("2026-12-31", today: today, locale: locale).contains("2026"))
    #expect(!MobileReviewCalmCopy.shortDayHeading(today, today: today, locale: locale).contains("2027"))
    let span = MobileReviewCalmCopy.weekHeading(endingOn: today, today: today, locale: locale)
    #expect(span.contains("2026") && span.contains("2027") && span.contains("27"))
    #expect(!MobileReviewCalmCopy.dayHeading(today, today: today, locale: locale).contains("2027"))
    #expect(MobileReviewCalmCopy.dayHeading("2001-03-07", today: today, locale: locale).contains("2001"))
    let chinese = MobileReviewCalmCopy.weekHeading(
      endingOn: "2024-03-06", today: today, locale: Locale(identifier: "zh_CN"))
    #expect(chinese.contains("2月29") && chinese.contains("3月6"))
  }

  @Test("Day steps cross leap day, preserve read mode and stop at the logical day")
  @MainActor func stepDay() async throws {
    let core = try await makeSeededInMemoryCore()
    let store = MobileStore(core: core, todayString: { seedToday() })
    await store.refresh()
    let today = store.logicalTodayString
    await store.selectReviewDay("2000-03-01")
    await store.stepReviewDay(by: -1)
    #expect(store.selectedReviewDate == "2000-02-29")
    #expect(!store.selectedReviewDayIsEditable)
    await store.stepReviewDay(by: 1)
    #expect(store.selectedReviewDate == "2000-03-01")
    await store.returnReviewToToday()
    await store.stepReviewDay(by: -1)
    #expect(store.selectedReviewDayIsEditable)
    store.dailyReviewDraft.summary = "Yesterday only"
    let yesterday = store.selectedReviewDate
    await store.stepReviewDay(by: 1)
    await store.stepReviewDay(by: 1)
    #expect(store.selectedReviewDate == today)
    #expect(try await core.loadDailyReview(date: yesterday)?.summary == "Yesterday only")
    await store.selectReviewDay(yesterday)
    await store.stepReviewDay(by: -1)
    #expect(!store.selectedReviewDayIsEditable)
  }

  @Test("Choosing an end day loads exactly its seven days and leaves the open daily entry intact")
  @MainActor func chooseEnd() async throws {
    let core = try await makeSeededInMemoryCore()
    let first = "2000-12-29"
    let last = "2001-01-04"
    for date in ["2000-12-28", first, last, "2001-01-05"] {
      _ = try await core.importDailyReview(
        date: date, summary: date, mood: nil, energyLevel: nil, wins: nil, blockers: nil, learnings: nil)
    }
    let store = MobileStore(core: core, todayString: { seedToday() })
    await store.refresh()
    let initial = store.snapshot.weeklyReview?.windowTitle
    let selected = store.selectedReviewDate
    await store.selectReviewWeek(endingOn: last)
    #expect(store.weeklyReviewAnchor == last)
    #expect(store.snapshot.weeklyReview?.windowTitle == "\(first) - \(last)")
    #expect(store.weekReviewDigest.map(\.date) == [last, first])
    await store.stepReviewWeek(by: -1)
    #expect(store.weeklyReviewAnchor == "2000-12-28")
    #expect(store.weekReviewDigest.map(\.date) == ["2000-12-28"])
    await store.selectReviewWeek(endingOn: seedToday())
    #expect(store.weeklyReviewAnchor == nil)
    #expect(store.snapshot.weeklyReview?.windowTitle == initial)
    #expect(store.selectedReviewDate == selected)
    #expect(store.weekReviewDigest.allSatisfy { $0.date > last })
  }
}
