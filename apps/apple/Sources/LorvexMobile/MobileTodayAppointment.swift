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
      guard case .event(let event) = row.kind, event.occurrenceState != .cancelled, !row.isPast else { continue }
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
      String(localized: "today.schedule.row_now.a11y", defaultValue: "Now",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .next:
      String(localized: "today.appointment.up_next", defaultValue: "Up next",
        table: "Localizable", bundle: MobileL10n.bundle)
    case .allDay:
      String(localized: "calendar.all_day_short", defaultValue: "All day",
        table: "Localizable", bundle: MobileL10n.bundle)
    }
  }

  /// The time until an event starts, in hours and minutes: "In 45 min", "In 2
  /// hr 40 min". `style` `.spoken` spells the units out for VoiceOver.
  static func countdown(
    minutesAway: Int, style: LorvexDurationFormat.Style = .compact,
    locale: Locale = LorvexClockFormat.displayLocale
  ) -> String {
    let duration = LorvexDurationFormat.hoursAndMinutes(minutesAway, style: style, locale: locale)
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

  private var timingLabel: String {
    guard let minutesAway else { return appointment.label }
    return MobileTodayAppointment.countdown(minutesAway: minutesAway)
  }

  private var timing: some View {
    Text(verbatim: timingLabel)
      .fontWeight(.medium)
      .accessibilityLabel(
        minutesAway.map { MobileTodayAppointment.countdown(minutesAway: $0, style: .spoken) }
          ?? timingLabel)
  }

  var body: some View {
    Button { open(appointment.event) } label: {
      HStack(spacing: LorvexDesign.Spacing.m) {
        Capsule()
          .fill(LorvexDesign.Palette.eventTint(appointment.event.color))
          .frame(width: 3)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          let time = appointment.event.listTimeLabel(on: day, range: MobileTodayCalmCopy.timeRange)
            ?? appointment.event.timedSpanLabel
          ViewThatFits(in: .horizontal) {
            HStack(spacing: LorvexDesign.Spacing.s) {
              timing
              if let time {
                Text(verbatim: "·").accessibilityHidden(true)
                Text(verbatim: time).monospacedDigit()
              }
            }
            .fixedSize()
            VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
              timing
              if let time { Text(verbatim: time).monospacedDigit() }
            }
          }
          .font(LorvexDesign.Typography.secondaryText).foregroundStyle(.secondary)
          Text(verbatim: appointment.event.title)
            .font(LorvexDesign.Typography.primaryEmphasis)
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.forward")
          .font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
          .accessibilityHidden(true)
      }
      .fixedSize(horizontal: false, vertical: true)
      .padding(minutesAway == nil ? LorvexDesign.Spacing.m : 0)
      .background(minutesAway == nil ? LorvexDesign.Palette.card : Color.clear, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("today.appointment")
  }
}
