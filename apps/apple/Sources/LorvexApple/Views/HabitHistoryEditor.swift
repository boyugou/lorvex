import LorvexCore
import SwiftUI

struct HabitHistorySelection: Identifiable {
  let id: String
}

/// One popover per strip or panel, never one per square in the grid.
struct HabitHistoryEditor: View {
  let store: AppStore
  let habit: LorvexHabit
  @State private var key: String
  @State private var reading: HabitCheckInDay?
  @State private var loading = true
  @State private var saving = false
  @State private var retry = 0

  init(store: AppStore, habit: LorvexHabit, selection: HabitHistorySelection) {
    self.store = store
    self.habit = habit
    _key = State(initialValue: selection.id)
  }

  var body: some View {
    let today = store.logicalTodayDateString
    let requested = key
    if let window = HabitHistoryWindow(today: today),
      let date = LorvexDateFormatters.utcMidnight(ofDayKey: requested)
    {
      HabitHistoryDayView(
        habit: habit,
        date: Binding(
          get: { date },
          set: { newValue in
            guard !saving else { return }
            key = LorvexDateFormatters.ymdUTC.string(from: newValue)
          }),
        bounds: window.dates, reading: reading?.id == requested && reading?.habitID == habit.id ? reading : nil,
        loading: loading, retry: { retry += 1 }
      ) { day, change in
        guard !saving, !loading, key == day.id else { return }
        saving = true
        Task {
          let result = await store.changeHabitDay(day, by: change)
          if key == day.id { reading = result }
          saving = false
        }
      }
      .disabled(saving)
      .task(id: "\(habit.id)/\(today)/\(requested)/\(retry)") {
        guard window.dates.contains(date) else {
          key = today
          return
        }
        loading = true
        reading = nil
        let result = await store.habitHistoryReading(id: habit.id, key: requested)
        guard !Task.isCancelled, key == requested else { return }
        reading = result
        loading = false
      }
    }
  }
}

struct HabitHistoryDayView: View {
  let habit: LorvexHabit
  @Binding var date: Date
  let bounds: ClosedRange<Date>
  let reading: HabitCheckInDay?
  let loading: Bool
  let retry: () -> Void
  let change: (HabitCheckInDay, HabitCheckInDay.Change) -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
      HStack(spacing: LorvexDesign.Spacing.s) {
        LorvexHabitCheckRing(
          fraction: min(1, Double(reading?.count ?? 0) / Double(reading?.target ?? 1)),
          tint: LorvexHabitPalette.baseColor(for: habit), diameter: 34,
          symbol: LorvexSymbol.name(for: habit.icon, fallback: "repeat.circle"),
          segments: reading?.target ?? 1, isSkipped: reading?.skipped ?? false
        )
        .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          Text(userContent: habit.name)
            .font(LorvexDesign.Typography.primaryEmphasis)
            .lineLimit(2)
            .help(habit.name)
          Text(summary)
            .font(LorvexDesign.Typography.secondaryText)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
        Button(
          String(localized: "common.close", defaultValue: "Close", table: "Localizable", bundle: LorvexL10n.bundle),
          systemImage: "xmark.circle.fill"
        ) { dismiss() }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
      }
      HStack(spacing: LorvexDesign.Spacing.s) {
        dayButton(previous: true)
        Spacer(minLength: 0)
        // native-picker-editor: Direct civil date entry inside the check-in editor.
        DatePicker(
          String(
            localized: "habit_detail.history.title", defaultValue: "History", table: "Localizable",
            bundle: LorvexL10n.bundle),
          selection: $date, in: bounds, displayedComponents: .date
        )
        .labelsHidden()
        .datePickerStyle(.field)
        .environment(\.timeZone, .gmt)
        .fixedSize()
        Spacer(minLength: 0)
        dayButton(previous: false)
      }
      Divider()
      Group {
        if loading {
          ProgressView().controlSize(.small)
        } else if let reading {
          controls(reading)
        } else {
          Button(
            String(
              localized: "common.try_again", defaultValue: "Try Again", table: "Localizable", bundle: LorvexL10n.bundle),
            action: retry)
        }
      }
      .frame(maxWidth: .infinity, minHeight: 28)
    }
    .padding(LorvexDesign.Spacing.m)
    .frame(width: 292)
    .accessibilityIdentifier("habit.history.editor")
  }

  private var summary: String {
    let weekday = LorvexDateFormatters.string(date, template: "EEEE", timeZone: .gmt, position: .leading)
    guard let reading else { return weekday }
    return HabitHistoryPanel.daySummary(
      weekday, count: reading.count, target: reading.target, skipped: reading.skipped)
  }

  private func dayButton(previous: Bool) -> some View {
    let label =
      previous
      ? String(
        localized: "calendar.nav.previous_day", defaultValue: "Previous day", table: "Localizable",
        bundle: LorvexL10n.bundle)
      : String(
        localized: "calendar.nav.next_day", defaultValue: "Next day", table: "Localizable", bundle: LorvexL10n.bundle)
    // All dates in this control are UTC midnights, including on DST boundaries.
    let adjacent = date.addingTimeInterval(previous ? -86_400 : 86_400)
    return Button(label, systemImage: previous ? "chevron.backward" : "chevron.forward") {
      date = adjacent
    }
    .labelStyle(.iconOnly)
    .help(label)
    .disabled(!bounds.contains(adjacent))
  }

  @ViewBuilder
  private func controls(_ day: HabitCheckInDay) -> some View {
    if day.periodAlreadyMet && !day.skipped {
      Label(HabitDisplayText.periodDoneLabel(HabitPeriodProgress.period(for: habit)), systemImage: "checkmark")
    } else {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: LorvexDesign.Spacing.s) {
          skipAction(day).fixedSize()
          Spacer(minLength: 0)
          action(day).fixedSize()
        }
        VStack(spacing: LorvexDesign.Spacing.s) {
          skipAction(day)
          action(day)
        }
      }
    }
  }

  @ViewBuilder
  private func skipAction(_ day: HabitCheckInDay) -> some View {
    if day.skipped {
      Button(HabitSkipText.undoSkip) { change(day, .unskip) }
    } else if day.allowsSkip {
      Button(
        String(
          localized: "habit_detail.history.skip", defaultValue: "Skip", table: "Localizable", bundle: LorvexL10n.bundle)
      ) {
        change(day, .skip)
      }
    }
  }

  @ViewBuilder
  private func action(_ day: HabitCheckInDay) -> some View {
    if day.target > 1 || day.count > 1 {
      HStack(spacing: LorvexDesign.Spacing.s) {
        stepButton(day, adding: false)
        ZStack {
          Text(verbatim: "\(day.target.formatted()) / \(day.target.formatted())").hidden()
          Text(verbatim: "\(day.count.formatted()) / \(day.target.formatted())")
        }
        .font(LorvexDesign.Typography.primaryEmphasis)
        .monospacedDigit()
        stepButton(day, adding: true)
      }
    } else if day.isMet {
      Button(
        String(
          localized: "habit_detail.history.undo", defaultValue: "Undo", table: "Localizable", bundle: LorvexL10n.bundle)
      ) {
        change(day, .remove)
      }
    } else if day.canAdd {
      Button(
        String(localized: "common.complete", defaultValue: "Complete", table: "Localizable", bundle: LorvexL10n.bundle),
        systemImage: "checkmark"
      ) { change(day, .add) }
      .buttonStyle(.borderedProminent)
    }
  }

  private func stepButton(_ day: HabitCheckInDay, adding: Bool) -> some View {
    let label =
      adding
      ? String(
        localized: "habits.row.add_one", defaultValue: "Add one", table: "Localizable", bundle: LorvexL10n.bundle)
      : String(
        localized: "habits.row.decrement", defaultValue: "Remove one", table: "Localizable", bundle: LorvexL10n.bundle)
    let operation: HabitCheckInDay.Change = adding ? .add : .remove
    return Button {
      change(day, operation)
    } label: {
      Image(systemName: adding ? "plus" : "minus")
        .frame(width: 16, height: 16)
    }
    .accessibilityLabel(label)
    .help(label)
    .disabled(!day.permits(operation))
  }
}
