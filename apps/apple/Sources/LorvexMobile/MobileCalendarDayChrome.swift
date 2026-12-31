import LorvexCore
import SwiftUI
#if os(iOS)
  import UIKit
#endif

@MainActor
/// Multi-day pages name the date on one line above each schedule. Week
/// columns keep compact, tappable day numbers. The strip over a multi-day
/// page already circles its anchor, so those schedules only tint today.
struct MobileCalendarColumnHeaders: View {
  let columns: [CalendarGridDay]
  let calendar: Calendar
  let todayKey: String
  let gutterWidth: CGFloat
  var circlesToday = true
  var chosenDay: Date? = nil
  var onOpenDay: ((Date) -> Void)? = nil
  @Environment(\.verticalSizeClass) private var verticalSizeClass

  var body: some View {
    HStack(spacing: 0) {
      // Gutter spacer to align day columns with the time axis. `Color.clear` is
      // greedy in any unconstrained axis, so pin a height — otherwise it stretches
      // the header to fill and centers the labels in a tall floating band.
      Color.clear.frame(width: gutterWidth, height: 1)
      ForEach(columns) { day in
        let spokenDay = MobileCalendarDayName.spoken(
          day.date, isToday: day.dayKey == todayKey, calendar: calendar)
        if let onOpenDay {
          Button {
            onOpenDay(day.date)
          } label: {
            label(for: day)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(spokenDay)
          .accessibilityAddTraits(isChosen(day) ? [.isButton, .isSelected] : .isButton)
        } else {
          // The weekday and the date are one stop that names the day, so a
          // swipe reads the columns left to right rather than every weekday
          // and then every date.
          label(for: day)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenDay)
            .accessibilityAddTraits(.isHeader)
        }
      }
    }
    .padding(.vertical, LorvexDesign.Spacing.xs)
    .fixedSize(horizontal: false, vertical: true)
  }

  private func isChosen(_ day: CalendarGridDay) -> Bool {
    chosenDay.map { calendar.isDate($0, inSameDayAs: day.date) } ?? false
  }

  @ViewBuilder
  private func label(for day: CalendarGridDay) -> some View {
    if columns.count <= 3 {
      let isToday = day.dayKey == todayKey
      ViewThatFits(in: .horizontal) {
        columnDate(day.date, template: "EEEEMMMd").fixedSize()
        columnDate(day.date, template: "MMMEd").fixedSize()
        columnDate(day.date, template: "MMMd")
      }
      .font(LorvexDesign.Typography.secondaryText.weight(.semibold))
      .foregroundStyle(isToday ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
      .padding(.horizontal, LorvexDesign.Spacing.s)
      .padding(.vertical, LorvexDesign.Spacing.xs)
      .frame(maxWidth: .infinity, alignment: .leading)
    } else {
      weekLabel(for: day)
    }
  }

  private func columnDate(_ date: Date, template: String) -> Text {
    Text(
      verbatim: LorvexDateFormatters.string(
        date, template: template, timeZone: calendar.timeZone, position: .leading))
  }

  private func weekLabel(for day: CalendarGridDay) -> some View {
    let selected = isChosen(day)
    let todayCircled = circlesToday && (chosenDay == nil || selected)
    let isToday = day.dayKey == todayKey
    let sidewaysPhone = verticalSizeClass == .compact
    let circle: CGFloat = sidewaysPhone ? 24 : 28
    let weekday = Text(LorvexDateFormatters.string(day.date, template: "EEE", timeZone: calendar.timeZone))
      .font(LorvexDesign.Typography.tertiaryText)
      .foregroundStyle(isToday ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
    let number = MobileCalendarDayNumber(
      date: day.date, calendar: calendar, size: circle, isToday: isToday,
      circled: selected || (isToday && todayCircled), emphasized: true)
    return Group {
      if sidewaysPhone {
        HStack(spacing: LorvexDesign.Spacing.xs) {
          weekday
          number
        }
      } else {
        VStack(spacing: LorvexDesign.Spacing.xxs) {
          weekday
          number
        }
      }
    }
    .frame(maxWidth: .infinity)
    .contentShape(Rectangle())
  }
}

@MainActor
struct MobileCalendarAllDayStrip: View {
  let columns: [CalendarGridDay]
  let logicalDay: String
  let gutterWidth: CGFloat
  var pageWidth: CGFloat = 0
  /// Narrow columns: pills carry their title alone, in the compact block face.
  var isCompact = false
  let eventColor: (CalendarTimelineEvent) -> Color
  let onTapEvent: (CalendarTimelineEvent) -> Void
  /// Deletes an all-day event from its pill's context menu, asking first.
  let deletion: MobileCalendarEventDeletion
  var onOpenWeekItems: ((MobileCalendarWeekItems) -> Void)? = nil
  let onTapTask: (LorvexTask) -> Void
  let onToggleTask: (LorvexTask) -> Void
  let onDropTask: (LorvexTaskRef, Date) -> Void
  @Environment(\.calendar) private var calendar
  @Environment(\.locale) private var locale
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  /// ``LorvexDesign/CalendarMetrics/allDayStripMaxHeight``, scaled with the
  /// pills' text.
  @ScaledMetric(relativeTo: .caption) private var baseMaxHeight: CGFloat =
    LorvexDesign.CalendarMetrics.allDayStripMaxHeight
  /// Whether the strip has rows below the visible ones, which fades the last
  /// visible rows. It starts false: a strip that fits has nothing below, and one
  /// that overflows reports it as soon as it is laid out.
  @State private var hasRowsBelow = false
  /// The day whose column a dragged task is over, which draws a wash behind it.
  @State private var dropTargetedDay: Date?
  /// A column's least height, a one-line pill's: a day with nothing in it
  /// stays a drop target the size of its cell.
  @ScaledMetric(relativeTo: .caption) private var cellMinHeight: CGFloat = 18

  /// Whether any of `columns` has an all-day event or a task without a time.
  static func hasContent(_ columns: [CalendarGridDay]) -> Bool {
    columns.contains { !$0.allDayEvents.isEmpty || !$0.scheduledTasks.isEmpty }
  }

  /// The strip takes the height its rows need up to a limit, then scrolls
  /// within it, so the hours below keep their room however many tasks the day
  /// has, and an empty or one-row strip leaves them all the rest. While rows
  /// lie below the visible ones, the last rows fade, so a cut row reads as
  /// "more below" rather than as the end.
  ///
  /// The rows are built once, inside the one scroll view the layout sizes. A
  /// `ViewThatFits` that swapped the bare rows for a scroll view would build
  /// them in two candidates, and a `ForEach` inside a candidate SwiftUI has not
  /// chosen can be run off the main thread, where its main-actor closure traps.
  var body: some View {
    let hasContent = Self.hasContent(columns)
    let spanRows = pageWidth > gutterWidth && columns.count > 1 ? CalendarAllDaySpans.rows(in: columns) : []
    // Two wrapping bars can leave half a task button under the fade.
    // Allow two more lines only when they are needed in a narrow week.
    let narrowWeek = isCompact && columns.count == 7 && horizontalSizeClass != .regular
    let allowance = narrowWeek && spanRows.count > 1 ? 2 * cellMinHeight : 0
    MobileScrollCapLayout(maxHeight: baseMaxHeight * (horizontalSizeClass == .regular ? 2 : 1) + allowance) {
      ScrollView(.vertical) { rows(hasContent: hasContent, spanRows: spanRows) }
        .scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: Bool.self) { scroll in
          scroll.contentOffset.y + scroll.containerSize.height < scroll.contentSize.height - 1
        } action: { _, hasMore in
          hasRowsBelow = hasMore
        }
        .mask {
          VStack(spacing: 0) {
            Color.black
            LinearGradient(
              colors: [.black, hasRowsBelow ? .clear : .black], startPoint: .top,
              endPoint: .bottom
            )
            .frame(height: 16)
          }
        }
    }
  }

  /// The strip's row label as the display locale words it.
  static var label: String {
    String(
      localized: "calendar.all_day_strip", defaultValue: "all-day", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  private func rows(hasContent: Bool, spanRows: [[CalendarAllDaySpans.Span]]) -> some View {
    let spansByColumn = spanRows.joined().reduce(into: [Int: Set<String>]()) { result, span in
      for column in span.columns {
        result[column, default: []].insert(span.event.id)
      }
    }
    return HStack(alignment: .top, spacing: 0) {
      Text(Self.label)
        .font(LorvexDesign.Typography.tertiaryText).foregroundStyle(.secondary)
        .multilineTextAlignment(.trailing)
        .frame(width: gutterWidth - MobileCalendarHourGutter.labelInset, alignment: .trailing)
        .frame(width: gutterWidth)
        .mobileCalendarPageReachability()
      VStack(spacing: LorvexDesign.Spacing.xxs) {
        ForEach(spanRows.indices, id: \.self) { index in
          spanRow(spanRows[index])
        }
        HStack(alignment: .top, spacing: 0) {
          ForEach(Array(columns.enumerated()), id: \.element.id) { index, day in
            dayCell(day, spannedIDs: spansByColumn[index, default: []])
          }
        }
      }
    }
    .padding(.vertical, hasContent ? LorvexDesign.Spacing.xs : LorvexDesign.Spacing.xxs)
    .frame(minHeight: 24)
  }

  private func spanRow(_ spans: [CalendarAllDaySpans.Span]) -> some View {
    let dayWidth = (pageWidth - gutterWidth) / CGFloat(columns.count)
    return HStack(spacing: 0) {
      ForEach(Array(spans.enumerated()), id: \.element.id) { index, span in
        let previousEnd = index == 0 ? 0 : spans[index - 1].columns.upperBound
        Color.clear
          .frame(width: CGFloat(span.columns.lowerBound - previousEnd) * dayWidth, height: 1)
          .accessibilityHidden(true)
        let first = columns[span.columns.lowerBound]
        let last = columns[span.columns.upperBound - 1]
        eventPill(span.event, on: first, through: last)
          .mobileCalendarPageReachability()
          .padding(.horizontal, LorvexDesign.Spacing.xxs)
          .frame(width: CGFloat(span.columns.count) * dayWidth)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func dayCell(_ day: CalendarGridDay, spannedIDs: Set<String>) -> some View {
    let dayEvents = day.allDayEvents.filter { !spannedIDs.contains($0.id) }
    let isFree = dayEvents.isEmpty && day.scheduledTasks.isEmpty
    let namingDay = columns.count > 1 ? day : nil
    return VStack(spacing: LorvexDesign.Spacing.xxs) {
      let narrowWeek = isCompact && columns.count == 7
      let groupEvents = narrowWeek && dayEvents.count > 1 && onOpenWeekItems != nil
      if !groupEvents {
        ForEach(dayEvents) { event in
          eventPill(event, on: day)
        }
      }
      if narrowWeek, groupEvents || day.scheduledTasks.count > 1, let onOpenWeekItems {
        MobileCalendarWeekItemButton(
          day: day, events: groupEvents ? dayEvents : [], calendar: calendar, open: onOpenWeekItems)
      } else {
        LazyVStack(spacing: LorvexDesign.Spacing.xxs) {
          ForEach(day.scheduledTasks) { task in
            allDayTaskPill(task, namingDayOf: namingDay)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, minHeight: cellMinHeight, alignment: .topLeading)
    .padding(.horizontal, LorvexDesign.Spacing.xxs)
    .contentShape(Rectangle())
    .background {
      if dropTargetedDay == day.date {
        RoundedRectangle(cornerRadius: LorvexDesign.Radius.s)
          .fill(LorvexDesign.Palette.accent.opacity(0.14))
      }
    }
    .dropDestination(for: LorvexTaskRef.self) { refs, _ in
      guard !refs.isEmpty else { return false }
      for ref in refs {
        onDropTask(ref, day.date)
      }
      return true
    } isTargeted: { targeted in
      dropTargetedDay = targeted ? day.date : (dropTargetedDay == day.date ? nil : dropTargetedDay)
    }
    // An empty column remains a drop target without a nameless VoiceOver stop.
    .mobileCalendarPageReachability(hidden: isFree)
  }

  private func eventPill(_ event: CalendarTimelineEvent, on day: CalendarGridDay, through last: CalendarGridDay? = nil)
    -> some View
  {
    allDayPill(
      title: event.title, time: isCompact ? nil : event.pillTimeLabel(on: day.dayKey),
      color: eventColor(event), compact: isCompact
    )
    .onTapGesture { onTapEvent(event) }
    .contextMenu {
      if event.editable {
        Button {
          onTapEvent(event)
        } label: {
          Label(
            String(localized: "common.edit", defaultValue: "Edit", table: "Localizable", bundle: MobileL10n.bundle),
            systemImage: "pencil")
        }
        Button(role: .destructive) {
          deletion.request(event, on: day.dayKey)
        } label: {
          Label(
            String(localized: "common.delete", defaultValue: "Delete", table: "Localizable", bundle: MobileL10n.bundle),
            systemImage: "trash")
        }
      }
    }
    .mobileCalendarEventDeletion(of: event, on: day.dayKey, deletion)
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isButton)
    .accessibilityLabel(allDayEventAccessibilityLabel(event, on: day, through: last))
    .accessibilityAction { onTapEvent(event) }
  }

  /// A task in the all-day strip speaks the timed blocks' task vocabulary,
  /// never an event pill's fill and rail: a leading ring that completes it,
  /// on the plain card tasks wear on a calendar. A finished task stays, struck
  /// through and faded, as the day's record. A task past its due day ends with the
  /// overdue flag Today's rows use, since the ring's tint already speaks for
  /// priority. The pill opens the task. A compact pill (`isCompact`) keeps
  /// only its title, in the overdue color when the task is overdue; its
  /// context menu still completes it.
  private func allDayTaskPill(_ task: LorvexTask, namingDayOf day: CalendarGridDay?) -> some View {
    let isDone = task.status == .completed
    let isOverdue = LorvexTaskSections.isOverdue(task, logicalDay: logicalDay)
    let toggleLabel = MobileTaskActionCopy.completionToggle(isDone: isDone)
    return HStack(spacing: LorvexDesign.Spacing.xxs) {
      if !isCompact {
        MobileCalendarTaskRing(task: task, font: LorvexDesign.Typography.tertiaryText, width: 18) {
          onToggleTask(task)
        }
      }
      Text(userContent: task.title)
        .font(isCompact ? LorvexDesign.CalendarMetrics.compactBlockText : LorvexDesign.Typography.tertiaryText)
        .lineLimit(isCompact && columns.count == 7 ? 2 : 1)
        .strikethrough(isDone)
        .foregroundStyle(
          isOverdue && isCompact
            ? AnyShapeStyle(LorvexDesign.Palette.textTint(LorvexDesign.Palette.overdue))
            : isDone ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)
        )
        .frame(maxWidth: .infinity, alignment: .leading)
      if isOverdue, !isCompact {
        Image(systemName: "flag.fill")
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(LorvexDesign.Palette.overdue)
      }
    }
    .padding(.leading, isCompact ? LorvexDesign.Spacing.xs : LorvexDesign.Spacing.xxs)
    .padding(.trailing, isCompact ? LorvexDesign.Spacing.xxs : LorvexDesign.Spacing.sm)
    .padding(.vertical, LorvexDesign.Spacing.xxs)
    .frame(maxWidth: .infinity, alignment: .leading)
    .lorvexCalendarTaskSurface(isDone: isDone, cornerRadius: LorvexDesign.Radius.s)
    .contentShape(Rectangle())
    .onTapGesture { onTapTask(task) }
    .contextMenu {
      Button {
        onTapTask(task)
      } label: {
        Label(MobileCalendarTaskCopy.open, systemImage: "arrow.up.forward.square")
      }
      Button {
        onToggleTask(task)
      } label: {
        Label(toggleLabel, systemImage: MobileCalendarTaskCopy.toggleSystemImage(isDone: isDone))
      }
    }
    // One VoiceOver element per pill, as on a timed block: the default action
    // opens the task and the ring's completion is a named action.
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isButton)
    .accessibilityLabel(
      MobileCalendarBlockLabel.appendingDay(
        String(
          format: String(
            localized: "calendar.scheduled_task.a11y", defaultValue: "Scheduled task %@",
            table: "Localizable", bundle: MobileL10n.bundle),
          task.title),
        of: day?.date, calendar: calendar)
    )
    .accessibilityValue(
      isOverdue
        ? String(
          localized: "calendar.task.overdue", defaultValue: "Overdue", table: "Localizable", bundle: MobileL10n.bundle)
        : ""
    )
    .accessibilityAction { onTapTask(task) }
    .accessibilityAction(named: Text(toggleLabel)) { onToggleTask(task) }
    .accessibilityIdentifier("mobileCalendar.allDayTask")
  }

  /// An event's pill in the all-day strip: the title, followed by `time`
  /// where the width allows (``LorvexCalendarStripLabel``).
  private func allDayPill(title: String, time: String?, color: Color, compact: Bool) -> some View {
    Group {
      if compact && columns.count == 7 {
        // The all-day strip can grow vertically. Use the next line before
        // losing the end of an event name, including a multi-day span.
        Text(userContent: title)
          .font(LorvexDesign.CalendarMetrics.compactBlockText)
          .lineLimit(2)
          .fixedSize(horizontal: false, vertical: true)
      } else {
        LorvexCalendarStripLabel(title: title, time: time)
          .font(compact ? LorvexDesign.CalendarMetrics.compactBlockText : LorvexDesign.Typography.tertiaryText)
      }
    }
    .padding(.horizontal, compact ? LorvexDesign.Spacing.xs : LorvexDesign.Spacing.sm)
    .padding(.vertical, LorvexDesign.Spacing.xxs)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(color.opacity(0.18), in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
    .overlay(alignment: .leading) {
      Rectangle().fill(color).frame(width: 2).clipShape(
        RoundedRectangle(cornerRadius: LorvexDesign.Radius.s))
    }
  }

  /// An all-day event reads as one ("All day event Offsite"); a timed event of
  /// a day or more, which the strip also holds, reads with its span.
  private func allDayEventAccessibilityLabel(
    _ event: CalendarTimelineEvent, on day: CalendarGridDay, through last: CalendarGridDay?
  ) -> String {
    let label =
      event.allDay
      ? String(
        format: String(
          localized: "calendar.all_day_event.a11y", defaultValue: "All day event %@",
          table: "Localizable", bundle: MobileL10n.bundle),
        event.title)
      : calendarEventAccessibilityLabel(event)
    if let last {
      let formatter = DateIntervalFormatter()
      formatter.calendar = calendar
      formatter.locale = locale
      formatter.timeZone = calendar.timeZone
      formatter.dateStyle = .medium
      formatter.timeStyle = .none
      let start = PlannedDayBridge.displayDate(forLogicalDay: event.startDate, timeZone: calendar.timeZone) ?? day.date
      let end =
        PlannedDayBridge.displayDate(forLogicalDay: event.lastOccupiedDay, timeZone: calendar.timeZone) ?? last.date
      return [label, formatter.string(from: start, to: end)].joined(separator: ", ")
    }
    return MobileCalendarBlockLabel.appendingDay(label, of: columns.count > 1 ? day.date : nil, calendar: calendar)
  }
}

@MainActor
struct MobileCalendarHourGutter: View {
  /// How much narrower than the gutter a label's frame is. The frame is centred
  /// in the gutter, so a label ends half of this short of the first day column.
  static let labelInset: CGFloat = 6

  /// The gutter's width at the default text size: the widest of `calendar`'s
  /// hour labels and of the all-day label's words on one line in the footnote
  /// font, plus the inset, and never narrower than 52pt, which fits English
  /// labels ("11 PM", "all-day"). The 12-hour labels of Chinese and Korean
  /// ("上午10時", "오전 10시") need more, as does a long all-day word
  /// ("ganztägig"), which the label's wrapping cannot break. Callers scale it
  /// with the footnote style, as the labels scale.
  static func baseWidth(calendar: Calendar) -> CGFloat {
    #if os(iOS)
      let labels =
        LorvexDateFormatters.hourLabels(timeZone: calendar.timeZone)
        + MobileCalendarAllDayStrip.label.split(whereSeparator: \.isWhitespace).map(String.init)
      let key = labels.joined(separator: "\u{1F}")
      if let cached = baseWidths[key] { return cached }
      let font = UIFont.preferredFont(
        forTextStyle: .footnote, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large))
      let widest = labels.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
      let width = max(52, (widest + labelInset + 2).rounded(.up))
      baseWidths[key] = width
      return width
    #else
      return 52
    #endif
  }

  private static var baseWidths: [String: CGFloat] = [:]

  let calendar: Calendar
  let gutterWidth: CGFloat
  let clock: LorvexProductDayClock?
  let hourHeight: CGFloat
  let anchorHour: Int

  var body: some View {
    LorvexCalendarHourScale(
      labels: LorvexDateFormatters.hourLabels(timeZone: calendar.timeZone),
      width: gutterWidth, inset: Self.labelInset, hourHeight: hourHeight,
      clock: clock, anchorHour: anchorHour)
  }
}
