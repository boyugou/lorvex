import Foundation
import GRDB
import LorvexRuntime
import LorvexStore

/// Turns a raw thrown error into a category the alert layer can present without
/// leaking internal detail, and preserves the original technical detail so a
/// host can log it to `error_logs`.
///
/// The problem it solves: `LorvexCoreError.unsupportedOperation` is a catch-all
/// carrying three distinct flavors of message — user-appropriate *validation*
/// ("Mood must be between 1 and 5."), *not-found* text that interpolates a raw
/// UUIDv7 entity id ("Habit 'a1b2…' not found."), and internal *invariant*
/// post-conditions ("Habit 'a1b2…' missing after insert."). A raw GRDB
/// ``DatabaseError`` (embedded SQL / file paths) can travel the same alert path.
/// None of the raw id / SQL / invariant strings should ever reach a human alert.
///
/// This maps any error to one of four categories:
///
/// - ``Category/validation`` — the bound message is already a clean, human
///   sentence with no raw identifier or internal marker; the host shows it.
/// - ``Category/notFound`` — an entity lookup missed; the host shows a generic
///   localized "no longer exists" line instead of the id-bearing text.
/// - ``Category/generic`` — a TRANSIENT storage failure (a locked / busy
///   database), internal invariant, or opaque error; the host shows a generic
///   localized "try again" line, because retrying may succeed.
/// - ``Category/unrecoverable`` — a PERMANENTLY-fatal storage failure (a schema
///   mismatch / downgrade / failed migration, an unresolvable managed location,
///   or a fatal SQLite result code such as `SQLITE_FULL` / `SQLITE_CORRUPT`).
///   Retrying will not help, so the host shows distinct non-retry copy — and,
///   for a database written by a newer build, an "update Lorvex" line.
///
/// A failure the app words itself — a ``Reason``, recognized from the core's
/// typed error — classifies as ``Category/validation`` whose display message is
/// the reason's localized sentence, so it reads in the interface language.
///
/// Every other classification runs on the core's error messages, which are
/// authored in English at the throw sites, so the marker checks are matched
/// against a known source language rather than localized copy. The mapping is
/// deliberately conservative: anything it cannot vouch for as a clean
/// validation sentence is treated as ``Category/generic`` so no raw internal
/// string can slip through.
///
/// This layer is human-alert-only. The MCP tool-result envelope reads the
/// specific `errorDescription` directly and is unaffected.
public enum UserFacingError {
  /// The four presentation buckets an alert surface distinguishes. `notFound`,
  /// `generic`, and `unrecoverable` are shown as host-supplied localized copy;
  /// `validation` shows the bound message verbatim.
  public enum Category: Sendable, Equatable, Codable {
    case validation
    case notFound
    /// A transient / retryable failure — the "please try again" copy.
    case generic
    /// A permanently-fatal storage failure. The associated ``Fatal`` selects
    /// which non-retry copy the host shows.
    case unrecoverable(Fatal)
  }

  /// Which fatal-storage copy an ``Category/unrecoverable`` classification maps
  /// to. Never carries the raw error detail — that stays in
  /// ``Classification/technicalDetail`` for the diagnostics ring.
  public enum Fatal: Sendable, Equatable, Codable {
    /// A generic fatal storage failure (a schema mismatch / failed migration, an
    /// unresolvable managed location, or a fatal SQLite code — out of space,
    /// I/O error, can't-open, not-a-database, corrupt, or read-only).
    case storageUnavailable
    /// The database was written by a NEWER build of Lorvex; the fix is to update
    /// the app, so this maps to the "update Lorvex" copy.
    case databaseNewer
  }

  /// The result of classifying an error: the presentation category, the clean
  /// message to display for ``Category/validation`` (`nil` otherwise, since the
  /// host substitutes localized copy), the typed ``Reason`` when the app words
  /// the failure itself, and the raw technical detail to route to `error_logs`
  /// (never shown to the user). It is `Codable` so a failure classified where
  /// its typed error is in hand (a notification action the app delegate runs)
  /// can travel to the store that presents it, across a relaunch included.
  public struct Classification: Sendable, Equatable, Codable {
    public let category: Category
    /// The user-appropriate sentence to display for ``Category/validation``
    /// (the reason's localized sentence when ``reason`` is set); `nil` for
    /// ``Category/notFound`` / ``Category/generic``, whose copy the host
    /// supplies localized.
    public let displayMessage: String?
    /// The typed failure behind a ``Category/validation`` classification whose
    /// wording the app owns, or `nil` when the message is the core's own.
    public let reason: Reason?
    /// The original message / description (may contain a raw UUID, SQL, or an
    /// internal invariant) for the diagnostics ring. Never presented.
    public let technicalDetail: String

    public init(
      category: Category, displayMessage: String?, technicalDetail: String, reason: Reason? = nil
    ) {
      self.category = category
      self.displayMessage = displayMessage
      self.reason = reason
      self.technicalDetail = technicalDetail
    }
  }

  /// Localized copy for the host-supplied categories. Every Lorvex surface — the
  /// Mac app, the iPhone and iPad app, and Siri and Shortcuts — presents
  /// ``standard``, so a failure reads the same wherever it surfaces; a test can
  /// build its own copy to tell the categories apart.
  public struct Copy: Sendable {
    public static var cloudConnection: String {
      String(
        localized: "error.cloud_sync.connection",
        defaultValue: "Couldn’t reach iCloud. Check your internet connection and try again.",
        table: "Localizable", bundle: CoreL10n.bundle)
    }

    /// Shown for ``Category/notFound`` (e.g. "That item no longer exists.").
    public let itemNoLongerExists: String
    /// Shown for ``Category/generic`` (e.g. "Something went wrong. Please try again.").
    public let somethingWentWrong: String
    /// Shown for ``Category/unrecoverable`` with ``Fatal/storageUnavailable``
    /// (e.g. "Lorvex can't access its data storage, so this couldn't be
    /// completed. Please restart Lorvex.").
    public let storageUnavailable: String
    /// Shown for ``Category/unrecoverable`` with ``Fatal/databaseNewer`` (e.g.
    /// "This database was created by a newer version of Lorvex. Please update
    /// Lorvex to open it.").
    public let databaseNewer: String

    public init(
      itemNoLongerExists: String, somethingWentWrong: String,
      storageUnavailable: String, databaseNewer: String
    ) {
      self.itemNoLongerExists = itemNoLongerExists
      self.somethingWentWrong = somethingWentWrong
      self.storageUnavailable = storageUnavailable
      self.databaseNewer = databaseNewer
    }

    /// The copy in the interface language, read from the LorvexCore catalog.
    public static var standard: Copy {
      Copy(
        itemNoLongerExists: String(
          localized: "error.item_gone", defaultValue: "That item no longer exists.",
          table: "Localizable", bundle: CoreL10n.bundle),
        somethingWentWrong: String(
          localized: "error.generic", defaultValue: "Something went wrong. Please try again.",
          table: "Localizable", bundle: CoreL10n.bundle),
        storageUnavailable: String(
          localized: "error.storage_unavailable",
          defaultValue:
            "Lorvex can’t access its data storage, so this couldn’t be completed. Please restart Lorvex.",
          table: "Localizable", bundle: CoreL10n.bundle),
        databaseNewer: String(
          localized: "error.database_newer",
          defaultValue:
            "This database was created by a newer version of Lorvex. Please update Lorvex to open it.",
          table: "Localizable", bundle: CoreL10n.bundle))
    }
  }

  /// Classify `error` into a presentation category plus the raw detail to log.
  /// An error that carries its own classification
  /// (``UserFacingClassifiedError``) returns it unchanged.
  public static func classify(_ error: Error) -> Classification {
    if let classified = error as? any UserFacingClassifiedError {
      return classified.userFacingClassification
    }

    // Permanently-fatal storage failures escalate to `unrecoverable` with
    // non-retry copy, BEFORE the transient-DatabaseError branch below (fatal
    // SQLite codes are `DatabaseError`s too). `displayMessage` stays nil so only
    // host-supplied localized copy shows; the raw detail routes to `error_logs`.
    if let fatal = fatalStorageClassification(error) {
      return fatal
    }

    // A failure the app words itself shows its localized sentence; the core's
    // English description stays the technical detail.
    if let reason = Reason(error) {
      return classification(of: error, as: reason)
    }

    // A GRDB failure carries SQL text and, in the "database is locked" case, an
    // on-disk file path. A non-fatal code (locked / busy / and any other code
    // not enumerated as fatal) is transient: generic "try again", regardless of
    // wording.
    if let dbError = error as? DatabaseError {
      return Classification(
        category: .generic, displayMessage: nil, technicalDetail: String(describing: dbError))
    }

    if let coreError = error as? LorvexCoreError {
      switch coreError {
      case .taskNotFound:
        return Classification(
          category: .notFound, displayMessage: nil,
          technicalDetail: coreError.errorDescription ?? "taskNotFound")
      case .notFound:
        // A typed lookup miss: present the generic "no longer exists" copy while
        // keeping the id-bearing description (`errorDescription`) for diagnostics.
        // Matches the classification the string path produces for the equivalent
        // "<Noun> '<uuid>' not found." message.
        return Classification(
          category: .notFound, displayMessage: nil,
          technicalDetail: coreError.errorDescription ?? "notFound")
      case .emptyTitle:
        // ``Reason/titleRequired``; the reason check above returns the same.
        return classification(of: coreError, as: .titleRequired)
      case .validation(_, let message):
        // A typed validation failure carries a clean, user-appropriate sentence;
        // show it verbatim, as the string path does for a marker-free message.
        return Classification(
          category: .validation, displayMessage: message, technicalDetail: message)
      case .conflict(let message, _):
        // A uniqueness collision carries a clean, user-appropriate sentence (the
        // colliding name + recommended action, no raw id); show it verbatim, the
        // same presentation the string path gives its marker-free message.
        return Classification(
          category: .validation, displayMessage: message, technicalDetail: message)
      case .unsupportedOperation(let message):
        return classifyMessage(message)
      case .malformedCoreData:
        // An internal core→app decode-contract break: not user-actionable, so
        // show the generic surface while logging the exact field path/reason.
        return Classification(
          category: .generic, displayMessage: nil,
          technicalDetail: coreError.errorDescription ?? "malformedCoreData")
      }
    }

    // Any other `LocalizedError` with wording: inspect it — a clean sentence
    // (e.g. an EventKit permission message) passes through, while anything
    // carrying a raw id / SQL / invariant is genericized.
    if let localized = error as? LocalizedError, let description = localized.errorDescription {
      return classifyMessage(description)
    }

    // An opaque error whose `String(describing:)` we cannot vouch for.
    return Classification(
      category: .generic, displayMessage: nil, technicalDetail: String(describing: error))
  }

  /// The classification of `error`, which the app words as `reason`: its
  /// localized sentence is the display message, and the error's own English
  /// description stays the technical detail.
  private static func classification(of error: Error, as reason: Reason) -> Classification {
    let detail = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
    return Classification(
      category: .validation, displayMessage: reason.localizedMessage, technicalDetail: detail,
      reason: reason)
  }

  /// Classify a failure known only by its message — a system error's
  /// already-localized wording, or text that was never a thrown error — with
  /// the same marker checks ``classify(_:)`` applies to a `LocalizedError`: a
  /// clean sentence is shown as written, and one carrying a raw id, SQL, or an
  /// internal invariant is genericized.
  public static func classify(message: String) -> Classification {
    classifyMessage(message)
  }

  /// Resolve a classification to the string an alert should present, using
  /// host-supplied localized `copy` for every category except `validation`.
  public static func message(for classification: Classification, copy: Copy) -> String {
    switch classification.category {
    case .validation:
      return classification.displayMessage ?? copy.somethingWentWrong
    case .notFound:
      return copy.itemNoLongerExists
    case .generic:
      return copy.somethingWentWrong
    case .unrecoverable(let fatal):
      switch fatal {
      case .storageUnavailable:
        return copy.storageUnavailable
      case .databaseNewer:
        return copy.databaseNewer
      }
    }
  }

  // MARK: - Fatal-storage classification

  /// Classify the permanently-unrecoverable storage failures, or `nil` when
  /// `error` is not one. These originate in the store's open path (a schema
  /// mismatch / downgrade / failed migration, an unresolvable managed location)
  /// or are a `DatabaseError` carrying a fatal SQLite result code; each escalates
  /// to ``Category/unrecoverable`` with non-retry copy. The raw detail is kept in
  /// `technicalDetail` for `error_logs` and never shown.
  static func fatalStorageClassification(_ error: Error) -> Classification? {
    // A database written by a NEWER Lorvex: the one actionable fix is to update.
    if let downgrade = error as? LorvexStore.SchemaDowngrade {
      return Classification(
        category: .unrecoverable(.databaseNewer), displayMessage: nil,
        technicalDetail: String(describing: downgrade))
    }
    // A schema mismatch / structural incompleteness / failed shipped migration:
    // the build or on-disk structure is wrong, not transiently busy.
    if let mismatch = error as? LorvexStore.SchemaMismatch {
      return Classification(
        category: .unrecoverable(.storageUnavailable), displayMessage: nil,
        technicalDetail: String(describing: mismatch))
    }
    if let incomplete = error as? LorvexStore.SchemaIncomplete {
      return Classification(
        category: .unrecoverable(.storageUnavailable), displayMessage: nil,
        technicalDetail: incomplete.description)
    }
    if let migrationFailed = error as? LorvexStore.SchemaMigrationFailed {
      return Classification(
        category: .unrecoverable(.storageUnavailable), displayMessage: nil,
        technicalDetail: String(describing: migrationFailed))
    }
    // No safe managed-storage location (e.g. the App Group container is
    // unavailable on a sandboxed build): opening cannot proceed.
    if let location = error as? DbLocationError {
      return Classification(
        category: .unrecoverable(.storageUnavailable), displayMessage: nil,
        technicalDetail: location.description)
    }
    // A fatal SQLite result code — out of space, I/O error, can't-open,
    // not-a-database, corrupt, read-only. BUSY / LOCKED and any other code fall
    // through to the transient generic branch.
    if let dbError = error as? DatabaseError, isFatalDatabaseError(dbError) {
      return Classification(
        category: .unrecoverable(.storageUnavailable), displayMessage: nil,
        technicalDetail: String(describing: dbError))
    }
    return nil
  }

  /// A competing writer or an interrupted read says nothing about whether the
  /// displayed records still exist. Keep them until the next successful read.
  public static func isTemporaryDatabaseReadFailure(_ error: Error) -> Bool {
    guard let databaseError = error as? DatabaseError else { return false }
    return databaseError.isInterruptionError || databaseError.resultCode == .SQLITE_BUSY
      || databaseError.resultCode == .SQLITE_LOCKED
  }

  /// Whether a `DatabaseError`'s result code is one of the enumerated FATAL,
  /// non-retryable codes. Extended codes fold onto their primary code, so e.g.
  /// `SQLITE_IOERR_*` and `SQLITE_READONLY_*` are covered. `SQLITE_BUSY` /
  /// `SQLITE_LOCKED` (and every code not listed) are treated as transient.
  static func isFatalDatabaseError(_ error: DatabaseError) -> Bool {
    switch error.resultCode.primaryResultCode {
    case .SQLITE_FULL, .SQLITE_IOERR, .SQLITE_CANTOPEN, .SQLITE_NOTADB,
      .SQLITE_CORRUPT, .SQLITE_READONLY:
      return true
    default:
      return false
    }
  }

  // MARK: - Message inspection

  /// Classify a bound English message. A message is treated as clean validation
  /// only when it carries no internal-invariant marker, no storage marker, and
  /// no raw entity identifier; otherwise it is genericized so the raw detail
  /// stays out of the alert.
  static func classifyMessage(_ message: String) -> Classification {
    let lowered = message.lowercased()

    // Internal post-conditions ("missing after insert", "not found after
    // mutation") are developer-facing invariants — always generic.
    if invariantMarkers.contains(where: lowered.contains) {
      return Classification(category: .generic, displayMessage: nil, technicalDetail: message)
    }

    // Storage-layer wording that could carry SQL / schema names.
    if storageMarkers.contains(where: lowered.contains) {
      return Classification(category: .generic, displayMessage: nil, technicalDetail: message)
    }

    // A raw UUIDv7 entity id must never surface. A lookup miss reads as "no
    // longer exists"; anything else id-bearing is generic.
    if containsRawIdentifier(message) {
      let category: Category = notFoundPhrases.contains(where: lowered.contains) ? .notFound : .generic
      return Classification(category: category, displayMessage: nil, technicalDetail: message)
    }

    // No raw id, no internal markers: a clean, human validation sentence.
    return Classification(category: .validation, displayMessage: message, technicalDetail: message)
  }

  /// True when `message` contains a canonical hyphenated UUID (any version),
  /// the shape of every `EntityID` / typed id in the store.
  static func containsRawIdentifier(_ message: String) -> Bool {
    message.range(of: uuidPattern, options: [.regularExpression, .caseInsensitive]) != nil
  }

  private static let uuidPattern =
    "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"

  private static let invariantMarkers = [
    "missing after",
    "after insert",
    "after import",
    "after mutation",
    "after update",
    "after upsert",
    "after restore",
    "after exception",
  ]

  private static let storageMarkers = [
    "sqlite",
    "no such table",
    "no such column",
    "database is locked",
    "database disk image",
    "constraint failed",
    "foreign key constraint",
  ]

  private static let notFoundPhrases = [
    "not found",
    "no longer",
    "does not exist",
    "doesn't exist",
  ]
}

/// An error that carries the user-facing classification of the failure it
/// stands for, made where that failure was in hand — a failure reworded for
/// Siri and Shortcuts, for example. ``UserFacingError/classify(_:)`` returns
/// ``userFacingClassification`` unchanged, so wrapping a failure never loses
/// its category, reason, or technical detail.
public protocol UserFacingClassifiedError: Error {
  /// The classification of the failure this error stands for.
  var userFacingClassification: UserFacingError.Classification { get }
}
