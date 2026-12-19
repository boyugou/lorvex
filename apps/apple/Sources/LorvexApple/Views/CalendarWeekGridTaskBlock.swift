import LorvexCore
import SwiftUI

/// A timed task on the week grid, drawn at its time in the accent tint. It
/// borrows the task row's vocabulary rather than the event block's: a leading
/// circle that completes the task, and the calendar task surface
/// (`lorvexCalendarTaskSurface`, a hollow dashed outline) instead of an
/// event's solid fill and rail, so time set aside for the user's own work never
/// reads like a meeting. The block opens the task. Dragging it moves the
/// task's time and day (``taskMoveGesture(for:dayIndex:totalDays:columnWidth:)``),
/// and dragging its top or bottom edge changes its start or end
/// (``taskResizeGesture(for:dayIndex:edge:)``); both leave a finished task's
/// block alone. A time is also set in the task's detail or by suggested times
/// on Today. While a drag is under way the block reads the time its release
/// would give it. A block in a lane that overlap has narrowed below
/// ``LorvexDesign/CalendarMetrics/compactLaneWidth`` drops the circle and the
/// time line and shows its title alone, with the full label as its tooltip; its
/// context menu still completes the task.
extension CalendarWeekGridView {
  func taskBlock(
    _ block: CalendarGridTaskBlock, on day: CalendarGridDay, dayIndex: Int, totalDays: Int,
    columnWidth: CGFloat
  ) -> some View {
    let laneWidth = columnWidth / CGFloat(min(block.laneCount, maxDisplayedLanes))
    let y = CGFloat(block.startMin) / 60 * hourHeight
    // The drawn end carries the model's minimum; see `eventBlock`.
    let baseHeight = CGFloat(block.drawnEndMin - block.startMin) / 60 * hourHeight
    let color = LorvexDesign.Palette.accent
    let handoff = ScheduleHandoff(task: block.task, label: TaskDisplayText.delegation)
    let isRunning = handoff?.marker != .withAssistant && isRunningNow(block, on: day) && !block.isDone
    let isSelected = store.selectedTaskID == block.task.id
    let active = rescheduleDraft?.blockID == block.id ? rescheduleDraft : nil
    let preview = CalendarBlockMovePreview(draft: active)
    // A resize in progress cannot shrink the block below a quarter hour.
    let renderedHeight =
      active == nil
      ? baseHeight
      : max(baseHeight + preview.resizeBottom - preview.resizeTop, hourHeight / 4)
    // While a drag is under way the block reads the time its release would give it.
    let landed = active?.landedTime(
      of: block.startMin..<block.endMin, hourHeight: hourHeight,
      minimumLength: CalendarGridMove.snapMinutes)
    let isResizable = !block.isDone
    let showsResizeGrips = isSelected || hoveredBlockID == block.id
    let isCompact = laneWidth < LorvexDesign.CalendarMetrics.compactLaneWidth
    let isTight = baseHeight < LorvexDesign.CalendarMetrics.tightBlockHeight
    // The grips start past the completion circle, so a click on its upper half
    // still completes the task rather than starting a resize.
    let gripInset = isCompact ? 0 : CalendarEventBlockMetrics.taskCircleInset
    let baseLabel = blockAccessibilityLabel(
      calendarTimedTaskAccessibilityLabel(
        title: block.task.title, startMinutes: block.startMin, endMinutes: block.endMin),
      on: day, totalDays: totalDays)

    let label = handoff.map { lorvexDotJoined([baseLabel, $0.text]) } ?? baseLabel
    let blockWidth = max(laneWidth - CalendarEventBlockMetrics.laneGap, 8)
    let compactTitleWidth = blockWidth - LorvexDesign.Spacing.xs - CalendarEventBlockMetrics.compactTrailingPadding
    return Group {
      if isCompact {
        LorvexCalendarCompactBlockTitle(
          block.task.title, width: compactTitleWidth, isDone: block.isDone, handoff: handoff
        )
        .padding(.vertical, isTight ? 0 : CalendarEventBlockMetrics.verticalPadding)
      } else {
        LorvexCalendarBlockText(
          title: block.task.title,
          time: lorvexClockTimeLabel(minutes: landed?.lowerBound ?? block.startMin),
          range: lorvexClockRangeLabel(
            startMinutes: landed?.lowerBound ?? block.startMin,
            endMinutes: landed?.upperBound ?? block.endMin),
          isDone: block.isDone, handoff: handoff,
          verticalPadding: CalendarEventBlockMetrics.verticalPadding
        ) {
          taskCompletionCircle(for: block.task)
            .accessibilityIdentifier("calendar.weekgrid.taskBlock.complete")
        }
      }
    }
    .padding(.leading, LorvexDesign.Spacing.xs)
    .padding(
      .trailing,
      isCompact ? CalendarEventBlockMetrics.compactTrailingPadding : CalendarEventBlockMetrics.horizontalPadding
    )
    .frame(
      width: blockWidth,
      height: renderedHeight,
      alignment: .topLeading
    )
    .clipped()
    .lorvexCalendarTaskSurface(
      isDone: block.isDone,
      isEmphasized: isRunning || isSelected,
      cornerRadius: CalendarEventBlockMetrics.cornerRadius,
      lineWidth: isSelected ? 1.5 : 1,
      hidesContentBeneath: true
    )
    .calendarPointingHandCursor()
    .onHover { inside in
      if inside {
        hoveredBlockID = block.id
      } else if hoveredBlockID == block.id {
        hoveredBlockID = nil
      }
    }
    .overlay(alignment: .top) {
      if isResizable && baseHeight > 24 {
        resizeHandle(
          alignment: .top, color: color, visible: showsResizeGrips, leadingInset: gripInset,
          gesture: taskResizeGesture(for: block, dayIndex: dayIndex, edge: .start),
          select: { openTask(block.task) })
      }
    }
    .overlay(alignment: .bottom) {
      if isResizable {
        resizeHandle(
          alignment: .bottom, color: color, visible: showsResizeGrips, leadingInset: gripInset,
          gesture: taskResizeGesture(for: block, dayIndex: dayIndex, edge: .end),
          select: { openTask(block.task) })
      }
    }
    .contentShape(Rectangle())
    .zIndex(active != nil || isSelected ? 2 : 1)
    .offset(
      x: CGFloat(block.lane) * laneWidth + preview.move.width,
      y: y + preview.move.height + preview.resizeTop
    )
    .opacity(active == nil ? 1 : 0.85)
    .shadow(
      color: active != nil ? .black.opacity(0.16) : (isSelected ? color.opacity(0.35) : .clear),
      radius: active != nil
        ? CalendarEventBlockMetrics.activeShadowRadius
        : (isSelected ? CalendarEventBlockMetrics.selectedShadowRadius : 0),
      y: 2
    )
    // A finished task's time is the day's record, so its block stays put.
    .gesture(
      block.isDone
        ? nil
        : taskMoveGesture(
          for: block, dayIndex: dayIndex, totalDays: totalDays, columnWidth: columnWidth)
    )
    .onTapGesture { openTask(block.task) }
    .lorvexKeyboardActivation { openTask(block.task) }
    .contextMenu { taskContextMenu(for: block.task, isDone: block.isDone, from: day.date) }
    .help(isCompact ? label : "")
    // One stop per block, as the Today rows are: the completion circle, the
    // title and the time line would each read the label. Opening the task is
    // the default action and completing it a named one.
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isButton)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityLabel(label)
    .accessibilityAction { openTask(block.task) }
    .accessibilityAction(named: taskCompletionLabel(isDone: block.isDone)) {
      toggleCompletion(of: block.task)
    }
    .accessibilitySortPriority(
      Self.accessibilitySortPriority(
        dayIndex: dayIndex, totalDays: totalDays, startMinutes: block.startMin)
    )
    .accessibilityIdentifier("calendar.weekgrid.taskBlock")
  }

  /// The leading circle a task carries on the grid, in a timed block or an
  /// all-day pill: the same checkbox a task row carries, so completing a task
  /// from the calendar is one click. A done task shows the filled circle with
  /// its check. The circle keeps its glyph's own height, so it sits on the
  /// baseline of the title beside it.
  func taskCompletionCircle(for task: LorvexTask) -> some View {
    let isDone = task.status == .completed
    let label = taskCompletionLabel(isDone: isDone)
    return Button {
      toggleCompletion(of: task)
    } label: {
      Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
        .font(LorvexDesign.Typography.tertiaryText.weight(.medium))
        .foregroundStyle(LorvexDesign.Palette.accent.opacity(isDone ? 0.7 : 0.85))
        .frame(width: 16)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(label)
    .accessibilityLabel(label)
  }

  /// The name of the action that completes an open task or reopens a done one.
  func taskCompletionLabel(isDone: Bool) -> String {
    isDone
      ? String(localized: "common.reopen", defaultValue: "Reopen", table: "Localizable", bundle: LorvexL10n.bundle)
      : String(localized: "common.complete", defaultValue: "Complete", table: "Localizable", bundle: LorvexL10n.bundle)
  }

  func toggleCompletion(of task: LorvexTask) {
    Task { await store.toggleCalendarTaskCompletion(id: task.id, undoManager: undoManager) }
  }

  /// True while the clock sits inside this block on today's column, so a
  /// running time reads the same on the grid as on Today.
  private func isRunningNow(_ block: CalendarGridTaskBlock, on day: CalendarGridDay) -> Bool {
    guard day.dayKey == store.logicalTodayDateString, let now = store.nowMinutesInProductDay
    else { return false }
    return block.startMin <= now && now < block.endMin
  }
}
