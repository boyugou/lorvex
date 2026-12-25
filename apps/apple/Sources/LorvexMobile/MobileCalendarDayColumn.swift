import LorvexCore
import SwiftUI

/// One page of the iPhone calendar: an all-day strip plus a vertical
/// scrollable time axis rendering `dayCount` (1, 2, 3, or 7) day columns. Builds its
/// layout from the pure `CalendarGridModel` lane packer. A live red now-line
/// sits on today's column; the gutter labels the hours.
@MainActor
struct MobileCalendarDayColumn: View {
  let startDate: Date
  let dayCount: Int
  /// When false, the per-column day headers are suppressed (the week view renders
  /// them as a fixed header outside the pager instead, which keeps them pinned and
  /// avoids the `.page` TabView floating the column's content mid-screen).
  var showsHeaders: Bool = true
  /// Whether the headers draw today's date in a filled circle; false under
  /// the week strip, which circles the chosen day itself.
  var circlesTodayInHeaders = true
  var chosenDay: Date? = nil
  let events: [CalendarTimelineEvent]
  /// The window's tasks: a task with a time on a visible day is drawn on that
  /// day's time axis, any other in the all-day strip of its day.
  let tasks: [LorvexTask]
  let calendar: Calendar
  let productClock: LorvexProductDayClock
  /// When set, each day's header is a button that opens that day; week mode
  /// uses it to open a day in Day mode.
  var onOpenDay: ((Date) -> Void)? = nil
  let onTapEvent: (CalendarTimelineEvent) -> Void
  /// Deletes the events the column draws, asking first: each block and pill
  /// carries the question (``MobileCalendarEventDeletion``).
  let deletion: MobileCalendarEventDeletion
  var onOpenWeekItems: ((MobileCalendarWeekItems) -> Void)? = nil
  var onOpenOverlap: ((MobileCalendarWeekOverlap) -> Void)? = nil
  let onTapTask: (LorvexTask) -> Void
  let onDropTask: (LorvexTaskRef, Date) -> Void
  let onTapEmpty: (Date, Range<Int>) -> Void
  /// Drag-to-reschedule commit callback. Called with the event, the target
  /// day (one of the visible columns; same as the source day on 1-day or
  /// pure-vertical drags), and the new start-minute-of-day.
  /// `nil` to disable drag-to-move.
  let onReschedule: ((CalendarTimelineEvent, Date, Int) -> Void)?
  /// Completes a task on the grid, a timed block or an all-day pill, or
  /// reopens a done one. The block or pill itself opens the task through
  /// `onTapTask`.
  var onToggleTask: (LorvexTask) -> Void = { _ in }
  /// Whether the clock sits inside the block on today's column — the time
  /// Today shows as running — which draws it with a solid frame.
  var isRunningNow: (CalendarGridTaskBlock, CalendarGridDay) -> Bool = { _, _ in false }

  /// The width of the page the column fills, as the pager measures it. The
  /// all-day strip goes compact when the day columns it spans are narrow. It
  /// is 0 until the pager has measured, which keeps the strip full-size.
  var pageWidth: CGFloat = 0

  @Environment(\.verticalSizeClass) private var verticalSizeClass

  /// One quarter hour gets a footnote line with breathing room. A short
  /// landscape viewport keeps the denser clock. Hold the limit at the grid's
  /// largest type size so a few appointments don't fill an entire screen.
  var hourHeight: CGFloat {
    let base: CGFloat = verticalSizeClass == .compact ? 56 : 72
    return min(104, (base * max(1, gutterScale)).rounded())
  }

  var blockTitleFont: Font {
    dayCount == 1 ? LorvexDesign.Typography.secondaryText : LorvexDesign.Typography.tertiaryText
  }

  /// Omit padding when it would displace one of four caption lines.
  func compactTitleNeedsFullHeight(_ height: CGFloat) -> Bool {
    height <= 56 * gutterScale
  }

  /// Widens with the footnote style of the hour labels, so "10 AM" and the
  /// all-day label stay on one line at every size the grid draws.
  /// Scales the hour gutter with the footnote style, as its labels scale.
  @ScaledMetric(relativeTo: .footnote) private var gutterScale: CGFloat = 1
  /// Wide enough for the widest hour label on one line at any text size.
  private var gutterWidth: CGFloat { MobileCalendarHourGutter.baseWidth(calendar: calendar) * gutterScale }

  /// Tracks an in-flight drag on a block: the event being moved + its
  /// in-progress translation in points. Long-press latches the gesture
  /// before the user starts moving so it doesn't fight the parent
  /// `ScrollView`'s vertical pan or the day-pager's horizontal swipe.
  @State var dragState: DragState? = nil
  @State private var userHasScrolledTimeAxis = false
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.displayScale) private var displayScale

  /// Whether the page shows its all-day strip. A single day on a phone shows
  /// it only when the day has something in it, as Calendar does, so an empty
  /// band never sits over the hours. A multi-day page keeps it as the grid's
  /// row for undated items, and a wide layout keeps it as the place to drop
  /// a task dragged from beside the calendar.
  private func showsAllDayStrip(_ columns: [CalendarGridDay]) -> Bool {
    dayCount > 1 || horizontalSizeClass == .regular
      || MobileCalendarAllDayStrip.hasContent(columns)
  }

  /// Whether a day column is narrower than a full block layout needs — the
  /// seven-day week on a phone — so the all-day strip goes compact as the
  /// timed blocks do (``LorvexDesign/CalendarMetrics/compactLaneWidth``).
  /// `gutter` is the hour gutter's width.
  private func hasNarrowColumns(gutter: CGFloat) -> Bool {
    pageWidth > 0
      && (pageWidth - gutter) / CGFloat(dayCount) < LorvexDesign.CalendarMetrics.compactLaneWidth
  }

  struct DragState: Equatable {
    let eventID: String
    var translationX: CGFloat
    var translationY: CGFloat
  }

  private var days: [CalendarGridDay] {
    CalendarGridModel.buildDays(
      rangeStart: startDate,
      dayCount: dayCount,
      calendar: calendar,
      events: events,
      tasks: tasks,
      dayKeyFor: { Self.keyFormatter.string(from: $0) }
    )
  }

  private var totalHeight: CGFloat { hourHeight * 24 }

  var body: some View {
    let columns = days
    let anchorHour = CalendarGridModel.initialScrollAnchorHour(
      for: columns, todayKey: productClock.logicalDay, nowMinute: productClock.nowMinutes())
    let scrollSignature = scrollAnchorSignature(
      columns: columns, anchorHour: CalendarGridModel.initialScrollAnchorHour(for: columns))
    let gutter = gutterWidth
    let liveClock = columns.contains { $0.dayKey == productClock.logicalDay } ? productClock : nil
    VStack(spacing: 0) {
      if dayCount > 1 && showsHeaders {
        MobileCalendarColumnHeaders(
          columns: columns,
          calendar: calendar,
          todayKey: productClock.logicalDay,
          gutterWidth: gutter,
          circlesToday: circlesTodayInHeaders, chosenDay: chosenDay,
          onOpenDay: onOpenDay
        )
        .mobileCalendarPageReachability()
        Divider()
      }
      if showsAllDayStrip(columns) {
        MobileCalendarAllDayStrip(
          columns: columns,
          logicalDay: productClock.logicalDay,
          gutterWidth: gutter,
          pageWidth: pageWidth,
          isCompact: hasNarrowColumns(gutter: gutter),
          eventColor: eventColor,
          onTapEvent: onTapEvent,
          deletion: deletion,
          onOpenWeekItems: onOpenWeekItems,
          onTapTask: onTapTask,
          onToggleTask: onToggleTask,
          onDropTask: onDropTask
        )
        Divider()
      }
      ScrollViewReader { proxy in
        ScrollView {
          HStack(alignment: .top, spacing: 0) {
            // The hour labels are a picture of the time axis: every block
            // says its own time, and 24 extra stops would sit between them.
            MobileCalendarHourGutter(
              calendar: calendar,
              gutterWidth: gutter,
              clock: liveClock,
              hourHeight: hourHeight,
              anchorHour: anchorHour
            )
            .accessibilityHidden(true)
            ForEach(Array(columns.enumerated()), id: \.element.id) { index, day in
              timeColumn(day, dayIndex: index, allDays: columns)
                .overlay(alignment: .trailing) {
                  if index < columns.count - 1 {
                    Rectangle().fill(.separator).frame(width: 1 / displayScale).allowsHitTesting(false)
                  }
                }
            }
          }
          .frame(height: totalHeight)
        }
        // A scroll to the anchor hour stops this far below the divider.
        .contentMargins(.top, LorvexCalendarHourScale.topClearance(hourHeight: hourHeight), for: .scrollContent)
        .onScrollPhaseChange { _, phase in
          if phase == .interacting { userHasScrolledTimeAxis = true }
        }
        .onAppear { proxy.scrollTo(LorvexCalendarHourAnchor.hour(anchorHour), anchor: .top) }
        .onChange(of: startDate) { _, _ in userHasScrolledTimeAxis = false }
        .onChange(of: dayCount) { _, _ in userHasScrolledTimeAxis = false }
        .onChange(of: scrollSignature) { _, _ in
          if !userHasScrolledTimeAxis {
            lorvexAnimated(LorvexDesign.Motion.quick) {
              proxy.scrollTo(LorvexCalendarHourAnchor.hour(anchorHour), anchor: .top)
            }
          }
        }
      }
      .mobileCalendarPageReachability()
    }
  }

  // MARK: Time column

  private func timeColumn(
    _ day: CalendarGridDay, dayIndex: Int, allDays: [CalendarGridDay]
  ) -> some View {
    GeometryReader { geo in
      let width = geo.size.width
      let layout = MobileCalendarWeekLayout(
        day: day, dayCount: dayCount, width: width, canOpen: onOpenOverlap != nil)
      ZStack(alignment: .topLeading) {
        hourLines(tapping: day)
        if day.dayKey == productClock.logicalDay {
          // Under the blocks (their zIndex lifts them above it), which are
          // opaque, so the line runs through the free time and never across a
          // block's title. Scoped to the now-line only: the per-minute tick
          // rebuilds this thin overlay without re-running the lane-packer or
          // re-laying-out the day.
          TimelineView(.everyMinute) { context in
            if let minutes = productClock.nowMinutes(at: context.date) {
              nowLine(minutes: minutes)
            }
          }
          .allowsHitTesting(false)
        }
        if let onOpenOverlap {
          ForEach(layout.overlaps) { group in
            MobileCalendarWeekOverlapButton(
              group: group, calendar: calendar, width: width, hourHeight: hourHeight, open: onOpenOverlap)
          }
        }
        ForEach(layout.events) { block in
          eventBlock(
            block,
            day: day,
            dayIndex: dayIndex,
            allDays: allDays,
            columnWidth: width)
        }
        ForEach(layout.tasks) { block in
          taskBlock(block, day: day, columnWidth: width)
        }
        if day.dayKey == productClock.logicalDay {
          // The dot draws above the blocks, which sit at zIndex 1, so one that
          // spans the current time never covers it; the line itself runs under
          // them.
          TimelineView(.everyMinute) { context in
            if let minutes = productClock.nowMinutes(at: context.date) {
              nowDot(minutes: minutes)
            }
          }
          .allowsHitTesting(false)
          .zIndex(2)
        }
      }
      // One container per day, so the blocks' sort priorities order a day's
      // blocks among themselves and never across the columns of a week.
      .accessibilityElement(children: .contain)
    }
    .frame(maxWidth: .infinity)
  }

  /// The column's 24 hour lines, drawn as one shape, and the tap on an empty
  /// hour that starts a new event there. The lines are one shape and the tap
  /// one gesture, not a view and a gesture per hour: the pager builds a page
  /// ahead of the swipe that shows it, and a seven-day page would otherwise
  /// hold 168 of each. Not a `Canvas`: it draws the same lines but made the
  /// swipe that first shows its page measurably slower.
  private func hourLines(tapping day: CalendarGridDay) -> some View {
    MobileHourLinesShape(hourHeight: hourHeight, thickness: 1 / displayScale)
      .fill(.separator.opacity(0.5))
      .contentShape(Rectangle())
      .onTapGesture { point in
        onTapEmpty(day.date, CalendarGridMove.draftWindow(atY: point.y, hourHeight: hourHeight, day: day))
      }
      // Tap-an-empty-hour to create is a pointer/touch shortcut only. Exposing
      // 24 blank slots per day as VoiceOver create-actions would bury the real
      // content (event blocks, now-line) in noise; the toolbar ＋ ("New Event")
      // is the accessible create path.
      .accessibilityHidden(true)
  }

  /// The now line across the column, centered on the product time of day. Drawn
  /// under the blocks; its dot is ``nowDot(minutes:)``, drawn above them.
  private func nowLine(minutes: Int) -> some View {
    Rectangle().fill(LorvexDesign.Palette.nowIndicator).frame(height: 1.5)
      .offset(y: nowOffset(minutes) - 0.75)
      .accessibilityHidden(true)
  }

  /// The now dot, centered on the column's leading edge at the product time of day.
  /// Drawn above the blocks, so a block that spans the current time never
  /// covers it while the line itself runs beneath them.
  private func nowDot(minutes: Int) -> some View {
    Circle().fill(LorvexDesign.Palette.nowIndicator).frame(width: 7, height: 7)
      .offset(x: -3.5, y: nowOffset(minutes) - 3.5)
      .accessibilityHidden(true)
  }

  /// The distance from the column's midnight line to the product time of day.
  private func nowOffset(_ minutes: Int) -> CGFloat {
    return CGFloat(minutes) / 60 * hourHeight
  }

  // MARK: Helpers

  private func scrollAnchorSignature(columns: [CalendarGridDay], anchorHour: Int) -> String {
    let timedIDs = columns.flatMap { day in
      day.timedBlocks.map { "\($0.event.id):\($0.startMin):\($0.endMin)" }
        + day.taskBlocks.map(\.id)
    }
    return ([Self.keyFormatter.string(from: startDate), "\(dayCount)", "\(anchorHour)"] + timedIDs)
      .joined(separator: "|")
  }

  private static var keyFormatter: DateFormatter { LorvexDateFormatters.ymd }
}

/// The hairlines at the top of a day column's 24 hour rows, one rectangle of
/// `thickness` per hour across the shape's width.
private struct MobileHourLinesShape: Shape {
  let hourHeight: CGFloat
  let thickness: CGFloat

  func path(in rect: CGRect) -> Path {
    var lines = Path()
    for hour in 0..<24 {
      lines.addRect(
        CGRect(
          x: rect.minX, y: rect.minY + CGFloat(hour) * hourHeight, width: rect.width,
          height: thickness))
    }
    return lines
  }
}
