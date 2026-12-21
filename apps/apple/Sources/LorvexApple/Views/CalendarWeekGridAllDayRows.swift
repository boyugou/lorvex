import LorvexCore
import SwiftUI

/// How many rows of the week grid's all-day strip each day may show, and the
/// arithmetic of sizing the strip by dragging its bottom edge.
///
/// A row holds one pill. A day with more items than the cap shows one fewer
/// than the cap and a "+N" pill for the rest, so the cap is also the most rows
/// any day takes. The strip is as tall as its busiest day's rows, so a light
/// week keeps a short strip whatever the cap.
enum CalendarAllDayRows {
  /// The rows a day shows until the person sizes the strip.
  static let defaultRows = 3
  /// The fewest rows the strip can be sized to: one item and the "+N" pill.
  static let minimumRows = 2
  /// The hours of the time grid that sizing the strip always leaves on screen.
  static let minimumVisibleHours: CGFloat = 3
  /// The height of the strip's draggable bottom edge, centered on its rule.
  static let handleHeight: CGFloat = 8
  /// A single line plus its vertical insets. Adjacent columns and the
  /// overlaid event share a 20 pt pitch, including the inter-row gap.
  static let rowHeight: CGFloat = 18
  /// The space between two pills in a day's column.
  static let spacing = LorvexDesign.Spacing.xxs

  /// The items a day shows under `cap`: all of them when they fit, otherwise
  /// the first `cap - 1`, events before tasks, leaving the last row for "+N".
  static func shown(events: Int, tasks: Int, cap: Int) -> (events: Int, tasks: Int) {
    guard events + tasks > cap else { return (events, tasks) }
    let room = max(0, cap - 1)
    let shownEvents = min(events, room)
    return (shownEvents, min(tasks, room - shownEvents))
  }

  /// The rows the strip takes for days holding `itemCounts` items: the
  /// busiest day's, at most `cap`.
  static func rows(itemCounts: [Int], cap: Int) -> Int {
    itemCounts.map { min($0, cap) }.max() ?? 0
  }

  /// The cap the strip is laid out with: the `stored` one, at most `fitting`
  /// rows when the grid has been measured, and never under ``minimumRows``.
  /// The stored cap is kept as it is, so a window made shorter for a while
  /// does not lower it.
  static func cap(stored: Int, fitting: Int?) -> Int {
    max(minimumRows, min(stored, fitting ?? stored))
  }

  /// `rows` kept within ``minimumRows`` and `upperBound`.
  static func clamped(_ rows: Int, upperBound: Int) -> Int {
    min(max(rows, minimumRows), max(minimumRows, upperBound))
  }

  /// The distance from one row of pills to the next, from the height of a
  /// strip's day columns showing `rows` rows; zero under two rows, where a
  /// column's minimum height can make one row look taller than it is.
  static func pitch(columnsHeight: CGFloat, rows: Int) -> CGFloat {
    guard rows >= 2, columnsHeight > 0 else { return 0 }
    return ((columnsHeight + spacing) / CGFloat(rows) * 2).rounded() / 2
  }

  /// The most rows the strip can take and still leave ``minimumVisibleHours``
  /// of the time grid on screen, when the strip, the rule under it and the
  /// time grid share `sharedHeight`; nil until a row pitch is measured.
  static func fittingRows(sharedHeight: CGFloat, rowPitch: CGFloat, hourHeight: CGFloat) -> Int? {
    guard rowPitch > 0, sharedHeight > 0 else { return nil }
    // A strip of k rows is k * pitch - spacing tall inside its padding, and
    // the rule under it is one point.
    let padding = 2 * CalendarWeekGridMetrics.allDayStripContentPadding
    let room = sharedHeight - minimumVisibleHours * hourHeight - padding - 1 + spacing
    return max(0, Int((room / rowPitch).rounded(.down)))
  }

  /// The rows a drag of the strip's bottom edge by `translation` points sets,
  /// from `startRows`: a row for each `rowPitch` moved, to the nearest, kept
  /// within ``minimumRows`` and `upperBound`.
  static func dragged(from startRows: Int, translation: CGFloat, rowPitch: CGFloat, upperBound: Int) -> Int {
    guard rowPitch > 0 else { return startRows }
    return clamped(startRows + Int((translation / rowPitch).rounded()), upperBound: upperBound)
  }
}

/// A drag of the all-day strip's bottom edge under way: where it started, the
/// rows the strip showed then, and the cap stored then, which a drag that
/// comes back to its start leaves as it was.
struct CalendarAllDayDrag: Equatable {
  let startLocation: CGPoint
  let startRows: Int
  let storedRows: Int

  /// The cap to store while the drag points at `rows`: those rows, or the cap
  /// stored before the drag when it points back at the rows it started from.
  func storedCap(forRows rows: Int) -> Int {
    rows == startRows ? storedRows : rows
  }
}

/// The height the all-day strip and the time grid share, kept outside view
/// state because it changes on every frame of a window resize and the grid
/// draws only from the rows it allows (``CalendarWeekGridView/allDayFittingRows``).
@MainActor
final class CalendarAllDayGeometry {
  var sharedHeight: CGFloat = 0
}

extension CalendarGridDay {
  /// The items the all-day strip holds for this day: its all-day events and
  /// its tasks without a time.
  var allDayItemCount: Int { allDayEvents.count + scheduledTasks.count }
}

// MARK: - The strip's bottom edge

extension CalendarWeekGridView {
  /// The cap the all-day strip is laid out with: the host's stored cap kept
  /// clear of the time grid's minimum, or ``CalendarAllDayRows/defaultRows``
  /// for a host that stores none.
  var allDayCap: Int {
    guard let allDayRows else { return CalendarAllDayRows.defaultRows }
    return CalendarAllDayRows.cap(stored: allDayRows.wrappedValue, fitting: allDayFittingRows)
  }

  /// Takes a measured row pitch or shared height, whichever changed, and
  /// recomputes the rows that fit from both, so the limit follows either
  /// measurement whichever arrives first. The grid is laid out again only
  /// when that number of rows changes.
  func allDayMeasured(rowPitch: CGFloat? = nil, sharedHeight: CGFloat? = nil) {
    guard allDayRows != nil else { return }
    // A strip under two rows measures no pitch; the last one measured stands.
    let pitch = rowPitch.flatMap { $0 > 0 ? $0 : nil } ?? allDayRowPitch
    if pitch != allDayRowPitch { allDayRowPitch = pitch }
    if let sharedHeight { allDayGeometry.sharedHeight = sharedHeight }
    let fitting = CalendarAllDayRows.fittingRows(
      sharedHeight: allDayGeometry.sharedHeight, rowPitch: pitch, hourHeight: hourHeight)
    if fitting != allDayFittingRows { allDayFittingRows = fitting }
  }

  /// The rule under the all-day strip. When the host stores a cap and the
  /// strip can show more rows than ``CalendarAllDayRows/minimumRows`` (a day
  /// holds more items, and the window has room for them), the rule is also
  /// the strip's bottom edge: dragging it shows a row more or fewer for each
  /// row's height moved, and a double-click puts back the default.
  func allDayDivider(_ columns: [CalendarGridDay], cap: Int) -> some View {
    let counts = columns.map(\.allDayItemCount)
    let busiest = counts.max() ?? 0
    let upperBound = min(busiest, allDayFittingRows ?? busiest)
    return Divider()
      .overlay {
        if let allDayRows, upperBound > CalendarAllDayRows.minimumRows {
          allDayResizeHandle(
            allDayRows, rows: CalendarAllDayRows.rows(itemCounts: counts, cap: cap),
            upperBound: upperBound)
        }
      }
      // Above the time grid, so the half of the edge that overlaps the grid's
      // top takes the pointer.
      .zIndex(1)
  }

  private func allDayResizeHandle(_ stored: Binding<Int>, rows: Int, upperBound: Int) -> some View {
    Color.clear
      .frame(height: CalendarAllDayRows.handleHeight)
      .overlay {
        Capsule()
          .fill(allDayDrag == nil ? AnyShapeStyle(.secondary.opacity(0.55)) : AnyShapeStyle(.tint))
          .frame(width: 34, height: 3)
          .allowsHitTesting(false)
      }
      .contentShape(Rectangle())
      .calendarResizeCursor()
      .gesture(
        // Global, because the edge moves with the strip as rows come and go.
        // The grid's own minimum distance, so a double-click that moves a point
        // or two still resets; rows count from where the press began.
        DragGesture(minimumDistance: Self.dragMinimumDistance, coordinateSpace: .global)
          .onChanged { value in
            let drag =
              allDayDrag.flatMap { $0.startLocation == value.startLocation ? $0 : nil }
              ?? CalendarAllDayDrag(
                startLocation: value.startLocation, startRows: rows, storedRows: stored.wrappedValue)
            if allDayDrag != drag { allDayDrag = drag }
            let next = drag.storedCap(
              forRows: CalendarAllDayRows.dragged(
                from: drag.startRows, translation: value.translation.height,
                rowPitch: allDayRowPitch, upperBound: upperBound))
            if stored.wrappedValue != next { stored.wrappedValue = next }
          }
          .onEnded { _ in allDayDrag = nil }
      )
      .onTapGesture(count: 2) {
        lorvexAnimated { stored.wrappedValue = CalendarAllDayRows.defaultRows }
      }
      // VoiceOver reads the edge as a slider of rows and moves it a row at a time.
      .accessibilityRepresentation {
        Slider(
          value: Binding(
            get: { Double(rows) },
            set: { value in
              let next = CalendarAllDayRows.clamped(Int(value.rounded()), upperBound: upperBound)
              if next != rows { stored.wrappedValue = next }
            }),
          in: Double(CalendarAllDayRows.minimumRows)...Double(upperBound),
          step: 1
        ) {
          Text(
            String(
              localized: "calendar.all_day_strip.resize.a11y", defaultValue: "All-day rows",
              table: "Localizable", bundle: LorvexL10n.bundle))
        }
      }
      .help(
        String(
          localized: "calendar.all_day_strip.resize.help",
          defaultValue: "Drag to show more or fewer all-day items. Double-click to reset.",
          table: "Localizable", bundle: LorvexL10n.bundle)
      )
      .accessibilityIdentifier("calendar.allDay.resize")
  }
}
