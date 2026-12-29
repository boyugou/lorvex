import LorvexCore
import SwiftUI

/// The picker behind a day field (Planned, Due, Hide until): the named days
/// that field usually wants as one-click rows (`presets`), a month calendar
/// for any other day, and a way to clear the field. Dates are local midnight,
/// the frame the detail draft stores before it re-anchors them for the
/// service layer.
///
/// The Planned field also carries the task's optional time on the chosen day
/// (``TimeField``), set under the calendar once a day is chosen.
struct TaskDetailDayPicker: View {
  /// A task's optional time on the chosen day, in minutes since midnight.
  struct TimeField {
    var value: Range<Int>?
    /// How long a new time runs: the task's estimate when it has one.
    var defaultLength: Int?
    /// The clock in the product day, which places a new time on today at the
    /// next half hour.
    var nowMinutes: Int?
    var isToday: Bool
    var onChange: (Range<Int>?) -> Void

    /// The time "Add Time" proposes (``LorvexTaskFieldChoices/newTime(length:nowMinutes:isToday:)``).
    var newTime: Range<Int> {
      LorvexTaskFieldChoices.newTime(length: defaultLength, nowMinutes: nowMinutes, isToday: isToday)
    }
  }

  let title: String
  let hint: String
  let presets: [LorvexTaskFieldChoices.DayPreset]
  /// The planner's day as local midnight, from which Today, Tomorrow, and the
  /// other presets count: a task's days are the planner's, which differ from
  /// the device's when Settings > Time Zone names another zone.
  let today: Date
  let selection: Date?
  let onSet: (Date) -> Void
  let onClear: () -> Void
  var time: TimeField? = nil

  private var calendar: Calendar { .autoupdatingCurrent }

  /// The presets that apply today, each once: a preset landing on the same
  /// day as an earlier one (next Monday seen from a Sunday) is dropped.
  private var presetDays: [(preset: LorvexTaskFieldChoices.DayPreset, date: Date)] {
    var seen = Set<Date>()
    return presets.compactMap { preset in
      guard let date = LorvexTaskFieldChoices.date(for: preset, from: today, calendar: calendar),
        seen.insert(date).inserted
      else { return nil }
      return (preset, date)
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      InspectorEditorHeader(title: title, hint: hint)
      VStack(spacing: 0) {
        ForEach(presetDays, id: \.date) { day in
          TaskDetailChoiceRow(
            title: Self.label(for: day.preset),
            detail: day.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
            isOn: selection.map { calendar.isDate($0, inSameDayAs: day.date) } ?? false
          ) { onSet(day.date) }
        }
      }
      .padding(.horizontal, -LorvexDesign.Spacing.s)
      Divider()
      LorvexMonthPicker(selection: selection, today: today, timeZone: calendar.timeZone) {
        onSet(calendar.startOfDay(for: $0))
      }
      if selection != nil, let time {
        Divider()
        TaskPlanTimeRow(time: time.value, newTime: time.newTime, onChange: time.onChange)
      }
      if selection != nil {
        Button(
          String(
            localized: "task_detail.picker.no_date", defaultValue: "No Date", table: "Localizable",
            bundle: LorvexL10n.bundle),
          role: .destructive, action: onClear
        )
        .buttonStyle(.borderless)
      }
    }
    .frame(width: 264)
  }

  private static func label(for preset: LorvexTaskFieldChoices.DayPreset) -> String {
    switch preset {
    case .today:
      String(
        localized: "task_detail.picker.today", defaultValue: "Today", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .tomorrow:
      String(
        localized: "task_detail.picker.tomorrow", defaultValue: "Tomorrow", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .thisWeekend:
      String(
        localized: "task_detail.picker.this_weekend", defaultValue: "This Weekend", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .nextMonday:
      String(
        localized: "task_detail.picker.next_monday", defaultValue: "Next Monday", table: "Localizable",
        bundle: LorvexL10n.bundle)
    case .nextMonth:
      String(
        localized: "task_detail.picker.next_month", defaultValue: "Next Month", table: "Localizable",
        bundle: LorvexL10n.bundle)
    }
  }
}

/// A plan is a range of wall-clock minutes, independent of the date and deadline.
/// Task details and pending suggestions use the same start, end and clear actions.
struct TaskPlanTimeRow: View {
  let time: Range<Int>?
  let newTime: Range<Int>
  let onChange: (Range<Int>?) -> Void

  var body: some View {
    if let value = time {
      HStack(spacing: LorvexDesign.Spacing.s) {
        Image(systemName: "clock")
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
        clockField(
          minutes: value.lowerBound,
          label: String(
            localized: "task_detail.picker.start_time", defaultValue: "Start Time",
            table: "Localizable", bundle: LorvexL10n.bundle)
        ) { start in
          onChange(LorvexTaskFieldChoices.time(value, movingStartTo: start))
        }
        Text(verbatim: "–").foregroundStyle(.secondary)
        clockField(
          minutes: value.upperBound,
          label: String(
            localized: "task_detail.picker.end_time", defaultValue: "End Time",
            table: "Localizable", bundle: LorvexL10n.bundle)
        ) { end in
          onChange(LorvexTaskFieldChoices.time(value, settingEndTo: end))
        }
        Spacer(minLength: 0)
        Button {
          onChange(nil)
        } label: {
          Image(systemName: "xmark.circle.fill")
            .foregroundStyle(.tertiary)
        }
        .buttonStyle(.plain)
        .help(removeTimeTitle)
        .accessibilityLabel(removeTimeTitle)
        .accessibilityIdentifier("task.detail.time.remove")
      }
    } else {
      Button {
        onChange(newTime)
      } label: {
        Label(
          String(
            localized: "task_detail.picker.add_time", defaultValue: "Add Time", table: "Localizable",
            bundle: LorvexL10n.bundle),
          systemImage: "clock")
      }
      .buttonStyle(.borderless)
      .accessibilityIdentifier("task.detail.time.add")
    }
  }

  private var removeTimeTitle: String {
    String(
      localized: "task_detail.picker.remove_time", defaultValue: "Remove Time", table: "Localizable",
      bundle: LorvexL10n.bundle)
  }

  private func clockField(
    minutes: Int, label: String, onSet: @escaping @MainActor (Int) -> Void
  ) -> some View {
    // native-picker-editor: Clock entry inside the time-block editor.
    DatePicker(
      label, selection: .lorvexClock(minutes: minutes, onSet: onSet),
      displayedComponents: .hourAndMinute
    )
    .datePickerStyle(.field)
    .environment(\.timeZone, .gmt)
    .labelsHidden()
    .fixedSize()
    // Popover content does not inherit the scene root's clock locale.
    .lorvexClockLocale()
    .accessibilityLabel(label)
  }
}

/// Presets apply immediately. Keep free typing out of autosave until Done
/// or Return so replacing 90 with 25 cannot briefly publish 2 or a blank.
struct TaskDetailLengthPicker: View {
  @Binding var minutesText: String
  let scheduledMinutes: Int?
  @State private var pending: String?
  @Environment(\.dismiss) private var dismiss
  private typealias Choices = LorvexTaskFieldChoices

  private func set(_ minutes: Int) {
    pending = nil
    minutesText = Choices.text(forMinutes: minutes)
  }

  private func apply() {
    guard let pending, let minutes = Choices.estimate(from: pending) else { return }
    set(minutes)
    dismiss()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      InspectorEditorHeader(title: TaskDetailSentenceCopy.addLength, hint: nil)
      LorvexEstimateControl(
        text: Binding(get: { pending ?? minutesText }, set: { pending = $0 }),
        scheduledMinutes: scheduledMinutes, select: set
      )
      .onSubmit(apply)
      HStack {
        Button(
          String(
            localized: "task_detail.picker.no_length", defaultValue: "No Estimate", table: "Localizable",
            bundle: LorvexL10n.bundle)
        ) { set(0) }
        .buttonStyle(.borderless)
        .disabled(minutesText.isEmpty && pending == nil)
        Spacer()
        Button(String(localized: "common.done", defaultValue: "Done", table: "Localizable", bundle: LorvexL10n.bundle))
        {
          if pending == nil { dismiss() } else { apply() }
        }
        .disabled(pending.map { Choices.estimate(from: $0) == nil } ?? false)
        .keyboardShortcut(.defaultAction)
      }
    }
    .frame(width: 300)
  }
}
