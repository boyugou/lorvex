import LorvexCore
import SwiftUI

/// The All Day, Start, and End rows of the calendar event forms. Start and End
/// each pick a day and, for a timed event, a clock time, so an event can run
/// overnight or across several days. Moving the start keeps the event's
/// length, and an end time earlier than the start runs the event into the next
/// day (``CalendarEventTiming``). An end before the start shows a
/// warning under the rows, and the form keeps its save action off until it is
/// fixed.
/// A timed event may instead have no end; add/clear controls keep that choice
/// explicit without showing the proposed picker value as an actual end.
struct MobileCalendarEventTimingRows: View {
  @Environment(\.dynamicTypeSize) private var typeSize
  @Binding var timing: CalendarEventTiming
  /// The form's accessibility identifier prefix, such as
  /// `mobileEditCalendarEvent`.
  let idPrefix: String
  let event: CalendarTimelineEvent?

  var body: some View {
    Toggle(
      String(
        localized: "calendar.field.all_day", defaultValue: "All Day", table: "Localizable",
        bundle: MobileL10n.bundle), isOn: $timing.allDay
    )
    .accessibilityIdentifier("\(idPrefix).allDay")
    MobileDateTimeField(
      String(
        localized: "calendar.field.start", defaultValue: "Start", table: "Localizable",
        bundle: MobileL10n.bundle),
      selection: Binding(
        get: { timing.start },
        set: { timing.allDay ? timing.setStartDay($0) : timing.moveStart(to: $0) }),
      displayedComponents: components, inlineValue: true
    )
    .environment(\.timeZone, timing.calendar.timeZone)
    .accessibilityIdentifier("\(idPrefix).start")
    if timing.allDay || timing.hasEndTime {
      MobileDateTimeField(
        String(
          localized: "calendar.field.end", defaultValue: "End", table: "Localizable",
          bundle: MobileL10n.bundle),
        selection: Binding(
          get: { timing.end },
          set: { timing.allDay ? timing.setEndDay($0) : timing.setEnd($0) }),
        displayedComponents: components, inlineValue: true
      )
      .environment(\.timeZone, timing.calendar.timeZone)
      .accessibilityIdentifier("\(idPrefix).end")
    } else {
      Button(CalendarEventEditorCopy.addEndTime) {
        lorvexAnimated { timing.addEndTime() }
      }
      .accessibilityIdentifier("\(idPrefix).addEndTime")
    }
    if !timing.isValid {
      Label(
        String(
          localized: "calendar.event.end_after_start.help",
          defaultValue: "The end time can’t be before the start time", table: "Localizable",
          bundle: MobileL10n.bundle),
        systemImage: "exclamationmark.triangle"
      )
      .font(.footnote)
      .foregroundStyle(LorvexDesign.Palette.warning)
      .accessibilityIdentifier("\(idPrefix).timesInvalid")
    }
    if !timing.allDay {
      let stacked = typeSize.isAccessibilitySize
      let layout = stacked
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: LorvexDesign.Spacing.xs))
        : AnyLayout(HStackLayout(spacing: LorvexDesign.Spacing.s))
      layout {
        if timing.hasEndTime { lengthMenu.layoutPriority(1) }
        if !stacked && timing.hasEndTime { Spacer(minLength: 0) }
        zone.multilineTextAlignment(stacked || !timing.hasEndTime ? .leading : .trailing)
      }
      .fixedSize(horizontal: false, vertical: true)
      if let note = timing.clockOffsetNote {
        Text(note)
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier("\(idPrefix).clockOffsets")
      }
    }
  }

  private var zone: some View {
    Text(timing.timeZoneSummary)
      .font(.subheadline)
      .foregroundStyle(.secondary)
      .accessibilityLabel(MobileCalendarEventCopy.timeZone)
      .accessibilityValue(timing.timeZoneSummary)
      .accessibilityIdentifier("\(idPrefix).timeZone")
  }

  private var lengthMenu: some View {
    let length = timing.elapsedMinutes
    let label = String(
      localized: "task_detail.add.length", defaultValue: "How long", table: "Localizable",
      bundle: MobileL10n.bundle)
    return Menu {
      ForEach([15, 30, 45, 60, 90, 120], id: \.self) { minutes in
        if let adjusted = timing.withElapsedMinutes(minutes, storingFor: event) {
          Button {
            lorvexAnimated { timing = adjusted }
          } label: {
            let title = LorvexDurationFormat.hoursAndMinutes(minutes)
            if length == minutes { Label(title, systemImage: "checkmark") }
            else { Text(title) }
          }
          .accessibilityIdentifier("\(idPrefix).minutes.\(minutes)")
        }
      }
      Divider()
      Button(CalendarEventEditorCopy.removeEndTime, systemImage: "minus.circle") {
        lorvexAnimated { timing.removeEndTime() }
      }
      .accessibilityIdentifier("\(idPrefix).removeEndTime")
    } label: {
      HStack(spacing: LorvexDesign.Spacing.xs) {
        Image(systemName: "timer")
        Text(length.map { LorvexDurationFormat.hoursAndMinutes($0) } ?? label)
        Image(systemName: "chevron.down").font(.caption.weight(.semibold))
      }
      .font(.subheadline.weight(.medium))
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
    .accessibilityLabel(label)
    .accessibilityValue(length.map { LorvexDurationFormat.hoursAndMinutes($0, style: .spoken) } ?? "")
    .accessibilityIdentifier("\(idPrefix).duration")
  }

  /// A timed event picks a day and a clock time; an all-day event a day only.
  private var components: DatePickerComponents {
    timing.allDay ? [.date] : [.date, .hourAndMinute]
  }
}
