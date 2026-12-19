import CoreGraphics
import Testing

@testable import LorvexApple

/// The all-day strip shows each day's items under a cap of rows, the last of
/// them a "+N" pill when the day holds more, and the person sizes the cap by
/// dragging the strip's bottom edge.
@Test("A day that fits shows everything; one that does not keeps a row for +N")
func allDayStripShowsWhatFitsUnderTheCap() {
  #expect(CalendarAllDayRows.shown(events: 2, tasks: 1, cap: 3) == (2, 1))
  #expect(CalendarAllDayRows.shown(events: 0, tasks: 0, cap: 2) == (0, 0))
  // Over the cap: cap - 1 items, events first.
  #expect(CalendarAllDayRows.shown(events: 3, tasks: 1, cap: 3) == (2, 0))
  #expect(CalendarAllDayRows.shown(events: 1, tasks: 5, cap: 3) == (1, 1))
  #expect(CalendarAllDayRows.shown(events: 0, tasks: 4, cap: 2) == (0, 1))
  #expect(CalendarAllDayRows.shown(events: 6, tasks: 7, cap: 6) == (5, 0))
}

@Test("The strip is as tall as its busiest day, up to the cap")
func allDayStripRowsFollowTheBusiestDay() {
  #expect(CalendarAllDayRows.rows(itemCounts: [0, 2, 1], cap: 3) == 2)
  #expect(CalendarAllDayRows.rows(itemCounts: [13, 2], cap: 3) == 3)
  #expect(CalendarAllDayRows.rows(itemCounts: [13, 2], cap: 6) == 6)
  #expect(CalendarAllDayRows.rows(itemCounts: [], cap: 3) == 0)
}

@Test("The stored cap is laid out within the minimum and what fits, and kept as stored")
func allDayCapStaysWithinTheMinimumAndWhatFits() {
  #expect(CalendarAllDayRows.cap(stored: 3, fitting: nil) == 3)
  #expect(CalendarAllDayRows.cap(stored: 9, fitting: 6) == 6)
  #expect(CalendarAllDayRows.cap(stored: 9, fitting: 0) == CalendarAllDayRows.minimumRows)
  #expect(CalendarAllDayRows.cap(stored: 1, fitting: nil) == CalendarAllDayRows.minimumRows)
}

@Test("A drag moves a row for each row's height, within the minimum and the busiest day")
func allDayEdgeDragStepsByWholeRows() {
  let pitch: CGFloat = 20
  #expect(CalendarAllDayRows.dragged(from: 3, translation: 9, rowPitch: pitch, upperBound: 13) == 3)
  #expect(CalendarAllDayRows.dragged(from: 3, translation: 11, rowPitch: pitch, upperBound: 13) == 4)
  #expect(CalendarAllDayRows.dragged(from: 3, translation: 61, rowPitch: pitch, upperBound: 13) == 6)
  #expect(CalendarAllDayRows.dragged(from: 3, translation: 400, rowPitch: pitch, upperBound: 7) == 7)
  #expect(CalendarAllDayRows.dragged(from: 3, translation: -100, rowPitch: pitch, upperBound: 7) == 2)
  // Before a pitch is measured, a drag changes nothing.
  #expect(CalendarAllDayRows.dragged(from: 3, translation: 100, rowPitch: 0, upperBound: 7) == 3)
}

@Test("The strip leaves the time grid three hours")
func allDayFittingRowsLeaveTheTimeGridItsMinimum() throws {
  let hour: CGFloat = 48
  let pitch: CGFloat = 20
  let rows = try #require(
    CalendarAllDayRows.fittingRows(sharedHeight: 500, rowPitch: pitch, hourHeight: hour))
  let strip =
    CGFloat(rows) * pitch - CalendarAllDayRows.spacing
    + 2 * CalendarWeekGridMetrics.allDayStripContentPadding + 1
  #expect(strip + 3 * hour <= 500)
  #expect(strip + pitch + 3 * hour > 500)
  #expect(CalendarAllDayRows.fittingRows(sharedHeight: 500, rowPitch: 0, hourHeight: hour) == nil)
  #expect(CalendarAllDayRows.fittingRows(sharedHeight: 100, rowPitch: pitch, hourHeight: hour) == 0)
}

@Test("The row pitch is read from two rows or more, to the half point")
func allDayRowPitchNeedsTwoRows() {
  let spacing = CalendarAllDayRows.spacing
  #expect(CalendarAllDayRows.pitch(columnsHeight: 3 * 18 + 2 * spacing, rows: 3) == 18 + spacing)
  #expect(CalendarAllDayRows.pitch(columnsHeight: 2 * 18 + spacing, rows: 2) == 18 + spacing)
  #expect(CalendarAllDayRows.pitch(columnsHeight: 2 * 18.2 + spacing, rows: 2) == 18 + spacing)
  #expect(CalendarAllDayRows.pitch(columnsHeight: 2 * 18.4 + spacing, rows: 2) == 18.5 + spacing)
  #expect(CalendarAllDayRows.pitch(columnsHeight: 20, rows: 1) == 0)
}

@Test("A drag stores the rows it points at, and the old cap when it comes back")
func allDayDragStoresWhatItPointsAt() {
  // The strip showed 6 rows of a stored 9, the busiest day having 6 items.
  let drag = CalendarAllDayDrag(startLocation: .zero, startRows: 6, storedRows: 9)
  #expect(drag.storedCap(forRows: 6) == 9)
  #expect(drag.storedCap(forRows: 5) == 5)
  #expect(drag.storedCap(forRows: 4) == 4)
}
