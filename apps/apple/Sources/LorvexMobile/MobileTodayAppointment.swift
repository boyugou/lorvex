import LorvexCore
import SwiftUI

/// Picks from the displayed agenda, whose clock marker already accounts for
/// projected instants in a repeated hour and for overnight occurrences.
struct MobileTodayAppointment: Equatable {
  enum Phase { case now, next, allDay }

  let event: CalendarTimelineEvent
  let phase: Phase

  static func firstGlance(in rows: [LorvexTodayTimelineItem]) -> Self? {
    var current: Self?
    var continuing: Self?
    var daylong: Self?
    var reachedClock = false
    for row in rows {
      if case .now = row.kind {
        if let active = current ?? continuing { return active }
        reachedClock = true
        continue
      }
      guard case .event(let event) = row.kind, event.occurrenceState != .cancelled,
        event.allDay || event.takesTime, !row.isPast
      else { continue }
      if row.startMinutes != nil {
        if reachedClock { return Self(event: event, phase: .next) }
        // With overlapping meetings the most recently started one leads.
        current = Self(event: event, phase: .now)
      } else if !event.allDay, row.eventPart == .middleDay, continuing == nil {
        // A timed event spanning this whole day has no clock row. A meeting
        // that starts later today takes precedence only once it is under way.
        continuing = Self(event: event, phase: .now)
      } else if event.allDay, daylong == nil {
        daylong = Self(event: event, phase: .allDay)
      }
    }
    // An agenda containing only untimed rows has no clock marker.
    return continuing ?? daylong
  }

  var label: String {
    switch phase {
    case .now:
      String(
        localized: "today.schedule.row_now.a11y", defaultValue: "Now",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .next:
      String(
        localized: "today.appointment.up_next", defaultValue: "Up next",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .allDay:
      String(
        localized: "calendar.all_day_short", defaultValue: "All day",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
  }

  /// The time until an event starts, in hours and minutes: "In 45 min", "In 2
  /// hr 40 min". `style` `.spoken` spells the units out for VoiceOver.
  static func countdown(
    minutesAway: Int, style: LorvexDurationFormat.Style = .compact,
    locale: Locale = LorvexClockFormat.displayLocale
  ) -> String {
    let duration = LorvexDurationFormat.minutes(minutesAway, style: style, locale: locale)
    return String(
      localized: "today.appointment.in_duration", defaultValue: "In \(duration)",
      table: "Localizable", bundle: MobileL10n.bundle)
  }
}

struct MobileTodayAppointmentRow: View {
  let appointment: MobileTodayAppointment
  let day: String
  var minutesAway: Int?
  let open: (CalendarTimelineEvent) -> Void

  var body: some View {
    let event = appointment.event
    MobileTodayAgendaLink(
      title: event.title,
      time: event.listTimeLabel(on: day, range: MobileTodayCalmCopy.timeRange) ?? event.timedSpanLabel,
      phase: appointment.label, minutesAway: minutesAway, eventTint: LorvexDesign.Palette.eventTint(event.color),
      isCurrent: appointment.phase == .now
    ) { open(event) }
    .accessibilityIdentifier("today.appointment")
  }
}

/// A single destination below the current task. The appointment and task
/// share a clock and a tap target, with different marks for the two kinds.
struct MobileTodayAgendaLink: View {
  let title: String
  let time: String?
  let phase: String
  let minutesAway: Int?
  let eventTint: Color?
  var isCurrent = false
  let open: () -> Void

  private var timeInk: Color {
    isCurrent ? LorvexDesign.Palette.textTint(LorvexDesign.Palette.accent) : LorvexDesign.Palette.taskMetadata
  }

  private var surface: Color {
    guard minutesAway == nil else { return .clear }
    let card = LorvexDesign.Palette.card
    return isCurrent ? card.mix(with: LorvexDesign.Palette.accent, by: 0.12) : card
  }

  private var timingLabel: String {
    guard let minutesAway else { return phase }
    return MobileTodayAppointment.countdown(minutesAway: minutesAway)
  }

  private var timing: some View {
    Text(verbatim: timingLabel)
      .fontWeight(isCurrent ? .semibold : .medium)
      .accessibilityLabel(
        minutesAway.map { MobileTodayAppointment.countdown(minutesAway: $0, style: .spoken) }
          ?? timingLabel)
  }

  @ViewBuilder private var destination: some View {
    timing
      .font(LorvexDesign.Typography.secondaryText)
      .foregroundStyle(timeInk)
    Text(verbatim: title)
      .font(LorvexDesign.Typography.primaryEmphasis)
  }

  private func clock(_ time: String) -> some View {
    Text(verbatim: time)
      .monospacedDigit()
      .font(LorvexDesign.Typography.secondaryText)
      .foregroundStyle(timeInk)
  }

  var body: some View {
    Button(action: open) {
      HStack(spacing: LorvexDesign.Spacing.m) {
        if let eventTint {
          Capsule()
            .fill(eventTint)
            .frame(width: 3)
            .accessibilityHidden(true)
        } else {
          Image(systemName: "checklist")
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
            destination.fixedSize()
            Spacer(minLength: 0)
            if let time { clock(time).fixedSize() }
          }
          HStack(spacing: LorvexDesign.Spacing.m) {
            VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) { destination }.fixedSize()
            Spacer(minLength: 0)
            if let time { clock(time).fixedSize() }
          }
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
            destination
            if let time { clock(time) }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .multilineTextAlignment(.leading)
        Image(systemName: "chevron.forward")
          .font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
          .accessibilityHidden(true)
      }
      .fixedSize(horizontal: false, vertical: true)
      .padding(minutesAway == nil ? LorvexDesign.Spacing.m : 0)
      .frame(minHeight: 44)
      .background(
        surface,
        in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
  }
}
