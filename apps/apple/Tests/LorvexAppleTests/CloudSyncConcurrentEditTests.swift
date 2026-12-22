import CloudKit
import Foundation
import GRDB
import LorvexDomain
import LorvexSync
import LorvexWorkflow
import Testing

@testable import LorvexCloudSync
@testable import LorvexCore

/// Two devices change the same record while apart. Whichever way the later
/// device learns of the earlier edit, both devices end with both changes.
@Suite struct CloudSyncConcurrentEditTests {
  struct Device {
    let core: SwiftLorvexCoreService
    let sync: TestCloudSync

    init() async throws {
      core = try SwiftLorvexCoreService.inMemory()
      sync = TestCloudSync(store: core)
      _ = await sync.controller.start()
    }

    /// Everything waiting to be sent, taken as saved by CloudKit.
    @discardableResult
    func upload() async -> [CKRecord] {
      await sync.controller.noteLocalChanges()
      let records = await sync.controller.nextBatch(scope: .all)
      await sync.controller.handleSentRecords(saved: records, failed: [])
      return records
    }

    func receive(_ records: [CKRecord]) async {
      await sync.controller.handleFetchedRecords(records.map { $0.copy() as! CKRecord })
      await sync.controller.handleDidFetchChanges()
    }

    /// Sends everything waiting to a server that already holds `records`.
    func sendMeeting(_ records: [CKRecord]) async {
      await sync.controller.noteLocalChanges()
      let batch = await sync.controller.nextBatch(scope: .all)
      var saved: [CKRecord] = []
      var failed: [(CKRecord, CKError)] = []
      for record in batch {
        if let server = records.first(where: { $0.recordID == record.recordID }) {
          failed.append(
            (
              record,
              CKError(
                .serverRecordChanged,
                userInfo: [
                  CKRecordChangedErrorServerRecordKey: server,
                  CKRecordChangedErrorClientRecordKey: record,
                ])
            ))
        } else {
          saved.append(record)
        }
      }
      await sync.controller.handleSentRecords(saved: saved, failed: failed)
    }

    /// What this device keeps of iCloud's change tag for a record.
    func tag(of recordName: String) async -> Data? {
      await sync.fields.systemFields(
        accountIdentifier: "account-a", zoneName: CloudSyncController.zoneName, recordName: recordName)
    }

    func row(_ sql: String, _ id: String) throws -> [String] {
      try core.read { db in
        try #require(try Row.fetchOne(db, sql: sql, arguments: [id])).map {
          String.fromDatabaseValue($0.1) ?? "nil"
        }
      }
    }
  }

  enum Meeting: CaseIterable { case fetch, send }
  enum Order: CaseIterable { case earlier, later }

  /// Shares what `create` makes, has `theirs` and `mine` edit it while apart,
  /// and lets `mine` meet the other edit. Returns what both then hold.
  private func meet<ID: Sendable>(
    _ meeting: Meeting, theirEdit order: Order,
    create: (SwiftLorvexCoreService) async throws -> ID,
    theirs: (SwiftLorvexCoreService, ID) async throws -> Void,
    mine: (SwiftLorvexCoreService, ID) async throws -> Void
  ) async throws -> (mine: Device, theirs: Device, id: ID) {
    let (a, b) = (try await Device(), try await Device())
    let id = try await create(a.core)
    await b.receive(await a.upload())
    await b.upload()
    if order == .earlier { try await theirs(b.core, id) }
    try await Task.sleep(for: .milliseconds(3))
    try await mine(a.core, id)
    try await Task.sleep(for: .milliseconds(3))
    if order == .later { try await theirs(b.core, id) }
    let sent = await b.upload()
    switch meeting {
    case .fetch: await a.receive(sent)
    case .send: await a.sendMeeting(sent)
    }
    await b.receive(await a.upload())
    return (a, b, id)
  }

  @Test(arguments: Meeting.allCases, Order.allCases)
  func aListKeepsBothChanges(meeting: Meeting, order: Order) async throws {
    let result = try await meet(meeting, theirEdit: order) {
      try await $0.createList(name: "Garden", description: nil, color: nil, icon: nil, aiNotes: nil).id
    } theirs: {
      _ = try await $0.updateList(
        id: $1, name: "Garden and shed", description: .unset, color: nil, icon: nil)
    } mine: {
      _ = try await $0.updateList(
        id: $1, name: nil, description: .set("Spring work"), color: "#336699", icon: nil)
    }
    for device in [result.mine, result.theirs] {
      #expect(
        try device.row("SELECT name, description, color FROM lists WHERE id = ?", result.id)
          == ["Garden and shed", "Spring work", "#336699"])
    }
  }

  @Test(arguments: Meeting.allCases, Order.allCases)
  func aHabitTakesItsScheduleFromOneSide(meeting: Meeting, order: Order) async throws {
    let result = try await meet(meeting, theirEdit: order) {
      try await $0.createHabit(name: "Read", cue: nil, targetCount: 1).id
    } theirs: {
      _ = try await $0.updateHabit(
        id: $1, name: nil, cue: .set("After dinner"), color: nil, icon: nil, targetCount: nil,
        archived: nil, cadence: nil, milestoneTarget: .unset)
    } mine: {
      _ = try await $0.updateHabit(
        id: $1, name: nil, cue: .unset, color: nil, icon: nil, targetCount: 3,
        archived: nil, cadence: HabitCadenceInput(frequencyType: "weekly", weekdays: [1, 3]), milestoneTarget: .unset)
    }
    for device in [result.mine, result.theirs] {
      #expect(
        try device.row(
          """
          SELECT cue, frequency_type, CAST(target_count AS TEXT),
            (SELECT group_concat(weekday) FROM habit_weekdays WHERE habit_id = habits.id)
          FROM habits WHERE id = ?
          """, result.id) == ["After dinner", "weekly", "3", "1,3"])
    }
  }

  @Test(arguments: Meeting.allCases, Order.allCases)
  func aTickedChecklistItemStaysTickedWhenItsTextChanges(meeting: Meeting, order: Order) async throws {
    let result = try await meet(meeting, theirEdit: order) { core in
      let task = try await core.createTask(title: "Pack", notes: "")
      return try #require(
        try await core.addTaskChecklistItem(taskID: task.id, text: "Tent").checklistItems.first
      ).id
    } theirs: {
      _ = try await $0.updateTaskChecklistItem(itemID: $1, text: "Tent and pegs")
    } mine: {
      _ = try await $0.toggleTaskChecklistItem(itemID: $1, completed: true)
    }
    for device in [result.mine, result.theirs] {
      #expect(
        try device.row(
          "SELECT text, (completed_at IS NOT NULL) || '' FROM task_checklist_items WHERE id = ?",
          result.id) == ["Tent and pegs", "1"])
    }
  }

  @Test(arguments: Meeting.allCases, Order.allCases)
  func aFieldBothChangedFollowsTheLaterEdit(meeting: Meeting, order: Order) async throws {
    let result = try await meet(meeting, theirEdit: order) {
      try await $0.createList(name: "Garden", description: nil, color: nil, icon: nil, aiNotes: nil).id
    } theirs: {
      _ = try await $0.updateList(id: $1, name: "Theirs", description: .unset, color: nil, icon: nil)
    } mine: {
      _ = try await $0.updateList(
        id: $1, name: "Mine", description: .set("Spring work"), color: nil, icon: nil)
    }
    for device in [result.mine, result.theirs] {
      #expect(
        try device.row("SELECT name, description FROM lists WHERE id = ?", result.id)
          == [order == .later ? "Theirs" : "Mine", "Spring work"])
    }
  }

  /// The device that combines the edits has never sent this record itself. Its
  /// checklist item arrived before the task and waited for it.
  @Test(arguments: [false, true])
  func aDeviceThatOnlyReceivedARecordCombinesToo(itemArrivesFirst: Bool) async throws {
    let (a, b) = (try await Device(), try await Device())
    let task = try await a.core.createTask(title: "Pack", notes: "")
    let item = try #require(
      try await a.core.addTaskChecklistItem(taskID: task.id, text: "Tent").checklistItems.first
    ).id
    let records = await a.upload()
    if itemArrivesFirst {
      let isItem = { (record: CKRecord) in
        guard case .decoded(let envelope) = CloudSyncEnvelopeRecord.decode(record) else { return false }
        return envelope.entityType == .taskChecklistItem
      }
      #expect(records.filter(isItem).count == 1)
      await b.receive(records.filter(isItem))
      await b.receive(records.filter { !isItem($0) })
    } else {
      await b.receive(records)
    }
    #expect(await b.upload().isEmpty)

    _ = try await a.core.updateTaskChecklistItem(itemID: item, text: "Tent and pegs")
    try await Task.sleep(for: .milliseconds(3))
    _ = try await b.core.toggleTaskChecklistItem(itemID: item, completed: true)
    await b.receive(await a.upload())
    await a.receive(await b.upload())

    for device in [a, b] {
      #expect(
        try device.row(
          "SELECT text, (completed_at IS NOT NULL) || '' FROM task_checklist_items WHERE id = ?",
          item) == ["Tent and pegs", "1"])
    }
  }

  /// Each device wrote its own review of the day, so neither started from the other's.
  @Test(arguments: Meeting.allCases, Order.allCases)
  func twoReviewsOfOneDayAreFilledFromBoth(meeting: Meeting, order: Order) async throws {
    let result = try await meet(meeting, theirEdit: order) {
      try $0.read { try WorkflowTimezone.todayYmdForConn($0) }
    } theirs: {
      _ = try await $0.upsertDailyReviewPreservingLinks(
        date: $1, summary: "A long walk", mood: nil, energyLevel: nil, wins: nil, blockers: nil,
        learnings: "Leave earlier")
    } mine: {
      _ = try await $0.upsertDailyReviewPreservingLinks(
        date: $1, summary: "A long walk", mood: 4, energyLevel: nil, wins: "Finished", blockers: nil,
        learnings: nil)
    }
    for device in [result.mine, result.theirs] {
      #expect(
        try device.row(
          "SELECT summary, mood || '', wins, learnings FROM daily_reviews WHERE date = ?", result.id)
          == ["A long walk", "4", "Finished", "Leave earlier"])
    }
  }

  // MARK: - Check-ins

  private static let day = "2026-03-02"

  private func count(_ device: Device, _ habit: String) throws -> [String] {
    try device.row(
      "SELECT value || '' FROM habit_completions WHERE habit_id = ? AND completed_date = '\(Self.day)'",
      habit)
  }

  @Test(arguments: Meeting.allCases, Order.allCases)
  func checkInsOnBothDevicesAddUp(meeting: Meeting, order: Order) async throws {
    let result = try await meet(meeting, theirEdit: order) {
      let habit = try await $0.createHabit(name: "Water", cue: nil, targetCount: 8).id
      _ = try await $0.completeHabit(id: habit, date: Self.day)
      return habit
    } theirs: {
      _ = try await $0.adjustHabitCompletion(id: $1, date: Self.day, delta: 2)
    } mine: {
      _ = try await $0.completeHabit(id: $1, date: Self.day)
    }
    #expect(try count(result.mine, result.id) == ["4"])
    #expect(try count(result.theirs, result.id) == ["4"])
  }

  @Test(arguments: Meeting.allCases, [(goal: 8, total: "3"), (goal: 1, total: "1")])
  func theFirstCheckInsOfADayAddUpToTheGoal(
    meeting: Meeting, habit: (goal: Int, total: String)
  ) async throws {
    let result = try await meet(meeting, theirEdit: .earlier) {
      try await $0.createHabit(name: "Water", cue: nil, targetCount: habit.goal).id
    } theirs: {
      _ = try await $0.adjustHabitCompletion(id: $1, date: Self.day, delta: 2)
    } mine: {
      _ = try await $0.completeHabit(id: $1, date: Self.day)
    }
    #expect(try count(result.mine, result.id) == [habit.total])
    #expect(try count(result.theirs, result.id) == [habit.total])
  }

  /// The reply to a save was lost, so the device does not know iCloud took it.
  /// Its own record coming back is not another device's check-in.
  @Test(arguments: Meeting.allCases)
  func aCheckInWhoseReplyWasLostIsCountedOnce(meeting: Meeting) async throws {
    let device = try await Device()
    let habit = try await device.core.createHabit(name: "Water", cue: nil, targetCount: 8).id
    _ = try await device.core.completeHabit(id: habit, date: Self.day)
    await device.upload()
    _ = try await device.core.completeHabit(id: habit, date: Self.day)
    await device.sync.controller.noteLocalChanges()
    let taken = await device.sync.controller.nextBatch(scope: .all)
    await device.sync.controller.handleSentRecords(
      saved: [], failed: taken.map { ($0, CKError(.serverResponseLost)) })
    try await Task.sleep(for: .milliseconds(3))
    _ = try await device.core.completeHabit(id: habit, date: Self.day)

    switch meeting {
    case .fetch: await device.receive(taken)
    case .send: await device.sendMeeting(taken)
    }

    #expect(try count(device, habit) == ["3"])
  }

  /// A check-in iCloud took, whether the reply came back or was lost and the
  /// record was sent a second time. A later one from another device builds on it.
  @Test(arguments: [false, true])
  func aCheckInICloudTookIsCountedOnce(replyWasLost: Bool) async throws {
    let (a, b) = (try await Device(), try await Device())
    let habit = try await a.core.createHabit(name: "Water", cue: nil, targetCount: 8).id
    _ = try await a.core.completeHabit(id: habit, date: Self.day)
    await b.receive(await a.upload())
    await b.upload()

    _ = try await a.core.completeHabit(id: habit, date: Self.day)
    await a.sync.controller.noteLocalChanges()
    let sent = await a.sync.controller.nextBatch(scope: .all)
    if replyWasLost {
      await a.sync.controller.handleSentRecords(
        saved: [], failed: sent.map { ($0, CKError(.serverResponseLost)) })
      await a.sendMeeting(sent)
      _ = try await a.core.completeHabit(id: habit, date: Self.day)
    } else {
      _ = try await a.core.completeHabit(id: habit, date: Self.day)
      await a.sync.controller.handleSentRecords(saved: sent, failed: [])
    }
    await b.receive(sent)
    try await Task.sleep(for: .milliseconds(3))
    _ = try await b.core.completeHabit(id: habit, date: Self.day)
    await a.receive(await b.upload())

    #expect(try count(a, habit) == ["4"])
  }

  // MARK: - A parent deleted meanwhile

  /// A third device had not seen the delete when it changed the child. The
  /// child goes with its parent, and the rest of the page still arrives.
  @Test func aCheckInCombinedInThePageThatDeletesItsHabitGoesWithIt() async throws {
    let (a, b, c) = (try await Device(), try await Device(), try await Device())
    let habit = try await a.core.createHabit(name: "Water", cue: nil, targetCount: 8).id
    let shared = await a.upload()
    for device in [b, c] {
      await device.receive(shared)
      await device.upload()
    }
    _ = try await b.core.deleteHabit(id: habit)
    let list = try await b.core.createList(name: "Garden", description: nil).id
    try await Task.sleep(for: .milliseconds(3))
    _ = try await c.core.adjustHabitCompletion(id: habit, date: Self.day, delta: 2)
    try await Task.sleep(for: .milliseconds(3))
    _ = try await a.core.completeHabit(id: habit, date: Self.day)

    await a.receive(await b.upload() + c.upload())

    #expect(try a.row("SELECT name FROM lists WHERE id = ?", list) == ["Garden"])
    #expect(
      try a.row(
        """
        SELECT ((SELECT COUNT(*) FROM habits WHERE id = ?1)
          + (SELECT COUNT(*) FROM habit_completions WHERE habit_id = ?1)) || ''
        """, habit) == ["0"])
  }

  @Test func aStepCombinedInThePageThatDeletesItsTaskGoesWithIt() async throws {
    let (a, b, c) = (try await Device(), try await Device(), try await Device())
    let task = try await a.core.createTask(title: "Pack", notes: "").id
    let item = try #require(
      try await a.core.addTaskChecklistItem(taskID: task, text: "Tent").checklistItems.first
    ).id
    let shared = await a.upload()
    for device in [b, c] {
      await device.receive(shared)
      await device.upload()
    }
    _ = try await b.core.archiveTask(id: task)
    try await b.core.permanentlyDeleteTask(id: task)
    let list = try await b.core.createList(name: "Garden", description: nil).id
    try await Task.sleep(for: .milliseconds(3))
    _ = try await c.core.updateTaskChecklistItem(itemID: item, text: "Tent and pegs")
    try await Task.sleep(for: .milliseconds(3))
    _ = try await a.core.toggleTaskChecklistItem(itemID: item, completed: true)

    await a.receive(await b.upload() + c.upload())

    #expect(try a.row("SELECT name FROM lists WHERE id = ?", list) == ["Garden"])
    #expect(
      try a.row(
        """
        SELECT ((SELECT COUNT(*) FROM tasks WHERE id = ?1)
          + (SELECT COUNT(*) FROM task_checklist_items WHERE task_id = ?1)) || ''
        """, task) == ["0"])
  }

  // MARK: - A combination that could not be saved

  /// iCloud refused the save and returned the other device's edit. Until that
  /// edit is combined here, a new save must be refused again, so the server's
  /// change tag is not kept.
  @Test func theServersTagWaitsUntilItsEditIsCombined() async throws {
    let (a, b) = (try await Device(), try await Device())
    let list = try await a.core.createList(name: "Garden", description: nil).id
    await b.receive(await a.upload())
    await b.upload()
    _ = try await b.core.updateList(id: list, name: "Shed", description: .unset, color: nil, icon: nil)
    try await Task.sleep(for: .milliseconds(3))
    _ = try await a.core.updateList(
      id: list, name: nil, description: .unset, color: "#336699", icon: nil)
    let theirs = try #require(await b.upload().first)
    let name = theirs.recordID.recordName
    let before = await a.tag(of: name)
    #expect(before != nil)
    let marked = theirs.copy() as! CKRecord
    marked.parent = CKRecord.Reference(
      recordID: CKRecord.ID(recordName: "marker", zoneID: marked.recordID.zoneID), action: .none)

    try a.core.write {
      try $0.execute(
        sql: "CREATE TRIGGER refuse BEFORE UPDATE ON lists BEGIN SELECT RAISE(ABORT, 'refused'); END")
    }
    await a.sendMeeting([marked])
    #expect(await a.tag(of: name) == before)

    try a.core.write { try $0.execute(sql: "DROP TRIGGER refuse") }
    await a.sendMeeting([marked])
    #expect(await a.tag(of: name) != before)
    #expect(try a.row("SELECT name, color FROM lists WHERE id = ?", list) == ["Shed", "#336699"])
  }

  // MARK: - What does not cause another write

  @Test func aChangeOnOneSideIsNotSentAgain() async throws {
    let (a, b) = (try await Device(), try await Device())
    let list = try await a.core.createList(name: "Garden", description: nil).id
    await b.receive(await a.upload())
    await b.upload()
    _ = try await b.core.updateList(id: list, name: "Shed", description: .unset, color: nil, icon: nil)

    await a.receive(await b.upload())

    #expect(await a.upload().isEmpty)
    #expect(try a.row("SELECT name FROM lists WHERE id = ?", list) == ["Shed"])
  }

  private static func sharedRecords(
    _ db: Database
  ) throws -> [String: (version: String, fields: JSONValue?)] {
    try Row.fetchAll(
      db, sql: "SELECT entity_type || ' ' || entity_id, version, payload FROM sync_shared_records"
    ).reduce(into: [:]) { $0[$1[0]] = ($1[1], JSONValue.parse($1[2] as String)) }
  }

  /// An edit made before the update and never sent is not something iCloud
  /// holds, so nothing is compared with it.
  @Test func anEditWaitingDuringTheUpdateIsNotTakenAsShared() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let sent = try await core.createList(name: "Garden", description: nil).id
    let edited = try await core.createList(name: "Shed", description: nil).id
    try core.write { try $0.execute(sql: "UPDATE sync_outbox SET synced_at = '2026-04-01T00:00:00.000Z'") }
    _ = try await core.updateList(id: edited, name: nil, description: .set("Tools"), color: nil, icon: nil)
    let migrations = try SwiftLorvexCoreService.resolveSchemaMigrations()
    let kept = try core.write { db in
      try db.execute(sql: "DELETE FROM sync_shared_records")
      let seed = try #require(migrations.first { $0.name == "sync_shared_records" })
      for insert in seed.sql.components(separatedBy: "\nINSERT INTO").dropFirst() {
        try db.execute(sql: "INSERT INTO" + insert)
      }
      try db.execute(sql: #require(migrations.first { $0.name == "unsent_edits_are_not_shared" }).sql)
      return try Set(Self.sharedRecords(db).keys)
    }
    #expect(kept.contains("list \(sent)"))
    #expect(!kept.contains("list \(edited)"))
  }

  /// Records from before the update are compared with what the migration kept.
  @Test func theMigrationKeepsTheFieldsAFullUploadWouldSend() async throws {
    let core = try SwiftLorvexCoreService.inMemory()
    let list = try await core.createList(
      name: "Garden", description: "Beds", color: "#336699", icon: nil, aiNotes: nil)
    _ = try await core.archiveList(id: list.id)
    let habit = try await core.createHabit(name: "Read", cue: "Night", targetCount: 2)
    _ = try await core.updateHabit(
      id: habit.id, name: nil, cue: .unset, color: nil, icon: nil, targetCount: nil, archived: nil,
      cadence: HabitCadenceInput(frequencyType: "weekly", weekdays: [1, 3]), milestoneTarget: .set(30))
    _ = try await core.completeHabit(id: habit.id, date: Self.day)
    _ = try await core.updateHabit(
      id: habit.id, name: nil, cue: .unset, color: nil, icon: nil, targetCount: nil, archived: true,
      cadence: nil, milestoneTarget: .unset)
    var draft = TaskCreateDraft(title: "Pack")
    draft.tags = ["trip"]
    let task = try await core.createTask(draft)
    let item = try #require(
      try await core.addTaskChecklistItem(taskID: task.id, text: "Tent").checklistItems.first)
    _ = try await core.toggleTaskChecklistItem(itemID: item.id, completed: true)
    _ = try await core.upsertDailyReview(
      date: nil, summary: "A walk", mood: 4, energyLevel: nil, wins: nil, blockers: nil,
      learnings: nil, linkedTaskIDs: [task.id], linkedListIDs: [list.id])

    let migration = try #require(
      try SwiftLorvexCoreService.resolveSchemaMigrations().first { $0.name == "sync_shared_records" })
    let inserts = migration.sql.components(separatedBy: "\nINSERT INTO").dropFirst()
    #expect(inserts.count == 6)
    let migrated = try core.write { db in
      try db.execute(sql: "DELETE FROM sync_shared_records")
      for insert in inserts { try db.execute(sql: "INSERT INTO" + insert) }
      return try Self.sharedRecords(db)
    }
    let uploaded = try core.write { db in
      try db.execute(sql: "DELETE FROM sync_shared_records")
      try db.execute(sql: "DELETE FROM sync_outbox")
      _ = try Outbox.enqueueAllLiveForFullResync(db)
      for entry in try Outbox.getPendingPage(
        db, now: SyncTimestampFormat.syncTimestampNow(), afterOutboxId: nil, limit: 500
      ).entries { try ConcurrentEdits.recordShared(db, entry.envelope) }
      return try Self.sharedRecords(db)
    }
    #expect(Set(migrated.keys) == Set(uploaded.keys))
    #expect(Set(migrated.keys.map { $0.prefix { $0 != " " } }).count == 6)
    for (key, expected) in uploaded {
      #expect(migrated[key]?.version == expected.version, "\(key)")
      #expect(migrated[key]?.fields == expected.fields, "\(key)")
    }
  }
}
