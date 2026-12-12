import Foundation
import GRDB
import LorvexDomain

/// A bounded suggestion cache shared by this Mac's helper and Today. Only the
/// resulting task can enter sync. The short-lived evidence is never a note.
public enum TaskSuggestionRepo {
  public struct Card: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let reason: String
  }

  private struct Seen: Codable {
    let day: String
    let dayStartUTC: String
    let titleHash: String
    let referenceHash: String
    var pending: Card?
  }

  private static func load(_ db: Database) throws -> [Seen] {
    guard let raw = try String.fetchOne(
      db, sql: "SELECT value FROM device_state WHERE key = ?",
      arguments: [PreferenceKeys.devTaskSuggestions]) else { return [] }
    return try JSONDecoder().decode([Seen].self, from: Data(raw.utf8))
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

  /// Check again at acceptance. A manual capture followed by completion
  /// must not make the same suggestion reappear in Today.
  private static func existingTitles(
    _ db: Database, titles: [String], dayStartUTC: String
  ) throws -> Set<String> {
    let slots = Array(repeating: "?", count: titles.count).joined(separator: ",")
    let matches = try String.fetchAll(
      db, sql: """
        SELECT title FROM tasks WHERE archived_at IS NULL AND title COLLATE NOCASE IN (\(slots))
          AND (status IN ('open', 'in_progress', 'someday') OR completed_at >= ?)
        """, arguments: StatementArguments(titles + [dayStartUTC]))
    return Set(matches.map { $0.lowercased() })
  }

  /// Caller holds the immediate write transaction. A resolved card still
  /// counts against the daily limit, even across helper restarts.
  public static func offer(
    _ db: Database, day: String, dayStartUTC: String, cutoff: String,
    title: String, reason: String, reference: String
  ) throws -> Card? {
    let title = try clean(title, field: "title", limit: 100)
    let reason = try clean(reason, field: "reason", limit: 160)
    let reference = try clean(reference, field: "reference", limit: 128)
    let titleHash = Sha256Checksum.hexDigest(Data(title.lowercased().precomposedStringWithCanonicalMapping.utf8))
    let referenceHash = Sha256Checksum.hexDigest(Data(reference.utf8))
    var rows = try load(db).filter { $0.day >= cutoff }
    guard rows.filter({ $0.day == day }).count < 3,
      !rows.contains(where: { $0.titleHash == titleHash || $0.referenceHash == referenceHash }),
      try existingTitles(db, titles: [title], dayStartUTC: dayStartUTC).isEmpty
    else { return nil }
    for i in rows.indices where rows[i].day != day { rows[i].pending = nil }
    let card = Card(id: EntityID.newEntityIDString(), title: title, reason: reason)
    rows.append(Seen(
      day: day, dayStartUTC: dayStartUTC, titleHash: titleHash, referenceHash: referenceHash, pending: card))
    try save(db, Array(rows.suffix(90)))
    return card
  }

  /// Erase yesterday's text even when the assistant never sends another suggestion.
  public static func prune(_ db: Database, day: String, cutoff: String) throws {
    let old: [Seen]
    do { old = try load(db) }
    catch is DecodingError { return }
    var rows = old.filter { $0.day >= cutoff }
    var changed = rows.count != old.count
    for i in rows.indices where rows[i].day != day && rows[i].pending != nil {
      rows[i].pending = nil
      changed = true
    }
    if changed { try save(db, rows) }
  }

  public static func pending(_ db: Database, day: String) throws -> [Card] {
    // A damaged suggestion cache must never block the real task list. Fail closed
    // for writes so an unreadable suppression history is not overwritten.
    let rows: [Seen]
    do { rows = try load(db) }
    catch is DecodingError { return [] }
    let today = rows.filter { $0.day == day }
    let cards = today.compactMap(\.pending)
    guard !cards.isEmpty, let start = today.first?.dayStartUTC else { return [] }
    let taken = try existingTitles(db, titles: cards.map(\.title), dayStartUTC: start)
    return cards.filter { !taken.contains($0.title.lowercased()) }
  }

  /// Resolve by unique display identity so a stale window can never act on
  /// tomorrow's replacement. The task insert shares this transaction.
  public static func resolve(
    _ db: Database, id: String, day: String, accept: Bool
  ) throws -> Card? {
    var rows = try load(db)
    guard let index = rows.firstIndex(where: { $0.day == day && $0.pending?.id == id }),
      let card = rows[index].pending else { return nil }
    rows[index].pending = nil
    try save(db, rows)
    guard accept,
      try existingTitles(db, titles: [card.title], dayStartUTC: rows[index].dayStartUTC).isEmpty
    else { return nil }
    return card
  }
}
