@preconcurrency import EventKit
import Foundation
import LorvexCore
import LorvexStore

/// `EventKitAccessing` over a real `EKEventStore` (or any `EventKitEventStoring`
/// fake in tests).
///
/// All EKEventStore work runs inside the actor, off the main actor. The
/// dedicated Lorvex calendar is created lazily on first write; its
/// `calendarIdentifier` is cached through the injected `loadCalendarID` /
/// `saveCalendarID` closures so it is not re-searched every call.
actor LiveEventKitAccess: EventKitAccessing {
  static let lorvexCalendarTitle = "Lorvex"

  let store: any EventKitEventStoring
  private let loadCalendarID: @Sendable () async -> String?
  private let saveCalendarID: @Sendable (String) async -> Void
  private let authorizationStatusProvider: @Sendable () -> EKAuthorizationStatus
  private let readAuthorizationProvider: @Sendable () -> Bool
  /// Persisted "Lorvex has been granted calendar read access" latch. EKEventKit's
  /// static `authorizationStatus` can keep returning a stale `notDetermined` for
  /// the rest of a session after an in-app grant; the latch records the grant so
  /// reads don't regress to "denied" mid-session (it is overridden only by a
  /// *real* `denied`/`restricted`, never by `notDetermined`).
  private let loadConfirmedReadAccess: @Sendable () -> Bool
  private let saveConfirmedReadAccess: @Sendable (Bool) -> Void

  init(
    store: any EventKitEventStoring = EKEventStore(),
    loadCalendarID: @escaping @Sendable () async -> String? = { nil },
    saveCalendarID: @escaping @Sendable (String) async -> Void = { _ in },
    authorizationStatusProvider: @escaping @Sendable () -> EKAuthorizationStatus = {
      EKEventStore.authorizationStatus(for: .event)
    },
    readAuthorizationProvider: @escaping @Sendable () -> Bool = {
      switch EKEventStore.authorizationStatus(for: .event) {
      case .fullAccess: true
      default: false
      }
    },
    loadConfirmedReadAccess: @escaping @Sendable () -> Bool = { false },
    saveConfirmedReadAccess: @escaping @Sendable (Bool) -> Void = { _ in }
  ) {
    self.store = store
    self.loadCalendarID = loadCalendarID
    self.saveCalendarID = saveCalendarID
    self.authorizationStatusProvider = authorizationStatusProvider
    self.readAuthorizationProvider = readAuthorizationProvider
    self.loadConfirmedReadAccess = loadConfirmedReadAccess
    self.saveConfirmedReadAccess = saveConfirmedReadAccess
  }

  func requestAccess() async throws -> Bool {
    if isReadAuthorized() {
      return true
    }
    switch authorizationStatusProvider() {
    case .notDetermined:
      let granted = try await store.requestFullAccessToEvents()
      if granted {
        // Latch the grant and refresh the store: the instance created at launch
        // (before the grant) otherwise keeps reading an empty/denied snapshot
        // until the app relaunches.
        saveConfirmedReadAccess(true)
        store.reset()
      }
      return granted
    case .fullAccess:
      saveConfirmedReadAccess(true)
      return true
    case .denied, .restricted, .writeOnly:
      return false
    @unknown default:
      return false
    }
  }

  nonisolated func isReadAuthorized() -> Bool {
    readAuthorizationState().canRead
  }

  nonisolated func readAuthorizationState() -> EventKitReadAuthorizationState {
    if readAuthorizationProvider() {
      saveConfirmedReadAccess(true)
      return .authorized
    }
    // Not directly authorized: distinguish a *stale* `notDetermined` (trust the
    // grant latch) from a genuine `denied`/`restricted`/write-only (respect it).
    switch authorizationStatusProvider() {
    case .denied, .restricted, .writeOnly:
      return .unavailable
    case .fullAccess:
      saveConfirmedReadAccess(true)
      return .authorized
    case .notDetermined where loadConfirmedReadAccess():
      return .staleNotDeterminedGrant
    default:
      return .unavailable
    }
  }

  func availableCalendars() async throws -> [EventKitCalendarDescriptor] {
    try await calendarDescriptors(writableOnly: false)
  }

  func writableCalendars() async throws -> [EventKitCalendarDescriptor] {
    try await calendarDescriptors(writableOnly: true)
  }

  private func calendarDescriptors(writableOnly: Bool) async throws -> [EventKitCalendarDescriptor] {
    guard isReadAuthorized() else { throw EventKitAccessError.readAccessDenied }
    let lorvexID = await loadCalendarID()
    let calendars = store.eventCalendars()
    return EventKitImport.calendars(
      writableOnly ? calendars.filter { $0.allowsContentModifications } : calendars,
      excluding: lorvexID,
      untitled: String(
        localized: "calendar.picker.untitled", defaultValue: "Untitled Calendar",
        table: "Localizable", bundle: LorvexL10n.bundle),
      color: { writableOnly ? Self.hexColor(from: $0.cgColor) : nil })
  }

  func lorvexEventCalendarID(lorvexEventID: String, dayHint: String?) async -> String? {
    guard isReadAuthorized() else { return nil }
    guard
      let calendar = resolveLorvexEvent(
        key: nil, lorvexID: lorvexEventID, dayHints: dayHint.map { [$0] } ?? [])?.calendar
    else {
      return nil
    }
    // A mirror in the dedicated Lorvex calendar maps to the picker's nil default.
    if let lorvexID = await loadCalendarID(), calendar.calendarIdentifier == lorvexID {
      return nil
    }
    guard calendar.allowsContentModifications else { return nil }
    return calendar.calendarIdentifier
  }

  func fetchEvents(
    start: Date, end: Date, windowEndDay: String,
    calendarFilter: EventKitCalendarFilter = .all
  ) async throws -> [EventKitFetchedEvent] {
    guard isReadAuthorized() else {
      throw EventKitAccessError.readAccessDenied
    }
    var occurrences: [EventKitOccurrence] = []
    var seriesStarts: [String: EventKitFetchedEvent] = [:]
    var seriesLookedUp = Set<String>()
    let lorvexID = await loadCalendarID()
    store.forEachImportCandidate(
      from: start, to: end, lorvexCalendarID: lorvexID, filter: calendarFilter
    ) { ekEvent, legacyBase in
      guard var fetched = Self.fetchedEvent(from: ekEvent) else { return }
      fetched.legacyKey = legacyBase
      // Where the series starts: EventKit resolves a repeating event's item
      // identifier to its first occurrence. Looked up once per series; a
      // first occurrence that was itself moved does not say where the rule
      // starts.
      if ekEvent.hasRecurrenceRules, seriesLookedUp.insert(fetched.key).inserted,
        let first = store.calendarItem(withIdentifier: ekEvent.calendarItemIdentifier)
          as? EKEvent,
        !first.isDetached, let start = Self.fetchedEvent(from: first),
        start.key == fetched.key
      {
        var start = start
        start.legacyKey = fetched.legacyKey
        seriesStarts[fetched.key] = start
      }
      occurrences.append(
        EventKitOccurrence(
          event: fetched,
          isDetached: ekEvent.isDetached,
          occurrenceYmd: ekEvent.occurrenceDate.map {
            Self.ymdString(from: $0, timeZone: ekEvent.timeZone ?? .current)
          }))
    }
    // Collapse the one-EKEvent-per-occurrence enumeration into master rows with
    // recurrence exceptions plus standalone rows for moved occurrences, so
    // moved/cancelled occurrences render correctly (see EventKitSeriesAssembly).
    return EventKitSeriesAssembly.assemble(
      occurrences, seriesStarts: seriesStarts, windowEndYmd: windowEndDay)
  }

  func upsertLorvexEvent(
    existingKey: String?,
    title: String,
    start: Date,
    end: Date,
    isAllDay: Bool,
    location: String?,
    notesPatch: EventKitNotesPatch,
    recurrence: String?,
    lorvexEventID: String,
    target: EventKitWriteTarget = .lorvexDefault,
    timeZone: TimeZone? = nil,
    previousDays: [String] = []
  ) async throws -> EventKitWriteResult {
    guard try await requestAccess() else {
      throw EventKitAccessError.writeAccessDenied
    }
    // Reuse an existing mirror only when it carries the Lorvex marker or, for the
    // by-key path, already sits in the target — never hijack an unrelated event.
    let reused: EKEvent? = {
      guard
        let found = resolveLorvexEvent(
          key: existingKey, lorvexID: lorvexEventID, dayHints: previousDays, newStart: start)
      else {
        return nil
      }
      if Self.hasLorvexEventMarker(found, id: lorvexEventID) { return found }
      if case .calendar(let id) = target, found.calendar?.calendarIdentifier == id {
        return found
      }
      return nil
    }()
    // Editing an existing recurring mirror is a whole-series edit: rewrite the
    // series' first occurrence with `.futureEvents`. EventKit rejects
    // `.thisEvent` once recurrence rules change, and `.thisEvent` would
    // otherwise detach a single occurrence; `.futureEvents` from the first
    // occurrence rewrites every occurrence. A new event, or reuse of a
    // non-recurring one, saves as itself with `.thisEvent`.
    let editingSeries = reused?.hasRecurrenceRules == true
    let writeEvent = reused.map { editingSeries ? seriesMaster(for: $0) : $0 }
    let userNotes: String?
    switch notesPatch {
    case .preserve:
      userNotes = Self.userNotes(
        fromMarkedNotes: writeEvent?.notes, lorvexID: lorvexEventID)
    case .replace(let replacement):
      userNotes = replacement
    }
    return try await save(
      CalendarEventExport(
        title: title, startDate: start, endDate: end, isAllDay: isAllDay, timeZone: timeZone,
        location: location, notes: userNotes, recurrence: recurrence),
      lorvexEventID: lorvexEventID, into: writeEvent, target: target,
      span: editingSeries ? .futureEvents : .thisEvent)
  }

  /// Writes `export` into `existing`, or into a new event when that is nil.
  func save(
    _ export: CalendarEventExport, lorvexEventID: String, into existing: EKEvent?,
    target: EventKitWriteTarget, span: EKSpan
  ) async throws -> EventKitWriteResult {
    let calendar = try await resolveWriteCalendar(target, reusing: existing)
    let ekEvent = existing ?? store.makeEvent()
    try fill(ekEvent, with: export, lorvexEventID: lorvexEventID)
    ekEvent.calendar = calendar
    try store.save(ekEvent, span: span, commit: true)
    return EventKitWriteResult(providerEventKey: EventKitImport.stableKey(for: ekEvent))
  }

  /// Gives `ekEvent` everything `export` says, and the marker in its notes.
  func fill(
    _ ekEvent: EKEvent, with export: CalendarEventExport, lorvexEventID: String
  ) throws {
    ekEvent.title = export.title
    // The all-day flag goes first: EventKit normalizes dates against the flag
    // already set, so a reused all-day event would floor new times to
    // midnight and stretch a new end to 23:59:59 of its day.
    ekEvent.isAllDay = export.isAllDay
    if export.isAllDay || export.timeZone != nil { ekEvent.timeZone = export.timeZone }
    ekEvent.startDate = export.startDate
    ekEvent.endDate = export.endDate
    ekEvent.location = export.location
    ekEvent.notes = Self.notesWithMarker(userNotes: export.notes, lorvexID: lorvexEventID)
    ekEvent.recurrenceRules = try EventKitRecurrenceBridge.rules(
      from: export.recurrence, timeZone: export.timeZone ?? .current)
  }

  func replaceFutureLorvexEventSeries(
    originalLorvexEventID: String,
    occurrenceDate: Date,
    occurrenceDay: String? = nil,
    replacement: CalendarEventExport,
    replacementLorvexEventID: String,
    target: EventKitWriteTarget = .lorvexDefault
  ) async throws -> EventKitWriteResult {
    guard try await requestAccess() else {
      throw EventKitAccessError.writeAccessDenied
    }
    guard
      let occurrence = resolveLorvexOccurrence(
        lorvexID: originalLorvexEventID, occurrenceDate: occurrenceDate, occurrenceDay: occurrenceDay)
    else {
      throw EventKitAccessError.originalMirrorOccurrenceUnresolved(
        eventID: originalLorvexEventID)
    }

    let recurrenceRules = try EventKitRecurrenceBridge.rules(
      from: replacement.recurrence, timeZone: replacement.timeZone ?? .current)
    let calendar = try await resolveWriteCalendar(target, reusing: occurrence)
    occurrence.title = replacement.title
    // The all-day flag before the dates, as in `upsertLorvexEvent`.
    occurrence.isAllDay = replacement.isAllDay
    if replacement.isAllDay || replacement.timeZone != nil { occurrence.timeZone = replacement.timeZone }
    occurrence.startDate = replacement.startDate
    occurrence.endDate = replacement.endDate
    occurrence.location = replacement.location
    occurrence.notes = Self.notesWithMarker(
      userNotes: replacement.notes, lorvexID: replacementLorvexEventID)
    occurrence.recurrenceRules = recurrenceRules
    occurrence.calendar = calendar
    try store.save(occurrence, span: .futureEvents, commit: true)
    return EventKitWriteResult(providerEventKey: EventKitImport.stableKey(for: occurrence))
  }

  /// Resolve the EKCalendar a write-back lands in for `target`. An explicit
  /// writable calendar wins; `keepExisting` leaves a reused event where it is; a
  /// default choice — or an id that no longer resolves to a writable calendar —
  /// falls back to the dedicated Lorvex calendar (created on first use).
  private func resolveWriteCalendar(
    _ target: EventKitWriteTarget, reusing reused: EKEvent?
  ) async throws -> EKCalendar {
    switch target {
    case .calendar(let id):
      if let calendar = store.calendar(withIdentifier: id), calendar.allowsContentModifications {
        return calendar
      }
      return try await ensureLorvexCalendar()
    case .keepExisting:
      if let existing = reused?.calendar { return existing }
      return try await ensureLorvexCalendar()
    case .lorvexDefault:
      return try await ensureLorvexCalendar()
    }
  }

  func deleteLorvexEvent(providerEventKey: String) async throws {
    guard try await requestAccess() else {
      throw EventKitAccessError.writeAccessDenied
    }
    guard let ekEvent = resolveEvent(key: providerEventKey) else { return }
    try removeWholeSeries(ekEvent)
  }

  func deleteLorvexEvent(lorvexEventID: String, dayHints: [String] = []) async throws {
    guard try await requestAccess() else {
      throw EventKitAccessError.writeAccessDenied
    }
    guard let ekEvent = resolveLorvexEvent(key: nil, lorvexID: lorvexEventID, dayHints: dayHints)
    else { return }
    try removeWholeSeries(ekEvent)
  }

  func removeLorvexEventOccurrence(
    lorvexEventID: String, occurrenceDate: Date, occurrenceDay: String? = nil
  ) async throws {
    guard try await requestAccess() else {
      throw EventKitAccessError.writeAccessDenied
    }
    guard
      let occurrence = resolveLorvexOccurrence(
        lorvexID: lorvexEventID, occurrenceDate: occurrenceDate, occurrenceDay: occurrenceDay)
    else { return }
    try store.remove(occurrence, span: .thisEvent, commit: true)
  }

  func removeFutureLorvexEventSeries(
    lorvexEventID: String, occurrenceDate: Date, occurrenceDay: String? = nil
  ) async throws {
    guard try await requestAccess() else {
      throw EventKitAccessError.writeAccessDenied
    }
    guard
      let occurrence = resolveLorvexOccurrence(
        lorvexID: lorvexEventID, occurrenceDate: occurrenceDate, occurrenceDay: occurrenceDay)
    else { return }
    try store.remove(occurrence, span: .futureEvents, commit: true)
  }

  /// Remove a Lorvex mirror as a whole. A recurring mirror deletes its entire
  /// series: normalize to the first occurrence (`seriesMaster(for:)`) and remove
  /// with `EKSpan.futureEvents`, so every occurrence goes rather than leaving the
  /// rest orphaned in the user's live calendar. A non-recurring mirror removes as
  /// itself with `.thisEvent`. Dropping a single occurrence of a series is a
  /// different operation — see `removeLorvexEventOccurrence`.
  func removeWholeSeries(_ event: EKEvent) throws {
    guard event.hasRecurrenceRules else {
      try store.remove(event, span: .thisEvent, commit: true)
      return
    }
    try store.remove(seriesMaster(for: event), span: .futureEvents, commit: true)
  }

  /// Normalize a recurring EKEvent to its series' first occurrence. A predicate
  /// scan resolves whichever occurrence lands in its window, but a whole-series
  /// edit/delete must act on the first occurrence so `EKSpan.futureEvents` spans
  /// the entire series. `EKEventStore` resolves a recurring event's identifier to
  /// its first occurrence; falls back to `event` when it cannot be re-resolved
  /// (e.g. an unsaved event with no identifier index).
  func seriesMaster(for event: EKEvent) -> EKEvent {
    guard let master = store.calendarItem(withIdentifier: event.calendarItemIdentifier) as? EKEvent
    else { return event }
    return master
  }

  // MARK: - Lorvex calendar

  private func ensureLorvexCalendar() async throws -> EKCalendar {
    if let cachedID = await loadCalendarID(),
      let calendar = store.calendar(withIdentifier: cachedID)
    {
      return calendar
    }
    guard let source = store.preferredCalendarSource else {
      throw EventKitAccessError.noWritableSource
    }
    // The account may hold the calendar already: another Mac created it, or a
    // full sync of the account gave it a new identifier.
    if let existing = store.eventCalendars().first(where: {
      $0.title == Self.lorvexCalendarTitle && $0.allowsContentModifications
        && $0.source?.sourceIdentifier == source.sourceIdentifier
    }) {
      await saveCalendarID(existing.calendarIdentifier)
      return existing
    }
    let calendar = store.makeCalendar()
    calendar.title = Self.lorvexCalendarTitle
    calendar.source = source
    try store.saveCalendar(calendar, commit: true)
    await saveCalendarID(calendar.calendarIdentifier)
    return calendar
  }

  /// Resolve the EKEvent for a Lorvex-originated event: by cached `key` when
  /// present, else by the `lorvex-event-id:` notes marker (the
  /// device-independent breadcrumb written on every Lorvex export).
  func resolveLorvexEvent(
    key: String?, lorvexID: String, dayHints: [String], newStart: Date? = nil
  ) -> EKEvent? {
    if let key, let byKey = resolveEvent(key: key) {
      return byKey
    }
    let day: TimeInterval = 24 * 3600
    var centers = dayHints.compactMap { LorvexDateFormatters.ymdUTC.date(from: $0) }
    if let newStart { centers.append(newStart) }
    for center in centers {
      // A day label is independent of the device zone and can differ from the
      // provider's date. Allow for either side of midnight and either offset.
      if let found = findLorvexEvent(
        id: lorvexID,
        from: center.addingTimeInterval(-2 * day), to: center.addingTimeInterval(2 * day))
      {
        return found
      }
    }
    let now = Date()
    // Keep the fallback below EventKit's four-year cap. This also lets us find
    // mirrors moved in Apple Calendar when their new date is unknown to Lorvex.
    return findLorvexEvent(
      id: lorvexID, from: now.addingTimeInterval(-90 * day), to: now.addingTimeInterval(1350 * day))
  }

  private func findLorvexEvent(id: String, from start: Date, to end: Date) -> EKEvent? {
    let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
    return store.events(matching: predicate).first { Self.hasLorvexEventMarker($0, id: id) }
  }

  private static func hasLorvexEventMarker(_ event: EKEvent, id: String) -> Bool {
    let marker = "\(lorvexCalendarEventPrefix)\(id)"
    guard let notes = event.notes, notes.contains(marker) else { return false }
    return notes.split(whereSeparator: \.isNewline).contains { $0 == marker }
  }

  /// Resolve a specific occurrence instance of a mirrored Lorvex recurring
  /// event. Removing that occurrence with `.thisEvent` records EventKit's EXDATE.
  func resolveLorvexOccurrence(
    lorvexID: String, occurrenceDate: Date, occurrenceDay: String?
  ) -> EKEvent? {
    let calendar = Calendar.current
    // A detached replacement's clock and zone can differ from the series.
    // Use the original civil slot for identity and its approximate time only
    // to break ties within the matching slot.
    let center =
      occurrenceDay.flatMap { LorvexDateFormatters.ymdUTC.date(from: $0) }
      ?? occurrenceDate
    let span: TimeInterval = 2 * 24 * 3600
    let start = center.addingTimeInterval(-span)
    let end = center.addingTimeInterval(span)
    let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
    return store.events(matching: predicate)
      .filter { event in
        guard Self.hasLorvexEventMarker(event, id: lorvexID) else { return false }
        var occurrenceCalendar = calendar
        if !event.isAllDay, let zone = event.timeZone { occurrenceCalendar.timeZone = zone }
        guard let original = event.occurrenceDate ?? event.startDate else { return false }
        if let occurrenceDay {
          return Self.ymdString(from: original, timeZone: occurrenceCalendar.timeZone) == occurrenceDay
        }
        return occurrenceCalendar.isDate(original, inSameDayAs: occurrenceDate)
      }
      .min {
        abs($0.startDate.timeIntervalSince(occurrenceDate))
          < abs($1.startDate.timeIntervalSince(occurrenceDate))
      }
  }

  /// Resolve an EKEvent by its stable key (external identifier or event
  /// identifier). A direct identifier lookup is O(1); failing that (the key is
  /// an external identifier, which has no direct lookup), scan a window of
  /// events. `dayHint` (`yyyy-MM-dd`) tightens that window to a few days around
  /// the known event date so the inspector's per-open resolution stays cheap;
  /// without a hint it falls back to a broad multi-year scan (the write-back
  /// path, which has no date in hand).
  private func resolveEvent(key: String, dayHint: String? = nil) -> EKEvent? {
    let qualified = EventKitProviderIdentity.components(key)
    let lookup = qualified?.base ?? key
    if let item = store.calendarItem(withIdentifier: lookup) as? EKEvent,
      qualified == nil || item.calendar?.calendarIdentifier == qualified?.calendarID
    {
      return item
    }
    if let qualified,
      let item = store.calendarItems(withExternalIdentifier: lookup).compactMap({ $0 as? EKEvent })
        .first(where: { $0.calendar?.calendarIdentifier == qualified.calendarID })
    {
      return item
    }
    let start: Date
    let end: Date
    if let dayHint, let day = LorvexDateFormatters.ymd.date(from: dayHint) {
      start = day.addingTimeInterval(-2 * 24 * 3600)
      end = day.addingTimeInterval(2 * 24 * 3600)
    } else {
      let now = Date()
      start = now.addingTimeInterval(-2 * 365 * 24 * 3600)
      end = now.addingTimeInterval(5 * 365 * 24 * 3600)
    }
    let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
    return store.events(matching: predicate).first {
      if let qualified {
        return EventKitImport.stableKey(for: $0) == qualified.base
          && $0.calendar?.calendarIdentifier == qualified.calendarID
      }
      return EventKitImport.stableKey(for: $0) == key
    }
  }

  func missingEventKeys(
    _ keys: [String], calendarFilter: EventKitCalendarFilter
  ) async -> Set<String> {
    guard isReadAuthorized(), !keys.isEmpty else { return [] }
    let lorvexID = await loadCalendarID()
    var missing = Set<String>()
    for key in keys {
      // A key is the event's external identifier when it has one, else its
      // local identifier (`stableKey(for:)`).
      let qualified = EventKitProviderIdentity.components(key)
      let lookup = qualified?.base ?? key
      var items = store.calendarItems(withExternalIdentifier: lookup)
      if let local = store.calendarItem(withIdentifier: lookup) { items.append(local) }
      let mirrored = items.contains { item in
        guard let calendarID = item.calendar?.calendarIdentifier else { return false }
        if let qualified, calendarID != qualified.calendarID { return false }
        return calendarID != lorvexID && calendarFilter.allows(calendarID: calendarID)
      }
      if !mirrored { missing.insert(key) }
    }
    return missing
  }

  func eventSource(forEventKey key: String, dayHint: String?) async -> EventKitEventSource? {
    guard isReadAuthorized() else { return nil }
    guard let calendar = resolveEvent(key: key, dayHint: dayHint)?.calendar else { return nil }
    let title = calendar.title
    let account = calendar.source?.title
    return EventKitEventSource(
      calendarTitle: title.isEmpty
        ? String(
          localized: "calendar.picker.untitled", defaultValue: "Untitled Calendar", table: "Localizable",
          bundle: LorvexL10n.bundle)
        : title,
      accountTitle: account?.isEmpty == false ? account : nil)
  }
}
