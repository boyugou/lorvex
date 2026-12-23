import Foundation
import LorvexCore
import LorvexWidgetKitSupport
import Testing

@testable import LorvexMobile
@testable import LorvexWatch

private final class AcceptingForwarder: LorvexWatchMutationForwarding, @unchecked Sendable {
  func forward(_ mutation: LorvexWatchMutation) async throws {}
}

/// The Watch cannot read the phone's database, and the phone app sleeps at
/// midnight. The replica therefore carries the day after its own, and the wrist
/// turns to it when that day begins.
@Suite("The Watch's next day")
@MainActor
struct WatchNextDayTests {
  /// A phone with a paired Watch: its replica on disk as the Watch keeps it,
  /// and the file its widgets read.
  private struct Phone {
    let directory: URL
    let publisher: MobileFileWidgetSnapshotPublisher
    var widgetFile: URL { directory.appendingPathComponent("widget_snapshot.json") }
    var replica: URL { directory.appendingPathComponent("watch_replica_v1.json") }

    init(core: SwiftLorvexCoreService, hasWatch: Bool = true) throws {
      let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("watch-next-day-\(UUID().uuidString)", isDirectory: true)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let replica = directory.appendingPathComponent("watch_replica_v1.json")
      self.directory = directory
      publisher = MobileFileWidgetSnapshotPublisher(
        snapshotURL: directory.appendingPathComponent("widget_snapshot.json"),
        reloadTrigger: .init(reload: {}),
        mirror: { snapshot in
          let envelope = try? await WatchSnapshotReplicaMirror.envelope(
            for: snapshot, commandService: core)
          try? envelope?.wireData().write(to: replica, options: .atomic)
        },
        mirrorIsReachable: { hasWatch })
    }

    func publish(from core: SwiftLorvexCoreService) async throws -> WidgetSnapshotSource {
      let source = try await core.loadWidgetSnapshotSource(
        date: nil, includesNextDay: publisher.wantsNextDay)
      _ = try await publisher.publish(source: source)
      return source
    }

    func replicaSnapshot() throws -> WidgetSnapshot {
      try LorvexWatchReplicaFile.decode(Data(contentsOf: replica)).snapshot
    }
  }

  /// `clock` on `day`, in the timezone the day belongs to.
  private func instant(_ day: String, _ clock: String, in timezone: String) throws -> Date {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = try #require(TimeZone(identifier: timezone))
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    return try #require(formatter.date(from: "\(day) \(clock)"))
  }

  private struct Day {
    let core: SwiftLorvexCoreService
    let phone: Phone
    let today: String
    let tomorrow: String
    let timezone: String
    let unfinished: LorvexTask
  }

  /// A day with one task left, one for tomorrow, one for the day after, and a
  /// habit already checked in.
  private func makeDay() async throws -> Day {
    let core = try makeInMemoryCore()
    let first = try await core.loadWidgetSnapshotSource(date: nil)
    let today = first.logicalDay
    let tomorrow = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: 1))
    func planned(_ title: String, inDays days: Int) async throws -> LorvexTask {
      let day = try #require(LorvexDateFormatters.ymdUTCAddingDays(today, days: days))
      return try await core.createTask(
        .init(title: title, plannedDate: LorvexDateFormatters.ymdUTC.date(from: day)))
    }
    let unfinished = try await planned("Left from today", inDays: 0)
    _ = try await planned("For tomorrow", inDays: 1)
    _ = try await planned("For the day after", inDays: 2)
    let habit = try await core.createHabit(name: "Drink water", cue: nil, targetCount: 1)
    _ = try await core.completeHabit(id: habit.id, date: today)
    let phone = try Phone(core: core)
    _ = try await phone.publish(from: core)
    return Day(
      core: core, phone: phone, today: today, tomorrow: tomorrow, timezone: first.timezone,
      unfinished: unfinished)
  }

  @Test("after midnight the Watch lists the new day without hearing from the phone")
  func theWatchTurnsToTheNextDay() async throws {
    let day = try await makeDay()
    defer { try? FileManager.default.removeItem(at: day.phone.directory) }
    let clock = Locked(try instant(day.today, "23:30", in: day.timezone))
    let watch = LorvexWatchStore(
      snapshotURL: day.phone.replica, now: { clock.value }, mutationForwarder: AcceptingForwarder())
    await watch.refresh()
    #expect(watch.logicalDay == day.today)
    #expect(watch.tasks.map(\.title) == ["Left from today"])
    #expect(watch.habits.map(\.isDoneToday) == [true])

    clock.value = try instant(day.tomorrow, "07:00", in: day.timezone)
    await watch.refresh()
    #expect(watch.error == nil)
    #expect(watch.logicalDay == day.tomorrow)
    #expect(Set(watch.tasks.map(\.title)) == ["Left from today", "For tomorrow"])
    #expect(watch.habits.map(\.isDoneToday) == [false], "yesterday's check-in is not today's")
    #expect(watch.completedTodayCount == 0)

    // Two days on nothing is known about the day, and the page says so.
    let later = try #require(LorvexDateFormatters.ymdUTCAddingDays(day.today, days: 2))
    clock.value = try instant(later, "07:00", in: day.timezone)
    await watch.refresh()
    #expect(watch.needsReplica)
  }

  @Test("a task completed before midnight is gone after it, and not counted as done that day")
  func aLateCompletionStaysOnItsDay() async throws {
    let day = try await makeDay()
    defer { try? FileManager.default.removeItem(at: day.phone.directory) }
    let morning = try instant(day.tomorrow, "07:00", in: day.timezone)
    let watch = LorvexWatchStore(
      snapshotURL: day.phone.replica, now: { morning }, mutationForwarder: AcceptingForwarder())
    watch.updateDeliveryStatus(
      LorvexWatchDeliveryStatus(pendingCommands: [
        LorvexWatchPendingCommand(
          id: "c1", sequence: 1, mutation: .completeTask(id: day.unfinished.id),
          createdAt: try instant(day.today, "23:50", in: day.timezone))
      ]))
    await watch.refresh()
    #expect(watch.tasks.map(\.title) == ["For tomorrow"])
    #expect(watch.completedTodayCount == 0)
  }

  @Test("the watch face holds the new day from midnight on")
  func theComplicationTurnsAtMidnight() async throws {
    let day = try await makeDay()
    defer { try? FileManager.default.removeItem(at: day.phone.directory) }
    let evening = try instant(day.today, "21:00", in: day.timezone)
    let midnight = try instant(day.tomorrow, "00:00", in: day.timezone)
    let timeline = LorvexWatchComplicationEntryMapper.timeline(
      from: .snapshot(try day.phone.replicaSnapshot()), at: evening)
    #expect(timeline.entries.first?.model.remainingCount == 1)
    let last = try #require(timeline.entries.last)
    #expect(last.date == midnight)
    #expect(last.model.state != .fallback)
    #expect(last.model.remainingCount == 2)

    let reloaded = LorvexWatchComplicationEntryMapper.timeline(
      from: .snapshot(try day.phone.replicaSnapshot()), at: midnight.addingTimeInterval(3_600))
    #expect(reloaded.entries.first?.model.remainingCount == 2)
  }

  @Test("the widgets' file stays without the next day, and a phone without a Watch does not read it")
  func onlyTheWatchCarriesTheNextDay() async throws {
    let day = try await makeDay()
    defer { try? FileManager.default.removeItem(at: day.phone.directory) }
    let file = try JSONDecoder().decode(
      WidgetSnapshot.self, from: Data(contentsOf: day.phone.widgetFile))
    #expect(file.nextDay == nil)
    #expect(try day.phone.replicaSnapshot().nextDay?.logicalDay == day.tomorrow)

    let alone = try Phone(core: day.core, hasWatch: false)
    defer { try? FileManager.default.removeItem(at: alone.directory) }
    let source = try await alone.publish(from: day.core)
    #expect(source.nextDay == nil)
  }

  @Test("the next day gives way to the transfer limit before the day itself does")
  func theNextDayGivesWayFirst() throws {
    func tasks(_ range: ClosedRange<Int>) -> [WidgetSnapshot.TodayTask] {
      range.map { index in
        .init(
          id: String(format: "00000000-0000-4000-8000-%012d", index),
          // A quote takes two bytes in the copy, so these run to about 1.5 KB.
          title: String(repeating: "x", count: 600) + String(repeating: "\"", count: 400), status: "open", dueDate: nil,
          priority: 1,
          listID: nil, estimatedMinutes: nil)
      }
    }
    func projected(today: Int, next: Int) throws -> WidgetSnapshot {
      let stats = WidgetSnapshot.Stats(todayCount: today, overdueCount: 0, dueTodayCount: 0)
      let source = WidgetSnapshot(
        generatedAt: "2026-07-16T12:00:00Z", timezone: "UTC", logicalDay: "2026-07-16", stats: stats,
        briefing: nil, tasks: tasks(1...today),
        nextDay: .init(logicalDay: "2026-07-17", stats: stats, tasks: tasks(1...next), habits: []))
      return try JSONDecoder().decode(
        WidgetSnapshot.self, from: WatchReplicaSnapshotProjector().encodedSnapshot(from: source))
    }
    let both = try projected(today: 10, next: 10)
    #expect(both.tasks.count == 10)
    #expect(both.nextDay?.tasks.count == 10)

    let shortened = try projected(today: 20, next: 20)
    #expect(shortened.tasks.count == 20)
    let next = try #require(shortened.nextDay)
    #expect((6..<20).contains(next.tasks.count))
    #expect(next.stats.todayCount == 20, "the wrist still counts the rest")
  }
}

/// A value a test changes while a store reads it.
private final class Locked<Value: Sendable>: @unchecked Sendable {
  private let lock = NSLock()
  private var stored: Value
  init(_ value: Value) { stored = value }
  var value: Value {
    get { lock.withLock { stored } }
    set { lock.withLock { stored = newValue } }
  }
}
