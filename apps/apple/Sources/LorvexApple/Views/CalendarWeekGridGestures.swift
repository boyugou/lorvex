import LorvexCore
import SwiftUI

/// Drag-to-move / resize / create gesture builders for `CalendarWeekGridView`,
/// plus the minute-of-day and date construction math they share with the grid
/// body. Kept as an extension on the view so the gestures read and write the
/// view's `@State` drag-preview drafts directly without threading bindings.
extension CalendarWeekGridView {
  /// Maps a Y-coordinate in the day column to a minute-of-day, clamped to
  /// `[0, 24*60-1]`.
  func minuteOfDay(forY y: CGFloat) -> Int {
    let clampedY = max(0, min(CGFloat(24) * hourHeight - 1, y))
    return Int(clampedY / hourHeight * 60)
  }

  /// Maps a Y-coordinate to a minute-of-day, snapped to the nearest `snapTo`
  /// minutes. When `roundingUp` is true (used for end-of-drag), rounds
  /// upward so a small drag still yields a non-zero block.
  func snappedMinute(
    forY y: CGFloat, snapTo: Int, roundingUp: Bool = false
  ) -> Int {
    let raw = minuteOfDay(forY: y)
    if roundingUp {
      return ((raw + snapTo - 1) / snapTo) * snapTo
    }
    return (raw / snapTo) * snapTo
  }

  func createInGap(on day: CalendarGridDay, atY y: CGFloat) {
    let window = CalendarGridMove.draftWindow(atY: y, hourHeight: hourHeight, day: day)
    createAt(day.date, window.lowerBound, window.count)
  }

  /// Drag-to-create gesture: press-and-drag on empty space sketches a
  /// translucent block; release commits a new event whose start is the
  /// earlier Y (snapped to 15 min) and duration is the drag span (snapped,
  /// minimum 15 min).
  func createGesture(for day: CalendarGridDay, dayIndex: Int) -> some Gesture {
    DragGesture(minimumDistance: Self.dragMinimumDistance)
      .onChanged { value in
        createDraft = CreateDraft(
          dayIndex: dayIndex,
          startY: value.startLocation.y,
          currentY: value.location.y)
      }
      .onEnded { value in
        defer { createDraft = nil }
        let topY = min(value.startLocation.y, value.location.y)
        let bottomY = max(value.startLocation.y, value.location.y)
        // Require a real vertical sweep (≥ one snap row) before committing a
        // drag-created event. A 6 pt twitch on what the user intended as a
        // tap-to-create would otherwise silently make a 15-min event at the
        // wrong duration; below the threshold we fall through to the
        // tap handler at the original press point.
        let dragHeight = bottomY - topY
        let snapRowHeight = hourHeight * CGFloat(Self.snapMinutes) / 60
        guard dragHeight >= snapRowHeight else {
          createInGap(on: day, atY: value.startLocation.y)
          return
        }
        let rawStart = minuteOfDay(forY: topY)
        let rawEnd = minuteOfDay(forY: bottomY)
        let snap = Self.snapMinutes
        let snappedStart = (rawStart / snap) * snap
        // Round duration UP so a drag-end at 10:14 still yields a 15-min slot
        // (rather than collapsing to 0).
        let rawDuration = max(snap, rawEnd - snappedStart)
        let snappedDuration = ((rawDuration + snap - 1) / snap) * snap
        let clampedStart = max(0, min(24 * 60 - snappedDuration, snappedStart))
        createAt(day.date, clampedStart, snappedDuration)
      }
  }

  /// Move gesture: vertical drag shifts the start time; horizontal drag spans
  /// adjacent day columns. Visual preview updates `rescheduleDraft` while the
  /// finger is down; release commits via `store.rescheduleCalendarEvent`, so ⌘Z puts the event back.
  func moveGesture(
    for block: CalendarGridTimedBlock,
    dayIndex: Int,
    totalDays: Int,
    columnWidth: CGFloat
  ) -> some Gesture {
    DragGesture(minimumDistance: Self.dragMinimumDistance)
      .onChanged { value in
        rescheduleDraft = RescheduleDraft(
          blockID: block.event.id,
          kind: .move,
          translation: value.translation,
          columnWidth: columnWidth)
      }
      .onEnded { value in
        let totalMinutes = block.endMin - block.startMin
        let landing = CalendarGridMove.landing(
          startMinute: block.startMin, duration: totalMinutes, translation: value.translation,
          hourHeight: hourHeight, columnWidth: columnWidth, dayIndex: dayIndex,
          dayCount: totalDays)
        clearRescheduleDraft()

        // Build the new start / end Dates from the displayed date + minute-of-day.
        let targetDayDate = dayDate(dayIndex + landing.dayShift)
        let startDate = dateAtMinute(of: targetDayDate, minute: landing.startMinute)
        let endDate = dateAtMinute(
          of: targetDayDate, minute: landing.startMinute + totalMinutes)
        // Drop a zero-movement drop so an accidental nudge doesn't fire a write.
        guard !landing.isUnchanged else { return }
        Task { @MainActor in
          await store.rescheduleCalendarEvent(
            block.event, newStart: startDate, newEnd: endDate, undoManager: undoManager)
        }
      }
  }

  /// Move gesture for a timed task's block: the same drag as an event's. A
  /// vertical drag shifts the task's start in quarter hours, a horizontal drag
  /// moves it to another day column, and the block keeps its length. Release
  /// plans the task there through `store.planTasks`, so ⌘Z puts it back. The
  /// preview stays where it was dropped until the write has landed and the grid
  /// has reloaded, so the block does not flash back to its old time first.
  func taskMoveGesture(
    for block: CalendarGridTaskBlock,
    dayIndex: Int,
    totalDays: Int,
    columnWidth: CGFloat
  ) -> some Gesture {
    DragGesture(minimumDistance: Self.dragMinimumDistance)
      .onChanged { value in
        rescheduleDraft = RescheduleDraft(
          blockID: block.id,
          kind: .move,
          translation: value.translation,
          columnWidth: columnWidth)
      }
      .onEnded { value in
        let landing = CalendarGridMove.landing(
          startMinute: block.startMin, duration: block.endMin - block.startMin,
          translation: value.translation, hourHeight: hourHeight, columnWidth: columnWidth,
          dayIndex: dayIndex, dayCount: totalDays)
        guard !landing.isUnchanged else {
          clearRescheduleDraft()
          return
        }
        let targetDay = dayDate(dayIndex + landing.dayShift)
        Task { @MainActor in
          await store.planTasks(
            ids: [block.task.id], on: targetDay, time: .start(landing.startMinute),
            undoManager: undoManager)
          clearRescheduleDraft()
        }
      }
  }

  /// Resize gesture for a timed task's block, from its top grip (`edge` is
  /// ``CalendarGridMove/Edge/start``) or its bottom grip (``CalendarGridMove/Edge/end``):
  /// a vertical drag moves that edge in quarter hours and leaves the other where
  /// it is, and the block never gets shorter than one quarter hour. Release sets
  /// the task's time through `store.planTasks`, so ⌘Z restores the old one, and
  /// the task's estimate stays as it was. As with a move, the preview stays
  /// where it was dropped until the write has landed and the grid has reloaded.
  func taskResizeGesture(
    for block: CalendarGridTaskBlock, dayIndex: Int, edge: CalendarGridMove.Edge
  ) -> some Gesture {
    DragGesture(minimumDistance: Self.dragMinimumDistance)
      .onChanged { value in
        rescheduleDraft = RescheduleDraft(
          blockID: block.id,
          kind: edge == .end ? .resize : .resizeTop,
          translation: CGSize(width: 0, height: value.translation.height),
          columnWidth: 0)
      }
      .onEnded { value in
        let current = block.startMin..<block.endMin
        let resized = CalendarGridMove.resized(
          current, edge: edge, translationHeight: value.translation.height,
          hourHeight: hourHeight)
        guard resized != current else {
          clearRescheduleDraft()
          return
        }
        Task { @MainActor in
          await store.planTasks(
            ids: [block.task.id], on: dayDate(dayIndex), time: .exactly(resized),
            undoManager: undoManager)
          clearRescheduleDraft()
        }
      }
  }

  /// The date of the visible column `index`, counted from the first column.
  func dayDate(_ index: Int) -> Date {
    calendar.date(byAdding: .day, value: index, to: weekStart) ?? weekStart
  }

  /// The drag preview's release: whether the drop commits (a real move/resize)
  /// or the drop is rejected by the store's editable/all-day/recurring/multi-day
  /// guard, the preview always snaps back to the block's live layout at drop
  /// time — the store call is async and has no synchronous reject signal to
  /// react to differently. Animating this clear keeps that snap-back a settle
  /// rather than an abrupt disappearance, matching the rest of the app's
  /// motion bar for every other cleared draft state.
  func clearRescheduleDraft() {
    lorvexAnimated(LorvexDesign.Motion.quick) {
      rescheduleDraft = nil
    }
  }

  /// Resize gesture: vertical-only drag at the bottom edge of a block,
  /// preserving the start time and adjusting the end time. Snap + minimum
  /// duration are applied on commit.
  func resizeGesture(for block: CalendarGridTimedBlock) -> some Gesture {
    DragGesture(minimumDistance: Self.dragMinimumDistance)
      .onChanged { value in
        rescheduleDraft = RescheduleDraft(
          blockID: block.event.id,
          kind: .resize,
          translation: CGSize(width: 0, height: value.translation.height),
          columnWidth: 0)
      }
      .onEnded { value in
        let resized = CalendarGridMove.resized(
          block.startMin..<block.endMin, edge: .end, translationHeight: value.translation.height,
          hourHeight: hourHeight, minimumLength: Self.minimumBlockMinutes)
        clearRescheduleDraft()
        guard resized.upperBound != block.endMin else { return }
        let dayDate = calendar.date(byAdding: .day, value: 0, to: weekStart) ?? weekStart
        // Resize handles are disabled for multi-day clipped blocks; for
        // editable single-day blocks the event's own startDate remains the
        // authoritative day.
        let parsedDay = AppStore.ymdFormatter.date(from: block.event.startDate) ?? dayDate
        let startDate = dateAtMinute(of: parsedDay, minute: block.startMin)
        let endDate = dateAtMinute(of: parsedDay, minute: resized.upperBound)
        Task { @MainActor in
          await store.rescheduleCalendarEvent(
            block.event, newStart: startDate, newEnd: endDate, isResize: true, undoManager: undoManager)
        }
      }
  }

  /// Top-edge resize: vertical-only drag at the block's top edge. Adjusts
  /// `startTime` (earlier when dragging up, later when dragging down) and
  /// keeps `endTime` fixed. The snap and the minimum duration
  /// (`minimumBlockMinutes`) are applied on commit, so a drag past the end
  /// stops that many minutes before it.
  func resizeTopGesture(for block: CalendarGridTimedBlock) -> some Gesture {
    DragGesture(minimumDistance: Self.dragMinimumDistance)
      .onChanged { value in
        rescheduleDraft = RescheduleDraft(
          blockID: block.event.id,
          kind: .resizeTop,
          translation: CGSize(width: 0, height: value.translation.height),
          columnWidth: 0)
      }
      .onEnded { value in
        // Dragging up gives an earlier start, dragging down a later one.
        let resized = CalendarGridMove.resized(
          block.startMin..<block.endMin, edge: .start,
          translationHeight: value.translation.height, hourHeight: hourHeight,
          minimumLength: Self.minimumBlockMinutes)
        clearRescheduleDraft()
        guard resized.lowerBound != block.startMin else { return }
        let parsedDay =
          AppStore.ymdFormatter.date(from: block.event.startDate) ?? weekStart
        let startDate = dateAtMinute(of: parsedDay, minute: resized.lowerBound)
        let endDate = dateAtMinute(of: parsedDay, minute: block.endMin)
        Task { @MainActor in
          await store.rescheduleCalendarEvent(
            block.event, newStart: startDate, newEnd: endDate, isResize: true, undoManager: undoManager)
        }
      }
  }

  /// Combines a calendar day with a minute-of-day into an absolute `Date`.
  ///
  /// `minute == 1440` is the legitimate "end of this day / midnight on the
  /// next day" sentinel — the drag-to-resize bottom edge can produce it for
  /// a 23:00 → 24:00 expansion. Clamping the components to `hour ≤ 23` then
  /// would collapse the end to 23:00 on the same day, silently producing a
  /// zero-length event the export layer expands to a 5-minute one, so it
  /// rolls over to next-day midnight.
  ///
  /// The minute is a clock reading, as the grid draws it, not time elapsed
  /// since midnight, which is an hour off on a day the clocks change.
  func dateAtMinute(of day: Date, minute: Int) -> Date {
    CalendarEventTiming.timed(
      on: day, atMinute: max(0, min(24 * 60, minute)), minutes: 0, timeZone: calendar.timeZone, dayCalendar: calendar
    ).start
  }
}
