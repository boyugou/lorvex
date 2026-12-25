import LorvexCore
import SwiftUI

/// An event under a day of the agenda: a bar in its calendar's color, its
/// title, and its time and place, with a repeat mark when it repeats. The
/// title and the time each keep to two lines, and show whole at the
/// accessibility text sizes. An event the clock has cleared steps back
/// without losing legibility: its bar fades and its title takes the
/// secondary style, as a past row of the Today schedule does.
struct MobileCalendarAgendaRow: View {
  let event: CalendarTimelineEvent
  /// The row's day as `yyyy-MM-dd`, to read the part of the event it holds.
  let dayKey: String
  var isPast = false
  var searchQuery = ""
  var showsFullTitle = false
  var clock: MobileAgendaClock? = nil
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    HStack(alignment: .top, spacing: LorvexDesign.Spacing.m) {
      // As wide as a task row's completion circle, so event and task titles
      // share one leading edge.
      Capsule()
        .fill(LorvexDesign.Palette.eventTint(event.color))
        .frame(width: 3, height: 18)
        .opacity(isPast ? LorvexDesign.Palette.pastMarkOpacity : 1)
        .mobileTaskCircleFrame(alignsWithTitle: false)
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        Text(userContent: event.title, matching: searchQuery)
          .font(.body)
          .foregroundStyle(isPast ? AnyShapeStyle(Color.primary.opacity(0.7)) : AnyShapeStyle(.primary))
          .lineLimit(showsFullTitle || dynamicTypeSize.isAccessibilitySize ? nil : 2)
        Group {
          if clock == nil {
            subtitle
          } else if let location = event.location, !location.isEmpty {
            Text(userContent: location, matching: searchQuery)
          }
        }
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(Color.primary.opacity(0.72))
        .lineLimitUnlessAccessibilitySize(2)
        if let match = event.searchExcerpt(for: searchQuery) {
          LorvexSearchExcerptLine(match: match)
        }
      }

      Spacer(minLength: LorvexDesign.Spacing.s)

      if !event.combinedEventCopies.isEmpty { CalendarCombinedEventMark() }

      if event.isRecurring || event.supportsScopedMutation {
        Image(systemName: "repeat")
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
          .accessibilityLabel(
            String(
              localized: "calendar.repeating_event.a11y", defaultValue: "Repeating event",
              table: "Localizable", bundle: MobileL10n.bundle))
      }
      if let clock {
        clock
          .foregroundStyle(isPast ? AnyShapeStyle(Color.primary.opacity(0.7)) : AnyShapeStyle(.primary))
          .accessibilityLabel(timeLabel)
      }
    }
    .padding(.vertical, LorvexDesign.Spacing.s)
    // The whole row is the button's tap area: a plain button takes touches only
    // on its label's drawn content and a short way around it, so the empty
    // middle and right of a row with a short title were dead.
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("mobileCalendar.agendaRow.\(event.id)")
  }

  /// The time, then the place, joined by a dot. The time stays whole except
  /// after a span's dash; a long place wraps between its words.
  private var subtitle: Text {
    let time = lorvexUnbreakable(timeLabel)
    guard let location = event.location, !location.isEmpty else { return Text(time) }
    guard !searchQuery.isEmpty else { return Text(lorvexDotJoined([time, location])) }
    // A number matching the clock is not a match in the event.
    return Text(
      userContent: AttributedString(lorvexDotJoined([time, ""]))
        + location.highlightingSearchTerms(searchQuery))
  }

  /// The event's time on the row's day, on the user's 12- or 24-hour clock:
  /// a span when it has an end ("9:00 – 9:30 AM", naming the day period once),
  /// the way the task rows beside it read theirs, and for one day of an event
  /// that runs past midnight its start on the first day and "Until 1:30 AM" on
  /// the last; "all day" for an all-day event or a day a longer event fills,
  /// and "time unset" for a timed event without a clock time.
  private var timeLabel: String {
    if !event.allDay, event.startTime == nil {
      return String(
        localized: "calendar.time_unset", defaultValue: "time unset", table: "Localizable",
        bundle: MobileL10n.bundle)
    }
    return event.listTimeLabel(on: dayKey, range: MobileTodayCalmCopy.timeRange(start:end:))
      ?? String(
        localized: "calendar.all_day", defaultValue: "all day", table: "Localizable",
        bundle: MobileL10n.bundle)
  }
}

/// A task under a day of the agenda, as in every task list: its completion
/// circle, its title and its facts, without the day the section names. The
/// circle completes the task and the rest of the row opens it; the row swipes
/// and long-presses with the shared task actions, without Start while the task
/// is blocked, and drags onto a calendar day to plan the task there.
struct MobileCalendarAgendaTaskRow: View {
  let task: LorvexTask
  /// The row's day as `yyyy-MM-dd`.
  let dayKey: String
  let isMutating: Bool
  /// The task waits on an unfinished task: the facts say so and the row's
  /// actions offer no Start.
  var isBlocked = false
  var clock: MobileAgendaClock? = nil
  let actions: MobileTaskRowActions
  let open: () -> Void

  var body: some View {
    HStack(alignment: .top, spacing: LorvexDesign.Spacing.m) {
      MobileTaskCompletionCircle(task: task, isMutating: isMutating, complete: actions.complete)

      MobileCalendarTaskButton(task: task, isBlocked: isBlocked, dayKey: dayKey, clock: clock, open: open)
        .accessibilityIdentifier("mobileCalendar.agendaTaskRow.\(task.id)")
    }
    .padding(.vertical, LorvexDesign.Spacing.xs)
    // Dropped on a day of the calendar beside or above the agenda, the task
    // is planned on that day.
    .draggable(LorvexTaskRef(id: task.id, title: task.title))
    .lorvexRowHoverEffect()
    .taskRowActions(
      task: task, actions: actions, isMutating: isMutating, isBatchSelecting: false,
      isHeldUp: isBlocked)
  }
}

/// A calendar list's task beside its circle, which opens the task's page. A
/// button takes touches on its label alone, so a title without facts reaches
/// past its line to a full target and gives the space back.
struct MobileCalendarTaskButton: View {
  let task: LorvexTask
  let isBlocked: Bool
  /// The day the list names, as `yyyy-MM-dd`.
  let dayKey: String
  var clock: MobileAgendaClock? = nil
  let open: () -> Void
  @Environment(\.lorvexProductTimeZone) private var productTimeZone

  var body: some View {
    let content = MobileTaskRowContent(
      task: task, isBlocked: isBlocked, showsLeadingCircle: false, timeZone: productTimeZone, rowDay: dayKey,
      planInSeparateColumn: clock != nil)
    Button(action: open) {
      HStack(alignment: .top, spacing: LorvexDesign.Spacing.m) {
        content
        if let clock {
          clock.padding(.top, LorvexDesign.Spacing.xs)
        }
      }
      .padding(.vertical, LorvexDesign.Spacing.s)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .padding(.vertical, -LorvexDesign.Spacing.s)
    .accessibilityLabel(content.spokenLabel)
  }
}

/// In mixed agendas keep starts aligned across task and event rows. A span
/// needing a day or UTC offset keeps its full wording beneath the title.
struct MobileAgendaClock: View {
  let start: Int
  let end: Int?

  init?(event: CalendarTimelineEvent, day: String) {
    guard event.dayPart(on: day) == .whole, !event.needsClockOffsets,
      let span = event.clockSpan(on: day)
    else { return nil }
    start = span.start
    end = span.end
  }

  init?(task: LorvexTask, day: String) {
    guard !task.status.isResolved, let span = task.time(on: day) else { return nil }
    start = span.lowerBound
    end = span.upperBound
  }

  var body: some View {
    VStack(alignment: .trailing, spacing: LorvexDesign.Spacing.xxs) {
      Text(lorvexClockTimeLabel(minutes: start))
        .font(.subheadline.weight(.medium))
      if let end {
        Text(lorvexClockTimeLabel(minutes: end))
          .font(.footnote)
          .foregroundStyle(Color.primary.opacity(0.68))
      }
    }
    .monospacedDigit()
    .fixedSize()
    .accessibilityElement(children: .ignore)
  }
}
