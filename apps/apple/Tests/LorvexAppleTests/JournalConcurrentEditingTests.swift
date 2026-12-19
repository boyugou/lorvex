import GRDB
import Testing

@testable import LorvexApple
@testable import LorvexCore
@testable import LorvexMobile

@MainActor @Test("Mac and phone journal edits keep other fields already saved by another writer")
func journalWritersPreserveIndependentChanges() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let phone = MobileStore(core: core)
  let mac = AppStore(core: core)
  await phone.refresh()
  await mac.refresh()
  await phone.loadDailyReviewDraft()
  let today = phone.selectedReviewDate
  #expect(mac.dailyReviewEditorDate == today)

  phone.dailyReviewDraft.energy = 3
  mac.dailyReviewWinsDraft = "Booked the studio."
  await mac.saveDailyReviewDraft()
  #expect(await phone.flushDailyReviewDraftIfNeeded())
  let combined = try #require(try await core.loadDailyReview(date: today))
  #expect(combined.wins == "Booked the studio.")
  #expect(combined.energyLevel == 3)
  #expect(phone.dailyReviewDraft.wins == combined.wins)

  // Mac still has the older form without the energy rating. Change both
  // clients again, including an intentional clear.
  mac.dailyReviewBlockersDraft = "Need the door code."
  phone.dailyReviewDraft.wins = ""
  #expect(await phone.flushDailyReviewDraftIfNeeded())
  await mac.saveDailyReviewDraft()
  let latest = try #require(try await core.loadDailyReview(date: today))
  #expect(latest.wins == nil)
  #expect(latest.energyLevel == 3)
  #expect(latest.blockers == "Need the door code.")
  #expect(mac.dailyReviewWinsDraft.isEmpty)
  #expect(mac.dailyReviewEnergy == 3)
}

@MainActor @Test("A refresh applies other people's journal fields without replacing a live text edit")
func journalWritersKeepTheActiveFieldAcrossRefresh() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let phone = MobileStore(core: core)
  await phone.refresh()
  await phone.loadDailyReviewDraft()
  let day = phone.selectedReviewDate
  phone.dailyReviewDraft.summary = "Still writing "
  let written = try await core.upsertDailyReviewPreservingLinks(
    date: day, summary: "",
    mood: nil, energyLevel: 4, wins: "Found the venue", blockers: nil, learnings: nil)
  phone.adoptLoadedDailyReview(written, readFor: day)
  #expect(phone.dailyReviewDraft.summary == "Still writing ")
  #expect(phone.dailyReviewDraft.energy == 4)
  #expect(phone.dailyReviewDraft.wins == "Found the venue")
  phone.dailyReviewDraft.energy = nil
  #expect(await phone.flushDailyReviewDraftIfNeeded())
  let stored = try #require(try await core.loadDailyReview(date: day))
  #expect(stored.energyLevel == nil)
  #expect(stored.wins == written.wins)
  #expect(stored.summary == "Still writing")
  #expect(phone.dailyReviewDraft.summary == "Still writing ")
}

@MainActor
@Test(
  "A late journal save keeps the newer entry and text typed during the save",
  arguments: [true, false])
func journalLateSaveAcknowledgementKeepsNewerEntry(onMac: Bool) async throws {
  let core = StubCoreService(preview: try makeInMemoryCore())
  let mac = AppStore(core: core)
  let phone = MobileStore(core: core)
  await mac.refresh()
  await phone.refresh()
  await phone.loadDailyReviewDraft()
  let date = phone.selectedReviewDate
  #expect(mac.dailyReviewEditorDate == date)

  let gate = ReviewGate()
  core.dailyReviewSaveResultGate = { await gate.hold() }
  if onMac {
    mac.dailyReviewSummaryDraft = "The first note"
  } else {
    phone.dailyReviewDraft.summary = "The first note"
  }
  let save = Task {
    if onMac { return await mac.saveDailyReviewDraft() }
    return await phone.flushDailyReviewDraftIfNeeded()
  }
  await gate.waitUntilHeld()
  core.dailyReviewSaveResultGate = nil

  // Imports preserve their original timestamp even when the write itself is
  // newer. Comparing the wall-clock dates would misorder these entries.
  let incoming = try await core.preview.importDailyReview(
    date: date, summary: "Edited elsewhere",
    mood: nil, energyLevel: 4, wins: nil, blockers: nil, learnings: nil,
    updatedAt: "2025-01-01T00:00:00.000Z")
  if onMac {
    mac.adoptLoadedDailyReview(incoming, readFor: date)
    mac.dailyReviewWinsDraft = "One more thought"
  } else {
    phone.adoptLoadedDailyReview(incoming, readFor: date)
    phone.dailyReviewDraft.wins = "One more thought"
  }
  await gate.release()
  #expect(await save.value)

  let draft = onMac ? mac.dailyReviewDraftValues : phone.dailyReviewDraft
  #expect(draft.summary == "Edited elsewhere")
  #expect(draft.energy == 4)
  #expect(draft.wins == "One more thought")
  if onMac {
    #expect(await mac.saveDailyReviewDraft())
  } else {
    #expect(await phone.flushDailyReviewDraftIfNeeded())
  }
  let stored = try #require(try await core.loadDailyReview(date: date))
  #expect(stored.summary == "Edited elsewhere")
  #expect(stored.wins == "One more thought")
}

@MainActor
@Test(
  "A late empty read cannot hide a journal entry restored with the same text",
  arguments: [true, false])
func journalLateEmptyReadKeepsRestoredEntry(onMac: Bool) async throws {
  let core = StubCoreService(preview: try makeInMemoryCore())
  let mac = AppStore(core: core)
  let phone = MobileStore(core: core)
  await mac.refresh()
  await phone.refresh()
  let day = phone.selectedReviewDate
  #expect(mac.dailyReviewEditorDate == day)

  func restore() async throws -> DailyReviewEntry {
    try await core.preview.importDailyReview(
      date: day, summary: "Booked the studio.",
      mood: nil, energyLevel: nil, wins: nil, blockers: nil, learnings: nil,
      updatedAt: "2025-01-01T00:00:00.000Z")
  }

  func reload() async {
    if onMac {
      await mac.selectReviewDay(day)
    } else {
      await phone.loadDailyReviewDraft()
    }
  }

  let original = try await restore()
  await reload()
  #expect((onMac ? mac.dailyReview : phone.dailyReview)?.storageVersion == original.storageVersion)
  try core.preview.write { db in
    try db.execute(sql: "DELETE FROM daily_reviews WHERE date = ?", arguments: [day])
  }
  #expect(try await core.preview.loadDailyReview(date: day) == nil)

  let gate = ReviewGate()
  core.loadDailyReviewGate = { await gate.hold() }
  let read = Task { await reload() }
  await gate.waitUntilHeld()
  defer { Task { await gate.release() } }
  let restored = try await restore()
  #expect(restored == original)
  #expect(restored.storageVersion != original.storageVersion)
  if onMac {
    mac.adoptLoadedDailyReview(restored, readFor: day)
  } else {
    phone.adoptLoadedDailyReview(restored, readFor: day)
  }
  await gate.release()
  await read.value
  core.loadDailyReviewGate = nil

  let visible = onMac ? mac.dailyReview : phone.dailyReview
  #expect(visible?.storageVersion == restored.storageVersion)
  #expect((onMac ? mac.dailyReviewSummaryDraft : phone.dailyReviewDraft.summary) == restored.summary)
  #expect(try await core.preview.loadDailyReview(date: day)?.storageVersion == restored.storageVersion)

  // An empty read taken after a later deletion must still clear the page.
  try core.preview.write { db in
    try db.execute(sql: "DELETE FROM daily_reviews WHERE date = ?", arguments: [day])
  }
  await reload()
  #expect((onMac ? mac.dailyReview : phone.dailyReview) == nil)
}

@Test("The weekly journal orders completed reads and saves by stored version")
func weeklyJournalKeepsNewerVersionAcrossLateSave() async throws {
  let core = try SwiftLorvexCoreService.inMemory()
  let older = try await core.upsertDailyReviewPreservingLinks(
    date: nil, summary: "First",
    mood: nil, energyLevel: nil, wins: nil, blockers: nil, learnings: nil)
  let newer = try await core.importDailyReview(
    date: older.date, summary: "Second", mood: nil,
    energyLevel: 4, wins: nil, blockers: nil, learnings: nil, updatedAt: "2025-01-01T00:00:00.000Z")

  var journal = WeekReviewJournal()
  let read = journal.beginRead(endingOn: older.date)
  journal.record(older, weekEnding: older.date)
  let finished = journal.finish(read, with: [newer])
  #expect(finished)
  #expect(journal.entries == [newer])
  journal.record(older, weekEnding: older.date)
  #expect(journal.entries == [newer])
}
