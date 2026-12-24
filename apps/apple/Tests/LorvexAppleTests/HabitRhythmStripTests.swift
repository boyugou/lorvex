import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

@Suite("Habit rhythm strip")
struct HabitRhythmStripTests {
  private func calendar() -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    cal.locale = Locale(identifier: "en_US_POSIX")
    return cal
  }

  private func date(_ string: String) -> Date {
    let parts = string.split(separator: "-").compactMap { Int($0) }
    return calendar().date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))!
  }

  private func habit(
    frequencyType: String, weekdays: [Int]? = nil, perPeriodTarget: Int? = nil
  ) -> LorvexHabit {
    LorvexHabit(
      id: "h", name: "H", icon: nil, color: nil, cue: nil,
      frequencyType: frequencyType, targetCount: 1, completionsToday: 0,
      totalCompletions: 0, completionRate30d: 0, archived: false,
      weekdays: weekdays, perPeriodTarget: perPeriodTarget, dayOfMonth: nil)
  }

  @Test("Granularity follows the cadence")
  func granularity() {
    #expect(HabitRhythmStrip.granularity(forFrequencyType: "daily") == .day)
    #expect(HabitRhythmStrip.granularity(forFrequencyType: "weekly") == .week)
    #expect(HabitRhythmStrip.granularity(forFrequencyType: "times_per_week") == .week)
    #expect(HabitRhythmStrip.granularity(forFrequencyType: "monthly") == .month)
  }

  @Test("Daily shows 7 day cells with today last and ringed")
  func daily() {
    let cells = HabitRhythmStrip.cells(
      completions: ["2026-06-24", "2026-06-22"], habit: habit(frequencyType: "daily"),
      today: date("2026-06-24"), timeZone: calendar().timeZone)
    #expect(cells.count == 7)
    #expect(cells.last == HabitRhythmStrip.Cell(filled: true, isCurrent: true))
    #expect(cells[cells.count - 3].filled)  // two days ago (06-22)
    #expect(cells.filter(\.isCurrent).count == 1)
  }

  @Test("Daily counts keep partial days, skips and full days distinct through New Year")
  func dailyCounts() throws {
    var daily = habit(frequencyType: "daily")
    daily.targetCount = 8
    let cells = HabitRhythmStrip.cells(
      completions: ["2026-12-31"],
      dailyCounts: ["2026-12-29": 2, "2026-12-31": 9, "2027-01-01": 1],
      skips: ["2026-12-29", "2026-12-30"], habit: daily,
      today: date("2027-01-01"), timeZone: .gmt)
    #expect(cells.map(\.progress.completed) == [0, 0, 0, 2, 0, 9, 1])
    #expect(cells.allSatisfy { $0.progress.required == 8 })
    #expect(cells.filter(\.filled).count == 1)
    #expect(cells.filter(\.isSkipped).count == 1)
    #expect(cells[4].isSkipped)
    #expect(cells[3].isPartial && cells[6].isPartial)
  }

  /// 23:30 UTC on Wednesday, June 24 is already Thursday morning in Tokyo, so
  /// the Tokyo strip is the UTC strip moved on by one day. A strip that read
  /// the device's zone would label both the same.
  @Test("Day labels end on the weekday today falls on in the given zone")
  func dayLabelsFollowTheZone() throws {
    let instant = try #require(ISO8601DateFormatter().date(from: "2026-06-24T23:30:00Z"))
    let daily = habit(frequencyType: "daily")
    let utc = HabitRhythmStrip.dayLabels(habit: daily, today: instant, timeZone: calendar().timeZone)
    let tokyo = HabitRhythmStrip.dayLabels(
      habit: daily, today: instant, timeZone: try #require(TimeZone(identifier: "Asia/Tokyo")))
    #expect(utc.count == 7)
    #expect(tokyo == Array(utc.dropFirst()) + [try #require(utc.first)])
    #expect(
      HabitRhythmStrip.dayLabels(habit: habit(frequencyType: "weekly", weekdays: [2]), today: instant)
        .isEmpty)
  }

  @Test("A skipped day of a daily strip is a skipped cell; a check-in outranks the skip")
  func dailySkippedCells() {
    let cells = HabitRhythmStrip.cells(
      completions: ["2026-06-22"], skips: ["2026-06-22", "2026-06-23", "2026-06-24"],
      habit: habit(frequencyType: "daily"), today: date("2026-06-24"), timeZone: calendar().timeZone)
    #expect(cells[4] == HabitRhythmStrip.Cell(filled: true, isCurrent: false, isSkipped: false))
    #expect(cells[5] == HabitRhythmStrip.Cell(filled: false, isCurrent: false, isSkipped: true))
    // Today, skipped, keeps the current-period mark.
    #expect(cells[6] == HabitRhythmStrip.Cell(filled: false, isCurrent: true, isSkipped: true))
    #expect(cells.filter(\.isSkipped).count == 2)
  }

  @Test("A weekly or monthly strip never shows a skipped cell: a skip excuses one day, not a period")
  func longerPeriodsHaveNoSkippedCells() {
    for habit in [
      habit(frequencyType: "weekly", weekdays: [2]),
      habit(frequencyType: "times_per_week", perPeriodTarget: 3),
      habit(frequencyType: "monthly"),
    ] {
      let cells = HabitRhythmStrip.cells(
        completions: [], skips: ["2026-06-24", "2026-06-23"], habit: habit,
        today: date("2026-06-24"), timeZone: calendar().timeZone)
      #expect(cells.allSatisfy { !$0.isSkipped })
    }
  }

  @Test("Weekly buckets into 8 rolling weeks")
  func weekly() {
    // A completion three weeks before today fills a non-current week cell.
    let cells = HabitRhythmStrip.cells(
      completions: ["2026-06-03"],
      habit: habit(frequencyType: "weekly", weekdays: [2]),
      today: date("2026-06-24"), timeZone: calendar().timeZone)
    #expect(cells.count == 8)
    #expect(cells.last?.isCurrent == true)
    #expect(cells.last?.filled == false)  // current week had no completion
    #expect(cells.contains { $0.filled })
  }

  @Test("Weekly cells fill only after the cadence quota is met")
  func weeklyQuota() {
    let habit = habit(frequencyType: "times_per_week", perPeriodTarget: 3)
    let partial = HabitRhythmStrip.cells(
      completions: ["2026-06-22", "2026-06-23"], habit: habit,
      today: date("2026-06-24"), timeZone: calendar().timeZone)
    #expect(partial.last?.filled == false)
    let empty = HabitRhythmStrip.cells(
      completions: [], habit: habit, today: date("2026-06-24"), timeZone: calendar().timeZone)
    #expect(partial.last != empty.last, "Two check-ins must look different from none")

    let complete = HabitRhythmStrip.cells(
      completions: ["2026-06-22", "2026-06-23", "2026-06-24"], habit: habit,
      today: date("2026-06-24"), timeZone: calendar().timeZone)
    #expect(complete.last?.filled == true)
    #expect(partial.last?.progress == .init(completed: 2, required: 3))
    #expect(partial.last?.isPartial == true)
    #expect(complete.last?.isPartial == false)
    #expect(empty.last?.isPartial == false)
  }

  @Test("History counts met days and applies scheduled skips to just their week")
  func progressByWeek() {
    let cells = HabitRhythmStrip.cells(
      completions: ["2026-06-15", "2026-06-17", "2026-06-22", "2026-06-23"],
      skips: ["2026-06-19", "2026-06-23"],
      habit: habit(frequencyType: "weekly", weekdays: [0, 2, 4]),
      today: date("2026-06-24"), timeZone: .gmt)
    #expect(cells[5].progress == .init(completed: 0, required: 3))
    #expect(cells[6].progress == .init(completed: 2, required: 2))
    #expect(cells[7].progress == .init(completed: 1, required: 3))
  }

  @Test("Weekly cells use Monday based calendar weeks")
  func weeklyCalendarBoundary() {
    let cells = HabitRhythmStrip.cells(
      completions: ["2026-06-21"],
      habit: habit(frequencyType: "weekly", weekdays: [6]),
      today: date("2026-06-24"), timeZone: calendar().timeZone)
    #expect(cells.last?.filled == false, "the prior Sunday is not in the current Monday-first week")
    #expect(cells[cells.count - 2].filled == true)
  }

  @Test("A single Monday check-in fills exactly one week across year and daylight saving boundaries")
  func mondayDoesNotLeakIntoPreviousWeek() throws {
    for identifier in ["America/Los_Angeles", "Asia/Shanghai", "UTC"] {
      let zone = try #require(TimeZone(identifier: identifier))
      var local = calendar()
      local.timeZone = zone
      for monday in ["2026-03-09", "2026-11-02", "2027-01-04"] {
        let now = try #require(local.date(byAdding: .hour, value: 12, to: date(monday)))
        let cells = HabitRhythmStrip.cells(
          completions: [monday], habit: habit(frequencyType: "times_per_week", perPeriodTarget: 1),
          today: now, timeZone: zone)
        #expect(cells.filter(\.filled) == [.init(filled: true, isCurrent: true)])
      }
    }
  }

  @Test("Only scheduled skips excuse a day, only once, and an entirely skipped week stays unfilled")
  func scheduledSkips() {
    let weekly = habit(frequencyType: "weekly", weekdays: [0, 2])
    func filled(_ done: Set<String>, _ skips: Set<String>, for plan: LorvexHabit) -> Bool {
      HabitRhythmStrip.cells(
        completions: done, skips: skips, habit: plan,
        today: date("2026-06-24"), timeZone: calendar().timeZone
      ).last?.filled == true
    }
    let monday = "2026-06-22", tuesday = "2026-06-23", wednesday = "2026-06-24"
    #expect(filled([monday], [wednesday], for: weekly))
    #expect(!filled([monday], [monday, tuesday], for: weekly))
    #expect(!filled([monday, tuesday], [], for: weekly))
    #expect(!filled([], [monday, wednesday], for: weekly))
    let quota = habit(frequencyType: "times_per_week", perPeriodTarget: 2)
    #expect(!filled([monday], [wednesday], for: quota))
    #expect(filled([monday, tuesday], [], for: quota))
  }

  @Test("The spoken history has a unique period name for every mark, even across New Year")
  func periodLabels() {
    for type in ["daily", "weekly", "times_per_week", "monthly"] {
      let plan = habit(frequencyType: type)
      let now = date("2027-01-03")
      let zone = calendar().timeZone
      let labels = HabitRhythmStrip.periodLabels(habit: plan, today: now, timeZone: zone)
      let cells = HabitRhythmStrip.cells(completions: [], habit: plan, today: now, timeZone: zone)
      #expect(labels.count == cells.count)
      #expect(!labels.contains(""))
      #expect(Set(labels).count == cells.count)
    }
  }

  @Test("Monthly buckets into 6 calendar months")
  func monthly() {
    let cells = HabitRhythmStrip.cells(
      completions: ["2026-04-10"], habit: habit(frequencyType: "monthly"),
      today: date("2026-06-24"), timeZone: calendar().timeZone)
    #expect(cells.count == 6)
    // April is two months before June → the third-from-last cell is filled.
    #expect(cells[3] == HabitRhythmStrip.Cell(filled: true, isCurrent: false))
    #expect(cells.last == HabitRhythmStrip.Cell(filled: false, isCurrent: true))
  }
}

@Suite("Habit period progress")
struct HabitPeriodProgressTests {
  /// A habit as the core loads it for a day: `met` and `excused` are what it
  /// projects as `periodMetDays` and `periodExcusedDays` for that day.
  private func habit(
    freq: String, weekdays: [Int]? = nil, perPeriodTarget: Int? = nil, dayOfMonth: Int? = nil,
    target: Int = 1, today: Int = 0, met: Int = 0, excused: Int = 0, isSkipped: Bool = false
  ) -> LorvexHabit {
    LorvexHabit(
      id: "h", name: "H", icon: nil, color: nil, cue: nil, frequencyType: freq,
      targetCount: target, completionsToday: today, totalCompletions: 0, completionRate30d: 0,
      archived: false, weekdays: weekdays, perPeriodTarget: perPeriodTarget, dayOfMonth: dayOfMonth,
      periodMetDays: met, periodExcusedDays: excused, isSkipped: isSkipped)
  }

  @Test("The counted period is the day for any per-day target, else the cadence's own")
  func periodFollowsTargetThenCadence() {
    #expect(HabitPeriodProgress.period(for: habit(freq: "daily")) == .day)
    #expect(HabitPeriodProgress.period(for: habit(freq: "weekly", weekdays: [0, 2])) == .week)
    #expect(HabitPeriodProgress.period(for: habit(freq: "times_per_week", perPeriodTarget: 3)) == .week)
    #expect(HabitPeriodProgress.period(for: habit(freq: "monthly", dayOfMonth: 1)) == .month)
    #expect(
      HabitPeriodProgress.period(for: habit(freq: "weekly", weekdays: [0, 2], target: 3)) == .day,
      "a per-day target above one counts today's completions whatever the cadence")
  }

  @Test("Daily uses today's count against the per-day target")
  func daily() {
    let value = HabitPeriodProgress.current(habit: habit(freq: "daily", target: 8, today: 3))
    #expect(value == HabitPeriodProgress.Value(completed: 3, required: 8))
    #expect(!value.isComplete)
  }

  @Test("Times-a-week counts this week's met days toward N, not just today")
  func timesPerWeek() {
    let value = HabitPeriodProgress.current(
      habit: habit(freq: "times_per_week", perPeriodTarget: 3, met: 2))
    #expect(value == HabitPeriodProgress.Value(completed: 2, required: 3))
    #expect(!value.isComplete)
  }

  @Test("Specific weekdays complete only when the whole week's days are done")
  func weeklySpecificDays() {
    let value = HabitPeriodProgress.current(habit: habit(freq: "weekly", weekdays: [0, 2, 4], met: 3))
    #expect(value == HabitPeriodProgress.Value(completed: 3, required: 3))
    #expect(value.isComplete)
  }

  @Test("Weekly every-day progress requires all seven met days")
  func weeklyEveryDay() {
    let value = HabitPeriodProgress.current(habit: habit(freq: "weekly", weekdays: [], met: 1))
    #expect(value == HabitPeriodProgress.Value(completed: 1, required: 7))
    #expect(!value.isComplete)
  }

  @Test("Monthly is done when this month has a met day, and persists across days")
  func monthly() {
    let done = HabitPeriodProgress.current(habit: habit(freq: "monthly", dayOfMonth: 1, met: 1))
    #expect(done == HabitPeriodProgress.Value(completed: 1, required: 1))
    #expect(done.isComplete)
    #expect(!HabitPeriodProgress.current(habit: habit(freq: "monthly", dayOfMonth: 1)).isComplete)
  }

  @Test("Accumulative (multi-count) non-daily habits track today's count, not days-in-period")
  func accumulativeNonDailyTracksToday() {
    // A weekly/monthly habit whose per-day target is above one accrues within
    // the day, so each check-in must visibly fill the ring. Tracking
    // days-in-period (the single-count behavior) would leave taps with no
    // feedback — the bug where a "21×/day" weekly habit's ring never moved.
    let value = HabitPeriodProgress.current(
      habit: habit(freq: "weekly", weekdays: [0, 1, 2, 3, 4, 5, 6], target: 21, today: 5, met: 2))
    #expect(value == HabitPeriodProgress.Value(completed: 5, required: 21))
    #expect(!value.isComplete)

    let met = HabitPeriodProgress.current(habit: habit(freq: "weekly", weekdays: [0], target: 3, today: 3))
    #expect(met == HabitPeriodProgress.Value(completed: 3, required: 3))
    #expect(met.isComplete)
  }

  @Test("Each excused day of a pinned week lowers the requirement by one")
  func excusedPinnedDaysLowerTheWeeklyRequirement() {
    func required(_ excused: Int) -> Int {
      HabitPeriodProgress.current(habit: habit(freq: "weekly", weekdays: [0, 2, 4], excused: excused)).required
    }
    #expect(required(0) == 3)
    #expect(required(1) == 2)
    #expect(required(2) == 1)

    // The lowered requirement is what completes the week.
    let value = HabitPeriodProgress.current(
      habit: habit(freq: "weekly", weekdays: [0, 2, 4], met: 2, excused: 1))
    #expect(value == HabitPeriodProgress.Value(completed: 2, required: 2))
    #expect(value.isComplete)
  }

  @Test("Excusing every pinned day leaves a requirement of one, never zero")
  func weeklyRequirementKeepsAFloorOfOne() {
    #expect(HabitPeriodProgress.current(habit: habit(freq: "weekly", weekdays: [0, 2, 4], excused: 3)).required == 1)
    #expect(HabitPeriodProgress.current(habit: habit(freq: "weekly", weekdays: [2], excused: 1)).required == 1)
  }

  @Test("An every-day weekly habit loses one required day per excused day")
  func everyDayWeeklyHabit() {
    #expect(HabitPeriodProgress.current(habit: habit(freq: "weekly", weekdays: [], excused: 2)).required == 5)
  }

  @Test("Excused days change no other cadence's requirement")
  func otherCadencesIgnoreExcusedDays() {
    let quota = HabitPeriodProgress.current(
      habit: habit(freq: "times_per_week", perPeriodTarget: 3, excused: 2))
    #expect(quota == HabitPeriodProgress.Value(completed: 0, required: 3))

    let monthly = HabitPeriodProgress.current(habit: habit(freq: "monthly", dayOfMonth: 1, excused: 1))
    #expect(monthly == HabitPeriodProgress.Value(completed: 0, required: 1))

    let daily = HabitPeriodProgress.current(habit: habit(freq: "daily", target: 2, excused: 1, isSkipped: true))
    #expect(daily == HabitPeriodProgress.Value(completed: 0, required: 2))
  }

  @Test("Only a dial that counts today stands aside for a skipped day")
  func setAsideFollowsThePeriod() {
    #expect(HabitPeriodProgress.isSetAside(habit(freq: "daily", isSkipped: true)))
    #expect(!HabitPeriodProgress.isSetAside(habit(freq: "daily")))
    #expect(
      HabitPeriodProgress.isSetAside(habit(freq: "weekly", weekdays: [0], target: 3, isSkipped: true)),
      "a per-day target above one counts today's check-ins")
    #expect(!HabitPeriodProgress.isSetAside(habit(freq: "weekly", weekdays: [0, 2], isSkipped: true)))
    #expect(!HabitPeriodProgress.isSetAside(habit(freq: "times_per_week", perPeriodTarget: 3, isSkipped: true)))
    #expect(!HabitPeriodProgress.isSetAside(habit(freq: "monthly", dayOfMonth: 1, isSkipped: true)))
  }
}
