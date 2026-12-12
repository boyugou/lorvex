import Foundation
import GRDB
import LorvexDomain

/// A bounded suggestion cache shared by this Mac's helper and review surfaces. Only the
/// resulting task can enter sync. The short-lived evidence is never a note.
public enum TaskSuggestionRepo {
  public struct Card: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let reason: String
    public var offeredOn: String?
    public let payload: Data?
    public let listID: String?
    let occurrence: String?
    public let revisedOn: String?
    // The payload of an edit cannot decode as a TaskProposal on older helpers.
    public let targetID: String?

    public var deadline: Deadline? {
      guard let targetID, let payload,
        let edit = try? JSONDecoder().decode(Deadline.self, from: payload),
        edit.taskID == targetID else { return nil }
      return edit
    }
  }

  /// Capture the scheduling and lifecycle registers, not a copy of the
  /// entire task. A change to notes or tags should not invalidate review.
  public struct Deadline: Codable, Sendable, Equatable {
    public let taskID: String
    public let before: LorvexDate?
    public let after: LorvexDate?
    public let planned: LorvexDate?
    public let time: Range<Int64>?
    public let available: LorvexDate?
    let scheduleVersion: String
    let lifecycleVersion: String
    let archiveVersion: String

    public init?(task: TaskRow, after: LorvexDate?) {
      guard task.lifecycle.archivedAt == nil, ["open", "in_progress"].contains(task.core.status),
        task.recurrence.recurrence == nil, task.recurrence.recurrenceGroupId == nil,
        task.recurrence.spawnedFrom == nil, task.recurrence.recurrenceInstanceKey == nil,
        after != task.scheduling.dueDate else { return nil }
      taskID = task.core.id
      before = task.scheduling.dueDate
      self.after = after
      planned = task.scheduling.plannedDate
      time = task.scheduling.plannedTime
      available = task.scheduling.availableFrom
      scheduleVersion = task.scheduling.scheduleVersion
      lifecycleVersion = task.lifecycle.lifecycleVersion
      archiveVersion = task.lifecycle.archiveVersion
    }
  }

  private struct Seen: Codable {
    var day: String
    let dayStartUTC: String
    var titleHash: String
    let referenceHash: String
    var pending: Card?
    var revisionHash: String?
  }

  private static func load(_ db: Database) throws -> [Seen] {
    guard let raw = try String.fetchOne(
      db, sql: "SELECT value FROM device_state WHERE key = ?",
      arguments: [PreferenceKeys.devTaskSuggestions]) else { return [] }
    var rows = try JSONDecoder().decode([Seen].self, from: Data(raw.utf8))
    for i in rows.indices where rows[i].pending?.offeredOn == nil {
      let offeredOn = rows[i].day
      rows[i].pending?.offeredOn = offeredOn
    }
    return rows
  }

  private static func save(_ db: Database, _ rows: [Seen]) throws {
    let value = String(decoding: try JSONEncoder().encode(rows), as: UTF8.self)
    try db.execute(
      sql: "INSERT INTO device_state (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
      arguments: [PreferenceKeys.devTaskSuggestions, value])
  }

  private static func clean(_ text: String, field: String, limit: Int) throws -> String {
    let value = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    guard !value.isEmpty, value.utf8.count <= limit * 8, value.count <= limit,
      !value.unicodeScalars.contains(where: { $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0) })
    else { throw StoreError.validation("\(field) must contain 1–\(limit) characters of plain text.") }
    return value
  }

  /// Match a manual capture even if the user has already completed it since
  /// the offer. One query for the whole queue, irrespective of card count.
  private static func duplicates(_ db: Database, rows: [Seen]) throws -> Set<String> {
    let pending = rows.compactMap(\.pending)
    let edits = pending.filter { $0.targetID != nil }
    let tasks = try TaskRepo.Read.getTasksByIds(db, ids: edits.compactMap(\.targetID))
    let stale = Set(edits.compactMap { card -> String? in
      guard let edit = card.deadline, let row = tasks[edit.taskID],
        row.core.title == card.title, row.core.listId == card.listID,
        Deadline(task: row, after: edit.after) == edit else { return card.id }
      return nil
    })
    let cards = pending.filter { $0.targetID == nil }
    guard !cards.isEmpty else { return stale }
    let slots = Array(repeating: "?", count: cards.count).joined(separator: ",")
    let matches = try Row.fetchAll(
      db, sql: """
        SELECT title, list_id, COALESCE(due_date, planned_date) AS occurrence, status, completed_at
        FROM tasks WHERE archived_at IS NULL AND title COLLATE NOCASE IN (\(slots))
        """, arguments: StatementArguments(cards.map(\.title)))
    return stale.union(rows.compactMap { row -> String? in
      guard let card = row.pending, card.targetID == nil else { return nil }
      return matches.contains { task in
        let title: String = task["title"]
        let status: String = task["status"]
        let list: String? = task["list_id"]
        let occurrence: String? = task["occurrence"]
        let completed: String? = task["completed_at"]
        return title.lowercased() == card.title.lowercased()
          && (card.listID == nil || card.listID == list)
          && (card.occurrence == nil || card.occurrence == occurrence)
          && (["open", "in_progress", "someday"].contains(status) || (completed ?? "") >= row.dayStartUTC)
      } ? card.id : nil
    })
  }

  public enum Offer: Equatable, Sendable {
    case offered(Card)
    case retired(String)
    case skipped

    public var card: Card? {
      if case .offered(let card) = self { return card }
      return nil
    }
  }

  public static func offer(
    _ db: Database, day: String, dayStartUTC: String, cutoff: String,
    title: String, reason: String, reference: String, payload: Data? = nil,
    listID: String? = nil, occurrence: String? = nil,
    revisionToken: String? = nil, replacing: String? = nil, deadline: Deadline? = nil
  ) throws -> Offer {
    let title = try deadline == nil ? clean(title, field: "title", limit: 100) : title
    let payload = try deadline.map { try JSONEncoder().encode($0) } ?? payload
    let reason = try clean(reason, field: "reason", limit: 160)
    let reference = try clean(reference, field: "reference", limit: 128)
    guard (payload?.count ?? 0) <= 32_768 else {
      throw StoreError.validation("Keep the proposed task under 32 KiB.")
    }
    let identity = deadline.map { "deadline\u{0}" + $0.taskID + "\u{0}" + ($0.after?.asString ?? "none") }
      ?? [title.lowercased().precomposedStringWithCanonicalMapping, listID, occurrence]
      .compactMap { $0 }.joined(separator: "\u{0}")
    let titleHash = Sha256Checksum.hexDigest(Data(identity.utf8))
    let referenceHash = Sha256Checksum.hexDigest(Data(reference.utf8))
    var rows = try load(db).filter { $0.day >= cutoff }
    let nextHash = revisionToken.map { Sha256Checksum.hexDigest(Data($0.utf8)) }
    if let replacing {
      guard let nextHash, let index = revisionIndex(rows, referenceHash: referenceHash, token: replacing),
        let old = rows[index].pending, old.targetID == deadline?.taskID, nextHash != rows[index].revisionHash
      else { return .skipped }
      let revised = Card(
        id: EntityID.newEntityIDString(), title: title, reason: reason, offeredOn: old.offeredOn,
        payload: payload, listID: listID, occurrence: occurrence, revisedOn: day, targetID: deadline?.taskID)
      // Reuse the existing slot and expiry. Rotating the card ID also
      // invalidates any open acceptance, edited acceptance or dismissal.
      var candidate = rows[index]
      candidate.pending = revised
      candidate.titleHash = titleHash
      candidate.revisionHash = nextHash
      let collision = rows.indices.contains { $0 != index && rows[$0].titleHash == titleHash }
      let covered = try duplicates(db, rows: [rows[index], candidate])
      if collision || !covered.isEmpty {
        // Either version is already covered. Never leave the old, now
        // incorrect suggestion visible or revive a manual capture.
        rows[index].pending = nil
        rows[index].revisionHash = nil
        try save(db, rows)
        return .retired(old.id)
      }
      rows[index] = candidate
      try save(db, rows)
      return .offered(revised)
    }
    guard rows.count < 90,
      !rows.contains(where: { $0.titleHash == titleHash || $0.referenceHash == referenceHash })
    else { return .skipped }
    let card = Card(
      id: EntityID.newEntityIDString(), title: title, reason: reason, offeredOn: day,
      payload: payload, listID: listID, occurrence: occurrence, revisedOn: nil, targetID: deadline?.taskID)
    rows.append(Seen(
      day: day, dayStartUTC: dayStartUTC, titleHash: titleHash, referenceHash: referenceHash,
      pending: card, revisionHash: nextHash))
    let taken = try duplicates(db, rows: rows)
    for i in rows.indices where rows[i].pending.map({ taken.contains($0.id) }) == true {
      rows[i].pending = nil
      rows[i].revisionHash = nil
    }
    let pending = rows.compactMap(\.pending)
    guard !taken.contains(card.id), pending.count <= 12 else { return .skipped }
    if let deadline, pending.contains(where: { $0.id != card.id && $0.targetID == deadline.taskID }) {
      return .skipped
    }
    try save(db, rows)
    return .offered(card)
  }

  /// Only a holder of the most recent receipt can change a pending card.
  /// Older cards without a receipt stay user-controlled.
  private static func revisionIndex(_ rows: [Seen], referenceHash: String, token: String) -> Int? {
    guard !token.isEmpty, token.utf8.count <= 128 else { return nil }
    let hash = Sha256Checksum.hexDigest(Data(token.utf8))
    return rows.firstIndex { $0.pending != nil && $0.referenceHash == referenceHash && $0.revisionHash == hash }
  }

  public static func withdraw(
    _ db: Database, cutoff: String, reference: String, token: String
  ) throws -> String? {
    let reference = try clean(reference, field: "reference", limit: 128)
    var rows = try load(db).filter { $0.day >= cutoff }
    guard let index = revisionIndex(
      rows, referenceHash: Sha256Checksum.hexDigest(Data(reference.utf8)), token: token)
    else { return nil }
    let id = rows[index].pending?.id
    rows[index].pending = nil
    rows[index].revisionHash = nil
    try save(db, rows)
    return id
  }

  public static func prune(_ db: Database, cutoff: String) throws {
    let old: [Seen]
    do { old = try load(db) }
    catch is DecodingError { return }
    let rows = old.filter { $0.day >= cutoff }
    if rows.count != old.count { try save(db, rows) }
  }

  public static func pending(_ db: Database, cutoff: String) throws -> [Card] {
    let rows: [Seen]
    do { rows = try load(db).filter { $0.day >= cutoff } }
    catch is DecodingError { return [] }
    let taken = try duplicates(db, rows: rows)
    return rows.compactMap(\.pending).filter { !taken.contains($0.id) }
  }

  /// A user's answer and any resulting task commit in the same transaction.
  /// Start the suppression window again at the decision, even for an old card.
  public static func resolve(
    _ db: Database, id: String, day: String, cutoff: String, accept: Bool
  ) throws -> Card? {
    var rows = try load(db).filter { $0.day >= cutoff }
    guard let index = rows.firstIndex(where: { $0.pending?.id == id }),
      let card = rows[index].pending else { return nil }
    let original = rows[index]
    rows[index].pending = nil
    rows[index].day = day
    rows[index].revisionHash = nil
    try save(db, rows)
    guard accept, try duplicates(db, rows: [original]).isEmpty else { return nil }
    return card
  }
}
