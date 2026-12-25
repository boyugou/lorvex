import LorvexCore
import SwiftUI

extension MobileCalendarDayColumn {
  func eventBlock(
    _ block: CalendarGridTimedBlock,
    day: CalendarGridDay,
    dayIndex: Int,
    allDays: [CalendarGridDay],
    columnWidth: CGFloat
  ) -> some View {
    let laneBand = max(
      columnWidth - LorvexDesign.CalendarMetrics.laneTrailingInset(columnWidth: columnWidth), 1)
    let laneWidth = laneBand / CGFloat(block.laneCount)
    let x = CGFloat(block.lane) * laneWidth
    let y = CGFloat(block.startMin) / 60 * hourHeight
    // The drawn end carries the model's minimum height; a floor here would
    // only run a short block under the one that starts right after it.
    let height = CGFloat(block.drawnEndMin - block.startMin) / 60 * hourHeight
    let isTight = compactTitleNeedsFullHeight(height)
    let isCompact = laneWidth < LorvexDesign.CalendarMetrics.compactLaneWidth
    let color = eventColor(block.event)
    let activeDrag = dragState?.eventID == block.event.id ? dragState : nil
    let active = activeDrag != nil
    let dragOffsetX: CGFloat = activeDrag?.translationX ?? 0
    let dragOffsetY: CGFloat = activeDrag?.translationY ?? 0
    let isReschedulable =
      onReschedule != nil && block.canEditOnGrid
    // Clear the color rail and keep narrow lanes for the title.
    let railWidth: CGFloat = isCompact ? 2 : 3
    let leadingPadding = railWidth + (isCompact ? LorvexDesign.Spacing.xxs : LorvexDesign.Spacing.sm)
    let trailingPadding: CGFloat = isCompact ? 1 : 5
    let blockWidth = max(laneWidth - 2, 10)
    return blockContent(
      isCompact: isCompact, isTight: isTight, title: block.event.title, time: block.timeLabel,
      range: block.rangeLabel, location: block.event.location, combined: !block.event.combinedEventCopies.isEmpty,
      textWidth: blockWidth - leadingPadding - trailingPadding
    )
    .padding(.leading, leadingPadding).padding(.trailing, trailingPadding)
    .lorvexCalendarScrollingLabel(
      blockHeight: height, topMargin: LorvexCalendarHourScale.topClearance(hourHeight: hourHeight)
    )
    .frame(width: blockWidth, height: height, alignment: .topLeading)
    .clipped()
    .lorvexOpaqueTintBackground(
      color.opacity(0.22), in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s)
    )
    .overlay(alignment: .leading) {
      Rectangle().fill(color).frame(width: railWidth).clipShape(
        RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
    }
    .overlay(RoundedRectangle(cornerRadius: LorvexDesign.Radius.s).stroke(color.opacity(0.35), lineWidth: 0.5))
    .contentShape(Rectangle())
    .zIndex(1)
    // Placed by layout, with the lift's travel as the only offset: a context
    // menu's lifted preview and a dialog's popover anchor to a view's laid-out
    // frame, so a block placed by an offset would open them at the column's
    // top-left corner instead of at the block.
    .alignmentGuide(.leading) { _ in -x }
    .alignmentGuide(.top) { _ in -y }
    .offset(x: dragOffsetX, y: dragOffsetY)
    .opacity(active ? 0.82 : 1)
    .shadow(color: active ? .black.opacity(0.18) : .clear, radius: 6, y: 2)
    .onTapGesture { onTapEvent(block.event) }
    // A block that lifts for rescheduling carries an empty menu, which attaches
    // no menu interaction: a real one would hold back the lift's press
    // (`MobileCalendarEventLift`). Its editor offers Delete, and VoiceOver gets
    // Delete as an action below.
    .contextMenu {
      if block.event.editable && !isReschedulable {
        Button {
          onTapEvent(block.event)
        } label: {
          Label(
            String(
              localized: "common.edit", defaultValue: "Edit", table: "Localizable",
              bundle: MobileL10n.bundle), systemImage: "pencil")
        }

        deleteButton(for: block.event, on: day.dayKey)
      }
    }
    .lorvexEventLift(
      rescheduleLift(
        for: block, dayIndex: dayIndex, allDays: allDays, columnWidth: columnWidth,
        isEnabled: isReschedulable)
    )
    .mobileCalendarEventDeletion(of: block.event, on: day.dayKey, deletion)
    // One VoiceOver element per block, as for a task block: the label on a
    // container with several texts would land on the title and on the time
    // separately and read the block twice. Every event is a button: it opens
    // its editor, or its detail when a device calendar owns it.
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isButton)
    .accessibilityLabel(
      blockAccessibilityLabel(block, namingDayOf: allDays.count > 1 ? day : nil)
    )
    .accessibilityAction { onTapEvent(block.event) }
    .accessibilityActions {
      if block.event.editable && isReschedulable { deleteButton(for: block.event, on: day.dayKey) }
    }
    .accessibilitySortPriority(Self.accessibilitySortPriority(startMin: block.startMin))
    // Haptic pickup when the long-press latches this block for reschedule, via
    // SwiftUI's native feedback (the same idiom the mobile task/habit rows use)
    // rather than a hand-rolled generator.
    .lorvexSensoryFeedback(.impact(weight: .medium), trigger: active) { _, isActive in isActive }
  }

  /// A compact block's title takes up to five lines. A wider block shows
  /// its title and time when they fit
  /// (``LorvexCalendarBlockText``).
  @ViewBuilder
  private func blockContent(
    isCompact: Bool, isTight: Bool, title: String, time: String?, range: String?, location: String?, combined: Bool,
    textWidth: CGFloat
  ) -> some View {
    if isCompact {
      LorvexCalendarCompactBlockTitle(title, width: textWidth)
        .padding(.vertical, isTight ? 0 : LorvexDesign.Spacing.xxs)
    } else {
      LorvexCalendarBlockText(
        title: title, time: time, range: range, location: location,
        titleFont: blockTitleFont,
        verticalPadding: 3
      ) {
        if combined { CalendarCombinedEventMark() }
      }
    }
  }

  /// The block's reschedule lift: a finger that rests on the block lifts it,
  /// vertical travel then shifts its start time, and on a page of several days
  /// horizontal travel moves it to another day's column. The block is written
  /// only when it lands somewhere new (``CalendarGridMove/landing``).
  func rescheduleLift(
    for block: CalendarGridTimedBlock,
    dayIndex: Int,
    allDays: [CalendarGridDay],
    columnWidth: CGFloat,
    isEnabled: Bool
  ) -> MobileCalendarEventLift {
    MobileCalendarEventLift(
      isEnabled: isEnabled,
      onMove: { travel in
        dragState = DragState(
          eventID: block.event.id, translationX: allDays.count > 1 ? travel.width : 0,
          translationY: travel.height)
      },
      onDrop: { travel in
        defer { dragState = nil }
        let landing = CalendarGridMove.landing(
          startMinute: block.startMin, duration: block.endMin - block.startMin,
          translation: travel, hourHeight: hourHeight, columnWidth: columnWidth,
          dayIndex: dayIndex, dayCount: allDays.count)
        guard !landing.isUnchanged else { return }
        onReschedule?(block.event, allDays[dayIndex + landing.dayShift].date, landing.startMinute)
      },
      onCancel: { dragState = nil })
  }

  private func deleteButton(for event: CalendarTimelineEvent, on dayKey: String) -> some View {
    Button(role: .destructive) {
      deletion.request(event, on: dayKey)
    } label: {
      Label(
        String(
          localized: "common.delete", defaultValue: "Delete", table: "Localizable",
          bundle: MobileL10n.bundle), systemImage: "trash")
    }
  }

  func eventColor(_ event: CalendarTimelineEvent) -> Color {
    LorvexDesign.Palette.eventTint(event.color)
  }

  /// The block's VoiceOver label: title, times and place, followed by the
  /// day when `namingDayOf` is given (``MobileCalendarBlockLabel``).
  private func blockAccessibilityLabel(
    _ block: CalendarGridTimedBlock, namingDayOf day: CalendarGridDay?
  ) -> String {
    var parts = [block.event.title]
    if let clockRange = block.event.offsetClockRangeLabel() {
      parts.append(clockRange)
    } else if let start = block.event.startTime {
      parts.append(
        String(
          format: String(
            localized: "calendar.block.from.a11y", defaultValue: "from %@", table: "Localizable",
            bundle: MobileL10n.bundle), lorvexClockTimeLabel(start)))
      if let end = block.event.endTime {
        parts.append(
          String(
            format: String(
              localized: "calendar.block.to.a11y", defaultValue: "to %@", table: "Localizable",
              bundle: MobileL10n.bundle), lorvexClockTimeLabel(end)))
      }
    }
    if let location = block.event.location, !location.isEmpty {
      parts.append(
        String(
          format: String(
            localized: "calendar.block.at.a11y", defaultValue: "at %@", table: "Localizable",
            bundle: MobileL10n.bundle), location))
    }
    return MobileCalendarBlockLabel.appendingDay(
      parts.joined(separator: " "), of: day?.date, calendar: calendar)
  }
}
