@preconcurrency import EventKit
import Foundation
import LorvexCore
import LorvexDomain
import LorvexStore

#if canImport(AppKit)
  import AppKit
#endif

extension LiveEventKitAccess {
  static func fetchedEvent(from event: EKEvent) -> EventKitFetchedEvent? {
    EventKitImport.project(
      event, as: .series(rule: EventKitRecurrenceBridge.json(from: event.recurrenceRules?.first)),
      color: hexColor(from: event.calendar?.cgColor),
      untitledCalendar: String(
        localized: "calendar.picker.untitled", defaultValue: "Untitled Calendar",
        table: "Localizable", bundle: LorvexL10n.bundle))
  }

  /// `#RRGGBB` for an EventKit calendar's color, resolved in sRGB, so ingested
  /// events carry their source calendar's color the same way list/habit colors
  /// are persisted. `nil` when the color can't be resolved to RGB.
  static func hexColor(from cgColor: CGColor?) -> String? {
    guard let cgColor else { return nil }
    #if canImport(AppKit)
      guard let srgb = NSColor(cgColor: cgColor)?.usingColorSpace(.sRGB) else { return nil }
      return String(
        format: "#%02X%02X%02X",
        Int((srgb.redComponent * 255).rounded()),
        Int((srgb.greenComponent * 255).rounded()),
        Int((srgb.blueComponent * 255).rounded()))
    #else
      return nil
    #endif
  }

  static func notesWithMarker(userNotes: String?, lorvexID: String) -> String {
    let marker = "\(lorvexCalendarEventPrefix)\(lorvexID)"
    if let base = userNotes, !base.isEmpty {
      return "\(base)\n\(marker)"
    }
    return marker
  }

  /// Recover the user-authored portion from a previously marked EventKit event
  /// before a preserve-only rewrite. The marker is always appended as its own
  /// line, so removing only an exact marker line cannot eat ordinary notes that
  /// merely mention a similar prefix. Lines are joined back with LF; a CR LF
  /// pair or a lone CR in the stored notes counts as one line break, so notes an
  /// account saved with Windows line endings keep each break once.
  static func userNotes(fromMarkedNotes notes: String?, lorvexID: String) -> String? {
    guard let notes else { return nil }
    let marker = "\(lorvexCalendarEventPrefix)\(lorvexID)"
    let preserved =
      notes
      .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
      .filter { $0 != marker }
      .joined(separator: "\n")
    return preserved.isEmpty ? nil : preserved
  }

  /// YMD form of an EventKit instant in its event timezone, so a recurring
  /// occurrence's original day and its fetched wall-clock fields compare in
  /// the same civil calendar. Scan-window callers may omit the timezone to use
  /// one snapshot of the current device timezone.
  static func ymdString(from date: Date, timeZone: TimeZone = .current) -> String {
    AllDayEventSpan.dayKey(for: date, timeZone: timeZone)
  }
}
