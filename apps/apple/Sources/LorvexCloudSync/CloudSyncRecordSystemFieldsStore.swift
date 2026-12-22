import Foundation

/// Device-local cache of archived CKRecord system fields, keyed by account,
/// physical custom zone, and record name.
///
/// CloudKit fixes each record's change tag on the server, and a freshly built
/// `CKRecord` carries no tag. Under `.ifServerRecordUnchanged` (the LWW push
/// barrier) a tag-less record that already exists on the server always comes back
/// `serverRecordChanged`, so — absent this cache — every push after an entity's
/// first save would drop into per-record HLC conflict resolution, one serial
/// re-save per record (SY10: a 200-row chunk becomes up to 200 sequential round
/// trips, tripping `requestRateLimited`).
///
/// Persisting the system fields CloudKit returns on save lets the next push
/// re-hydrate the record with its current change tag, so an unchanged-on-server
/// re-push succeeds inside the batch with no per-record round trip. The cache is
/// best-effort and self-healing: a stale or missing entry costs exactly one
/// `serverRecordChanged`, which the HLC backstop still resolves correctly and
/// then re-caches. It holds no user content — system fields are recordID + change
/// tag + timestamps — so it is a device-local file, never a synced table.
public protocol CloudSyncRecordSystemFieldsStoring: Sendable {
  func systemFields(
    accountIdentifier: String, zoneName: String, recordName: String
  ) async -> Data?

  func store(
    _ systemFields: Data, accountIdentifier: String, zoneName: String, recordName: String
  ) async

  func remove(accountIdentifier: String, zoneName: String, recordName: String) async

  func removeAll(accountIdentifier: String, zoneName: String) async

  /// Forget every cached entry. Called when the zone identity changes out from
  /// under the cache — account adopt, `zoneNotFound` recreation, or a
  /// user-deleted-zone re-opt-in — so no stale change tag from the old zone
  /// survives to make a push satisfy `.ifServerRecordUnchanged` against a record
  /// that does not exist in the new zone (which returns `unknownItem` per record
  /// and, since that is not transient, moves the outbox toward retry wait).
  func removeAll() async

  /// Store many entries with one write.
  func storeAll(_ entries: [String: Data], accountIdentifier: String, zoneName: String) async

  /// Forget the given record names with one write.
  func remove(recordNames: Set<String>, accountIdentifier: String, zoneName: String) async

  /// Writes any change the store is still holding back (a store may coalesce
  /// its writes). Called at the end of an explicit sync pass, which is also the
  /// pass the iPhone runs as it leaves the foreground.
  func flush() async
}

extension CloudSyncRecordSystemFieldsStoring {
  public func flush() async {}

  public func storeAll(
    _ entries: [String: Data], accountIdentifier: String, zoneName: String
  ) async {
    for (recordName, data) in entries {
      await store(data, accountIdentifier: accountIdentifier, zoneName: zoneName, recordName: recordName)
    }
  }

  public func remove(
    recordNames: Set<String>, accountIdentifier: String, zoneName: String
  ) async {
    for recordName in recordNames {
      await remove(accountIdentifier: accountIdentifier, zoneName: zoneName, recordName: recordName)
    }
  }
}

/// File-backed ``CloudSyncRecordSystemFieldsStoring``: a log with one line per
/// change, mirrored in an in-memory dictionary so a push batch does not re-read
/// the file per record. A line is the entry's key, a tab, and its system fields
/// in base64; nothing follows the tab when the entry was removed. The last line
/// of a key counts.
///
/// The file holds about 2.5 KB for every record the zone has, so rewriting it
/// for each edited record would write megabytes. A change appends its own line
/// instead, and the file is rewritten once outdated lines outnumber the entries.
/// Changes within `coalescingDelay` of each other are written together
/// (``flush()`` writes at once). A change lost to a crash, or a line cut short
/// by one, costs one `serverRecordChanged` for that record, like any missing or
/// stale entry. Forgetting a whole account or zone is written at once, since a
/// stale tag from another zone costs an `unknownItem` round trip per record.
public actor FileCloudSyncRecordSystemFieldsStore: CloudSyncRecordSystemFieldsStoring {
  private let fileURL: URL
  /// The cache of builds up to 252, one JSON object rewritten whole. It is read
  /// until the first write replaces it.
  private let formerFileURL: URL
  private let coalescingDelay: Duration
  private var entries: [String: Data] = [:]
  private var isLoaded = false
  /// Keys changed since the last write.
  private var changedKeys: Set<String> = []
  private var lineCount = 0
  private var needsRewrite = false
  private var writeScheduled = false

  public init(directory: URL, coalescingDelay: Duration = .seconds(2)) {
    self.fileURL = directory.appendingPathComponent("record-system-fields.log")
    self.formerFileURL = directory.appendingPathComponent("record-system-fields.json")
    self.coalescingDelay = coalescingDelay
  }

  public func flush() async {
    guard writeScheduled else { return }
    writeNow()
  }

  public func systemFields(
    accountIdentifier: String, zoneName: String, recordName: String
  ) async -> Data? {
    loadIfNeeded()
    return entries[key(accountIdentifier: accountIdentifier, zoneName: zoneName, recordName: recordName)]
  }

  public func store(
    _ systemFields: Data, accountIdentifier: String, zoneName: String, recordName: String
  ) async {
    set(
      systemFields,
      for: key(accountIdentifier: accountIdentifier, zoneName: zoneName, recordName: recordName))
  }

  public func remove(accountIdentifier: String, zoneName: String, recordName: String) async {
    set(nil, for: key(accountIdentifier: accountIdentifier, zoneName: zoneName, recordName: recordName))
  }

  public func removeAll(accountIdentifier: String, zoneName: String) async {
    loadIfNeeded()
    let prefix = keyPrefix(accountIdentifier: accountIdentifier, zoneName: zoneName)
    let kept = entries.filter { !$0.key.hasPrefix(prefix) }
    guard kept.count != entries.count else { return }
    entries = kept
    needsRewrite = true
    writeNow()
  }

  public func removeAll() async {
    isLoaded = true
    entries = [:]
    needsRewrite = true
    writeNow()
  }

  /// Changes one entry in memory and schedules one write for it and every other
  /// change made within `coalescingDelay`.
  private func set(_ systemFields: Data?, for key: String) {
    loadIfNeeded()
    guard entries[key] != systemFields else { return }
    entries[key] = systemFields
    changedKeys.insert(key)
    guard !writeScheduled else { return }
    writeScheduled = true
    let delay = coalescingDelay
    Task { [weak self] in
      try? await Task.sleep(for: delay)
      await self?.flush()
    }
  }

  // MARK: - The file

  private func loadIfNeeded() {
    guard !isLoaded else { return }
    isLoaded = true
    if let log = try? Data(contentsOf: fileURL) {
      for line in log.split(separator: UInt8(ascii: "\n")) {
        guard let tab = line.firstIndex(of: UInt8(ascii: "\t")) else { continue }
        lineCount += 1
        let value = line[line.index(after: tab)...]
        entries[String(decoding: line[..<tab], as: UTF8.self)] =
          value.isEmpty ? nil : Data(base64Encoded: Data(value))
      }
    } else if let former = try? Data(contentsOf: formerFileURL) {
      let values = (try? JSONDecoder().decode([String: String].self, from: former)) ?? [:]
      entries = values.compactMapValues { Data(base64Encoded: $0) }
      needsRewrite = true
    }
  }

  private func writeNow() {
    writeScheduled = false
    let appended = lineCount + changedKeys.count
    if needsRewrite || appended > 2 * max(entries.count, 100) || !append(changedKeys) {
      rewrite()
    } else {
      lineCount = appended
    }
    changedKeys = []
    // The change tags can be fetched again, and a restored device must not start
    // with tags for records its database never held.
    CloudSyncBackupExclusion.exclude(fileURL.deletingLastPathComponent())
  }

  /// Adds the current value of each key to the end of the file. Starts with a
  /// line break, so a line an earlier crash cut short stays separate.
  private func append(_ keys: Set<String>) -> Bool {
    guard let file = try? FileHandle(forWritingTo: fileURL) else { return false }
    defer { try? file.close() }
    do {
      try file.seekToEnd()
      try file.write(contentsOf: Data(("\n" + lines(for: keys)).utf8))
      return true
    } catch {
      return false
    }
  }

  private func rewrite() {
    let directory = fileURL.deletingLastPathComponent()
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    do {
      try Data(lines(for: entries.keys).utf8).write(to: fileURL, options: [.atomic])
    } catch {
      needsRewrite = true
      return
    }
    needsRewrite = false
    lineCount = entries.count
    try? FileManager.default.removeItem(at: formerFileURL)
  }

  private func lines(for keys: some Sequence<String>) -> String {
    keys.map { "\($0)\t\(entries[$0]?.base64EncodedString() ?? "")\n" }.joined()
  }

  private func key(accountIdentifier: String, zoneName: String, recordName: String) -> String {
    keyPrefix(accountIdentifier: accountIdentifier, zoneName: zoneName) + encoded(recordName) + "|"
  }

  private func keyPrefix(accountIdentifier: String, zoneName: String) -> String {
    encoded(accountIdentifier) + "|" + encoded(zoneName) + "|"
  }

  private func encoded(_ value: String) -> String {
    Data(value.utf8).base64EncodedString()
  }
}
