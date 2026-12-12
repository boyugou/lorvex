import Foundation
import GRDB
import LorvexDomain

/// A bounded suggestion cache shared by this Mac's helper and review surfaces. Only the
/// resulting task can enter sync. The short-lived evidence is never a note.
public enum TaskSuggestionRepo {
  /// Persist normalized scheduling fields independently of the application
  /// draft format. Distinguish a deadline from a personal work block.
  public struct Timing: Codable, Equatable, Sendable {
    let due: String?
    let planned: String?
    let time: Range<Int64>?
    let recurrence: String?

    public init(due: String?, planned: String?, time: Range<Int64>?, recurrence: String?) {
      self.due = due
      self.planned = planned
      self.time = time
      self.recurrence = recurrence
    }

    func covered(by match: Match) -> Bool {
      (due == nil || due == match.due) && (planned == nil || planned == match.planned)
        && (time == nil || time == match.time) && recurrence == match.recurrence
    }
  }

  public struct Card: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let reason: String
    public var offeredOn: String?
    public let payload: Data?
    public let listID: String?
    let occurrence: String?
    let timing: Timing?
    // Pre-upgrade drafts stored the repeat only inside their payload. If
    // found, ask for comparison rather than treating it as a one-off.
    var comparisonTiming: Timing? {
      if let timing { return timing }
      guard let payload, let object = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
        let draft = object["draft"] as? [String: Any], draft["recurrence"] != nil else { return nil }
      return Timing(due: nil, planned: nil, time: nil, recurrence: "legacy-series")
    }
    // Only the local editor uses this identity. It cannot resolve a draft.
    // A legacy card starts a chain from its current decision ID.
    var firstID: String?
    public var reviewID: String { firstID ?? id }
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
    #if DEBUG
      var publication: Publication?
    #endif

    // Only helper operations may address a shared card by receipt. The
    // original local review and resolve paths still read only "pending".
    var offered: Card? {
      get {
        #if DEBUG
          if let publication { return publication.card }
        #endif
        return pending
      }
      set {
        #if DEBUG
          if var shared = publication {
            shared.card = newValue
            if let newValue { shared.revision = newValue.id }
            publication = shared
            return
          }
        #endif
        pending = newValue
      }
    }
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

  /// Only this small comparison reaches the person. Never export it to the
  /// assistant that offered the draft, or put another task's notes on a card.
  public struct Match: Error, Equatable, Sendable {
    let id: String
    let version: String
    public let title: String
    public let listID: String
    public let due: String?
    public let planned: String?
    public let time: Range<Int64>?
    public let recurrence: String?
    public let completed: Bool
  }

  public struct Candidate: Sendable {
    let title: String
    let listID: String?
    let occurrence: String?
    let timing: Timing?

    public init(title: String, listID: String?, occurrence: String?, timing: Timing?) {
      self.title = title
      self.listID = listID
      self.occurrence = occurrence
      self.timing = timing
    }
  }

  private struct Comparison {
    let covered: Bool
    let match: Match
    let updated: String
  }

  private static func key(_ title: String) -> String {
    let lower = title.lowercased()
    if !lower.contains("  "), !lower.contains("\t"),
      lower.first?.isWhitespace != true, lower.last?.isWhitespace != true,
      !lower.unicodeScalars.contains(where: { !$0.isASCII && $0.properties.isWhitespace }) {
      return lower
    }
    return lower.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  /// One read for every draft together. Avoid materializing notes or loading
  /// the full task graph on Today. ASCII casing is handled in SQLite. Only
  /// unusual spacing or non-ASCII pairs need the Swift normalization pass.
  private static func comparisons(
    _ db: Database, candidates: [(id: String, task: Candidate, since: String)]
  ) throws -> [String: Comparison] {
    guard let earliest = candidates.map(\.since).min() else { return [:] }
    let grouped = Dictionary(grouping: candidates) { key($0.task.title) }
    let titles = Array(grouped.keys)
    let slots = Array(repeating: "?", count: titles.count).joined(separator: ",")
    // NOCASE already handles the ASCII parts of mixed-script titles.
    // Only expand for non-ASCII casing or canonical composition (e.g. É).
    let unicode = titles.contains { title in
      title.unicodeScalars.contains { !$0.isASCII && $0.properties.isCased }
        || !title.utf8.elementsEqual(title.decomposedStringWithCanonicalMapping.utf8)
        || !title.utf8.elementsEqual(title.precomposedStringWithCanonicalMapping.utf8)
    } ? " OR length(CAST(title AS BLOB)) <> length(title)" : ""
    let cursor = try Row.fetchCursor(
      db, sql: """
        SELECT id, version, title, list_id, due_date, planned_date, recurrence, completed_at, updated_at,
               planned_start_minutes, planned_end_minutes
        FROM tasks WHERE archived_at IS NULL
          AND (status IN ('open','in_progress','someday') OR completed_at >= ?)
          AND (trim(title) COLLATE NOCASE IN (\(slots)) OR instr(title,'  ') > 0
               OR instr(title,char(9)) > 0 \(unicode))
        """, arguments: StatementArguments([earliest] + titles))
    var result: [String: Comparison] = [:]
    while let row = try cursor.next() {
      let title: String = row["title"]
      guard let group = grouped[key(title)] else { continue }
      let completed: String? = row["completed_at"]
      let start: Int64? = row["planned_start_minutes"]
      let end: Int64? = row["planned_end_minutes"]
      let time: Range<Int64>?
      if let start, let end, start < end { time = start..<end } else { time = nil }
      let match = Match(
        id: row["id"], version: row["version"], title: title, listID: row["list_id"],
        due: row["due_date"], planned: row["planned_date"], time: time, recurrence: row["recurrence"],
        completed: completed != nil)
      for (id, draft, since) in group {
        if let completed, completed < since { continue }
        // Different dated occurrences are routine. A one-off on Wednesday
        // does not settle a proposal for every Wednesday.
        let existingDay = match.due ?? match.planned
        if let day = draft.occurrence, let existingDay, day != existingDay { continue }
        let covered = (draft.listID == nil || draft.listID == match.listID)
          && (draft.occurrence == nil || draft.occurrence == existingDay)
          && (draft.timing?.covered(by: match) ?? (match.recurrence == nil))
        let updated: String = row["updated_at"]
        if let best = result[id] {
          if best.covered && !covered { continue }
          if best.covered == covered && (best.updated, best.match.id) >= (updated, match.id) { continue }
        }
        result[id] = Comparison(covered: covered, match: match, updated: updated)
      }
    }
    return result
  }

  #if DEBUG
    /// A remote offer has no local queue row. Recheck the same title and
    /// occurrence rules in the transaction that prepares the task.
    public static func matchForSharedOffer(
      _ db: Database, candidate: Candidate, since: String
    ) throws -> Match? {
      try comparisons(db, candidates: [("candidate", candidate, since)])["candidate"]?.match
    }
  #endif

  private static func classify(_ db: Database, rows: [Seen]) throws -> (Set<String>, [String: Match]) {
    let edits = rows.compactMap(\.pending).filter { $0.targetID != nil }
    let tasks = try TaskRepo.Read.getTasksByIds(db, ids: edits.compactMap(\.targetID))
    var stale = Set(edits.compactMap { card -> String? in
      guard let edit = card.deadline, let row = tasks[edit.taskID],
        row.core.title == card.title, row.core.listId == card.listID,
        Deadline(task: row, after: edit.after) == edit else { return card.id }
      return nil
    })
    let candidates = rows.compactMap { row -> (String, Candidate, String)? in
      guard let card = row.offered, card.targetID == nil else { return nil }
      return (card.id, Candidate(title: card.title, listID: card.listID, occurrence: card.occurrence,
        timing: card.comparisonTiming), row.dayStartUTC)
    }
    let matches = try comparisons(db, candidates: candidates)
    stale.formUnion(matches.compactMap { $0.value.covered ? $0.key : nil })
    return (stale, matches.mapValues(\.match))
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
    listID: String? = nil, occurrence: String? = nil, timing: Timing? = nil,
    revisionToken: String? = nil, replacing: String? = nil, deadline: Deadline? = nil
  ) throws -> Offer {
    let title = try deadline == nil ? clean(title, field: "title", limit: 100) : title
    let payload = try deadline.map { try JSONEncoder().encode($0) } ?? payload
    let reason = try clean(reason, field: "reason", limit: 160)
    let reference = try clean(reference, field: "reference", limit: 128)
    guard (payload?.count ?? 0) <= 32_768 else {
      throw StoreError.validation("Keep the proposed task under 32 KiB.")
    }
    let block = timing?.time.map { "\(timing?.planned ?? "")/\($0.lowerBound)-\($0.upperBound)" }
    let identity = deadline.map { "deadline\u{0}" + $0.taskID + "\u{0}" + ($0.after?.asString ?? "none") }
      ?? [title.lowercased().precomposedStringWithCanonicalMapping, listID, occurrence, timing?.recurrence, block]
      .compactMap { $0 }.joined(separator: "\u{0}")
    let titleHash = Sha256Checksum.hexDigest(Data(identity.utf8))
    let referenceHash = Sha256Checksum.hexDigest(Data(reference.utf8))
    var rows = try retained(load(db), cutoff: cutoff).rows
    let nextHash = revisionToken.map { Sha256Checksum.hexDigest(Data($0.utf8)) }
    if let replacing {
      guard let nextHash, let index = revisionIndex(rows, referenceHash: referenceHash, token: replacing),
        let old = rows[index].offered, old.targetID == deadline?.taskID, nextHash != rows[index].revisionHash
      else { return .skipped }
      let revised = Card(
        id: EntityID.newEntityIDString(), title: title, reason: reason, offeredOn: old.offeredOn,
        payload: payload, listID: listID, occurrence: occurrence, timing: timing,
        firstID: old.reviewID, revisedOn: day, targetID: deadline?.taskID)
      // Reuse the existing slot and expiry. Rotating the card ID also
      // invalidates any open acceptance, edited acceptance or dismissal.
      var candidate = rows[index]
      candidate.offered = revised
      candidate.titleHash = titleHash
      candidate.revisionHash = nextHash
      let collision = rows.indices.contains { $0 != index && rows[$0].titleHash == titleHash }
      let covered = try classify(db, rows: [rows[index], candidate]).0
      if collision || !covered.isEmpty {
        // Either version is already covered. Never leave the old, now
        // incorrect suggestion visible or revive a manual capture.
        rows[index].offered = nil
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
      payload: payload, listID: listID, occurrence: occurrence, timing: timing, revisedOn: nil, targetID: deadline?.taskID)
    rows.append(Seen(
      day: day, dayStartUTC: dayStartUTC, titleHash: titleHash, referenceHash: referenceHash,
      pending: card, revisionHash: nextHash))
    let (taken, _) = try classify(db, rows: rows)
    for i in rows.indices where rows[i].offered.map({ taken.contains($0.id) }) == true {
      rows[i].offered = nil
      rows[i].revisionHash = nil
    }
    let pending = rows.compactMap(\.offered)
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
    return rows.firstIndex { $0.offered != nil && $0.referenceHash == referenceHash && $0.revisionHash == hash }
  }

  public static func withdraw(
    _ db: Database, cutoff: String, reference: String, token: String
  ) throws -> String? {
    let reference = try clean(reference, field: "reference", limit: 128)
    var rows = try retained(load(db), cutoff: cutoff).rows
    guard let index = revisionIndex(
      rows, referenceHash: Sha256Checksum.hexDigest(Data(reference.utf8)), token: token)
    else { return nil }
    let id = rows[index].offered?.id
    rows[index].offered = nil
    rows[index].revisionHash = nil
    try save(db, rows)
    return id
  }

  /// An outstanding publication also owns the server cleanup receipt. Keep
  /// its identity through every ledger rewrite, even if the local cutoff
  /// moved across a timezone boundary. Expiry uses the original instant.
  private static func retained(_ rows: [Seen], cutoff: String, now: Date = Date()) -> (rows: [Seen], changed: Bool) {
    var changed = false
    let kept = rows.compactMap { entry -> Seen? in
      #if DEBUG
        if let intent = entry.publication {
          guard intent.expires <= now, intent.card != nil else { return entry }
          var marker = entry
          marker.offered = nil
          marker.revisionHash = nil
          changed = true
          return marker
        }
      #endif
      if entry.day >= cutoff { return entry }
      changed = true
      return nil
    }
    return (kept, changed)
  }

  public static func prune(_ db: Database, cutoff: String, now: Date = Date()) throws {
    let old: [Seen]
    do { old = try load(db) }
    catch is DecodingError { return }
    let result = retained(old, cutoff: cutoff, now: now)
    if result.changed { try save(db, result.rows) }
  }

  public static func pending(_ db: Database, cutoff: String) throws -> [Card] {
    try review(db, cutoff: cutoff).map { $0.card }
  }

  public static func review(_ db: Database, cutoff: String) throws -> [(card: Card, match: Match?)] {
    let rows: [Seen]
    do { rows = try load(db).filter { $0.day >= cutoff } }
    catch is DecodingError { return [] }
    let (taken, matches) = try classify(db, rows: rows)
    return rows.compactMap(\.pending).filter { !taken.contains($0.id) }.map { ($0, matches[$0.id]) }
  }

  /// A user's answer and any resulting task commit in the same transaction.
  /// Start the suppression window again at the decision, even for an old card.
  public static func resolve(
    _ db: Database, id: String, day: String, cutoff: String, accept: Bool,
    confirmed: Match? = nil, edited: () throws -> Candidate? = { nil }
  ) throws -> Card? {
    var rows = try retained(load(db), cutoff: cutoff).rows
    guard let index = rows.firstIndex(where: { $0.pending?.id == id }),
      let card = rows[index].pending else { return nil }
    let original = rows[index]
    rows[index].pending = nil
    rows[index].day = day
    rows[index].revisionHash = nil
    try save(db, rows)
    guard accept else { return nil }
    let (taken, matches) = try classify(db, rows: [original])
    guard taken.isEmpty else { return nil }
    // Check the final user-edited fields in this same transaction. Throwing
    // rolls back the decision as well, keeping the draft and receipt intact.
    var match = matches[id]
    if card.targetID == nil, let candidate = try edited() {
      match = try comparisons(db, candidates: [(id, candidate, original.dayStartUTC)])[id]?.match
    }
    if let match, match != confirmed { throw match }
    return card
  }
}

#if DEBUG
  extension TaskSuggestionRepo {
    /// The source app owns the opt-in. The helper only reads this opaque
    /// binding inside the write transaction that created a *new* suggestion.
    public struct Sharing: Codable, Sendable, Equatable {
      public let scope: String
      public let generation: UUID
    }

    public struct Publication: Codable, Sendable, Equatable {
      public let sharing: Sharing
      public let id: String
      public fileprivate(set) var revision: String
      public let created: Date
      public let expires: Date
      public fileprivate(set) var card: Card?
      public fileprivate(set) var published: Bool
    }

    private static let sourceKey = "proposal_source_v1"

    public static func sharing(_ db: Database) throws -> Sharing? {
      guard let value = try String.fetchOne(db, sql: "SELECT value FROM device_state WHERE key = ?",
        arguments: [sourceKey]) else { return nil }
      return try JSONDecoder().decode(Sharing.self, from: Data(value.utf8))
    }

    public static func startSharing(_ db: Database, scope: String) throws -> Sharing {
      guard !scope.isEmpty else { throw StoreError.validation("Missing proposal scope.") }
      if let active = try sharing(db) {
        guard active.scope == scope else { throw StoreError.validation("Proposal scope changed.") }
        return active
      }
      let binding = Sharing(scope: scope, generation: UUID())
      let value = String(decoding: try JSONEncoder().encode(binding), as: UTF8.self)
      try db.execute(sql: "INSERT INTO device_state (key, value) VALUES (?, ?)", arguments: [sourceKey, value])
      return binding
    }

    public static func routeNewOffer(
      _ db: Database, card: Card, sharing: Sharing, created: Date, expires: Date
    ) throws {
      var rows = try load(db)
      guard card.targetID == nil, card.payload != nil, card.id == card.reviewID,
        created < expires, let index = rows.firstIndex(where: { $0.pending == card }),
        rows[index].publication == nil, try self.sharing(db) == sharing
      else { throw StoreError.validation("Cannot route this suggestion.") }
      rows[index].publication = Publication(sharing: sharing, id: card.reviewID, revision: card.id,
        created: created, expires: expires, card: card, published: false)
      rows[index].pending = nil
      try save(db, rows)
    }

    public static func publications(_ db: Database, scope: String) throws -> [Publication] {
      try load(db).compactMap(\.publication).filter { $0.sharing.scope == scope }
    }

    public static func stopSharing(_ db: Database, sharing: Sharing) throws {
      guard try self.sharing(db) == sharing else { throw StoreError.validation("Proposal scope changed.") }
      var rows = try load(db)
      for i in rows.indices where rows[i].publication?.sharing == sharing {
        rows[i].offered = nil
        rows[i].revisionHash = nil
      }
      try save(db, rows)
      try db.execute(sql: "DELETE FROM device_state WHERE key = ?", arguments: [sourceKey])
    }

    /// A server decision wins even if the helper revised the card while
    /// the answer travelled back. A pending acknowledgement must instead
    /// refer to the precise revision and cannot undo a withdrawal.
    public static func acknowledge(
      _ db: Database, publication: Publication, terminalDay: String?, expired: Bool = false
    ) throws {
      var rows = try load(db)
      guard let index = rows.firstIndex(where: {
        $0.publication?.id == publication.id && $0.publication?.sharing == publication.sharing
      }) else { throw StoreError.validation("The publication is no longer active.") }
      if expired {
        // Expiry is not a user decision. Do not suppress a new suggestion
        // with the same reference for another month after cleanup.
        guard terminalDay != nil, publication.card == nil, publication.expires <= Date(),
          rows[index].publication == publication else { throw StoreError.validation("Invalid expiry receipt.") }
        rows.remove(at: index)
      } else if let terminalDay {
        rows[index].publication = nil
        rows[index].revisionHash = nil
        rows[index].day = terminalDay
      } else {
        guard rows[index].publication?.revision == publication.revision,
          rows[index].publication?.card != nil else {
          throw StoreError.validation("The suggestion changed during publication.")
        }
        rows[index].publication?.published = true
      }
      try save(db, rows)
    }
  }

  // A local confirmation applies only to this exact compared task/version.
  // Never include this value in a shared offer.
  extension TaskSuggestionRepo.Match: Codable {}
#endif
