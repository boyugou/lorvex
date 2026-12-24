import LorvexCore
import SwiftUI

enum MobileTaskComposerAnchor: Hashable { case checklist, reminder }

/// Increase the checklist Add button's hit target without enlarging its row.
private let composerAddTapOutset: CGFloat = 11

/// Inline composer for a new checklist item. It replaces the "Add Checklist
/// Item" row, takes keyboard focus on appear, and stays open after each added
/// item so several can be typed in a row. It asks the host to dismiss it when
/// focus leaves with nothing typed: a tap elsewhere, a scroll that hides the
/// keyboard, or Return on an empty field. The host answers whether the item was
/// added; an item that was not comes back into the field when nothing has been
/// typed since.
struct MobileChecklistComposerRow: View {
  let addChecklistItem: (String) async -> Bool
  let dismiss: () -> Void

  @State private var text = ""
  @FocusState private var isFocused: Bool

  var body: some View {
    HStack {
      Image(systemName: "circle")
        .font(LorvexDesign.Typography.primaryText)
        .foregroundStyle(.tertiary)
      TextField(
        String(
          localized: "checklist.add_placeholder", defaultValue: "Add checklist item",
          table: "Localizable", bundle: MobileL10n.bundle), text: $text
      )
      .focused($isFocused)
      .submitLabel(.done)
      .onSubmit(submit)
      .accessibilityIdentifier("task.detail.checklist.composer")
      Button(action: submit) {
        Label(
          String(
            localized: "common.add", defaultValue: "Add", table: "Localizable",
            bundle: MobileL10n.bundle), systemImage: "plus.circle.fill"
        )
        .padding(composerAddTapOutset)
        .contentShape(Rectangle())
      }
      .labelStyle(.iconOnly)
      .buttonStyle(.borderless)
      .padding(-composerAddTapOutset)
      .disabled(trimmedText.isEmpty)
    }
    .padding(.vertical, LorvexDesign.Spacing.xs)
    .onAppear { isFocused = true }
    .onChange(of: isFocused) { _, focused in
      if !focused, trimmedText.isEmpty {
        dismiss()
      }
    }
  }

  private var trimmedText: String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private func submit() {
    let trimmed = trimmedText
    guard !trimmed.isEmpty else {
      dismiss()
      return
    }
    text = ""
    Task {
      let added = await addChecklistItem(trimmed)
      if let restored = Self.restoredText(item: trimmed, added: added, current: text) {
        text = restored
      }
    }
    isFocused = true
  }

  /// The text to put back in the field once the host has answered for `item`,
  /// or `nil` to leave the field as it is. An item that was not added returns
  /// only while the field is still empty: the user may already be typing the
  /// next item, and that is never overwritten.
  static func restoredText(item: String, added: Bool, current: String) -> String? {
    guard !added, current.isEmpty else { return nil }
    return item
  }
}

/// A reminder that was not added.
struct MobileReminderRefusal: Error, Equatable {
  /// Why, in the words an alert would use. Nil when the time has passed or
  /// another change to the task was still being saved.
  var reason: String?
}

/// A failed write leaves the selection editable. Do not let a second tap
/// send another copy while the first write is still in flight.
@MainActor @Observable
final class MobileReminderSubmission {
  private(set) var pending = false
  private(set) var refusal: MobileReminderRefusal?

  func clearFailure() {
    refusal = nil
  }

  func submit(
    _ date: Date, now: Date = Date(),
    save: (Date) async throws -> Void, dismiss: () -> Void
  ) async {
    guard !pending else { return }
    refusal = nil
    guard date > now else {
      refusal = MobileReminderRefusal()
      return
    }
    pending = true
    do {
      try await save(date)
      dismiss()
    } catch {
      pending = false
      refusal = error as? MobileReminderRefusal ?? MobileReminderRefusal()
    }
  }
}

/// A preset saves in one tap. Other Time opens a draft, with its own
/// confirmation next to the calendar. No default time is a second preset.
struct MobileReminderComposerRow: View {
  let timeZone: TimeZone
  let submission: MobileReminderSubmission
  let dismiss: () -> Void
  let addReminder: (Date) async throws -> Void

  @State private var editing = false
  @State private var now = LorvexPreviewClock.now(in: .current)

  private enum ReminderPreset: Identifiable {
    case inOneHour
    case thisEvening
    case tomorrowMorning

    var id: Self { self }

    var title: String {
      switch self {
      case .inOneHour:
        return String(
          localized: "reminder.preset.in_1_hour", defaultValue: "In an hour", table: "Localizable",
          bundle: MobileL10n.bundle)
      case .thisEvening:
        return String(
          localized: "reminder.preset.this_evening", defaultValue: "This evening",
          table: "Localizable", bundle: MobileL10n.bundle)
      case .tomorrowMorning:
        return String(
          localized: "reminder.preset.tomorrow_morning", defaultValue: "Tomorrow morning",
          table: "Localizable", bundle: MobileL10n.bundle)
      }
    }

    var systemImage: String {
      switch self {
      case .inOneHour: return "clock"
      case .thisEvening: return "sunset"
      case .tomorrowMorning: return "sunrise"
      }
    }
  }

  var body: some View {
    ForEach(availablePresets(now: now), id: \.preset.id) { entry in
      Button {
        let instant = Date()
        now = instant
        // Recalculate elapsed time from the tap. Never silently move a
        // displayed evening or morning to a different day.
        save(entry.preset == .inOneHour ? instant.addingTimeInterval(3600) : entry.date)
      } label: {
        choice(entry.preset.systemImage) {
          let title = Text(entry.preset.title).foregroundStyle(.primary)
          let time = Text(entry.date.formatted(presetTimeStyle))
            .font(LorvexDesign.Typography.secondaryText)
            .foregroundStyle(Color.primary.opacity(0.72))
            .monospacedDigit()
          ViewThatFits(in: .horizontal) {
            HStack {
              title.fixedSize()
              Spacer(minLength: LorvexDesign.Spacing.s)
              time.fixedSize()
            }
            VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
              title
              time
            }
            .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      .foregroundStyle(.primary)
      .disabled(submission.pending)
      .accessibilityIdentifier("task.detail.reminders.preset.\(entry.preset.id)")
    }

    Button {
      submission.clearFailure()
      editing = true
    } label: {
      choice("calendar.badge.clock") {
        Text(
          String(
            localized: "reminder.other_time", defaultValue: "Other Time", table: "Localizable",
            bundle: MobileL10n.bundle)
        )
        .foregroundStyle(.primary)
        Spacer(minLength: LorvexDesign.Spacing.s)
        Image(systemName: "chevron.forward")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(.tertiary)
          .accessibilityHidden(true)
      }
    }
    .foregroundStyle(.primary)
    .disabled(submission.pending)
    .accessibilityIdentifier("task.detail.reminders.other")
    .id(MobileTaskComposerAnchor.reminder)
    .task(id: ObjectIdentifier(submission)) {
      // The list may stay open across a minute boundary or a return from sleep.
      while !Task.isCancelled {
        let instant = Date()
        now = LorvexPreviewClock.now(in: .current, tick: instant)
        let seconds = 60 - instant.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60)
        do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
      }
    }
    .sheet(isPresented: $editing, onDismiss: submission.clearFailure) {
      MobileCustomReminder(timeZone: timeZone, submission: submission, save: save)
    }
    if !editing, let refusal = submission.refusal { MobileReminderFailure(refusal: refusal) }
  }

  private func choice<Content: View>(_ symbol: String, @ViewBuilder content: () -> Content) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
      Image(systemName: symbol)
        .foregroundStyle(LorvexDesign.Palette.accent)
        .frame(minWidth: 28)
        .accessibilityHidden(true)
      content()
    }
    .multilineTextAlignment(.leading)
    .frame(maxWidth: .infinity, alignment: .leading)
    .contentShape(Rectangle())
  }

  private func save(_ date: Date) {
    Task {
      await submission.submit(date, save: addReminder) {
        editing = false
        dismiss()
      }
    }
  }

  /// A preset's ring time: the weekday and the clock ("Fri 09:00"), in the
  /// product timezone and the chosen clock. Every preset falls within a day,
  /// so the weekday says which day without a date.
  private var presetTimeStyle: Date.FormatStyle {
    var style = Date.FormatStyle().weekday(.abbreviated).hour().minute()
    style.timeZone = timeZone
    style.locale = LorvexClockFormat.displayLocale
    return style
  }

  private func availablePresets(now: Date) -> [(preset: ReminderPreset, date: Date)] {
    var entries: [(ReminderPreset, Date)] = []

    if let date = TaskReminderDateTime.presetDate(
      .inOneHour,
      now: now,
      timeZone: timeZone)
    {
      entries.append((.inOneHour, date))
    }

    if let evening = TaskReminderDateTime.presetDate(
      .thisEvening,
      now: now,
      timeZone: timeZone)
    {
      entries.append((.thisEvening, evening))
    }

    if let morning = TaskReminderDateTime.presetDate(
      .tomorrowMorning,
      now: now,
      timeZone: timeZone)
    {
      entries.append((.tomorrowMorning, morning))
    }

    return entries.map { (preset: $0.0, date: $0.1) }
  }
}

private struct MobileReminderFailure: View {
  let refusal: MobileReminderRefusal

  var body: some View {
    Label(
      refusal.reason
        ?? String(
          localized: "reminder.save_failed", defaultValue: "Couldn’t add the reminder. Check the time and try again.",
          table: "Localizable", bundle: MobileL10n.bundle),
      systemImage: "exclamationmark.circle"
    )
    .font(.callout)
    .foregroundStyle(LorvexDesign.Palette.overdue)
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityElement(children: .combine)
  }
}

private struct MobileCustomReminder: View {
  let timeZone: TimeZone
  let submission: MobileReminderSubmission
  let save: (Date) -> Void
  @State private var date: Date
  @Environment(\.dismiss) private var dismiss

  init(timeZone: TimeZone, submission: MobileReminderSubmission, save: @escaping (Date) -> Void) {
    self.timeZone = timeZone
    self.submission = submission
    self.save = save
    _date = State(initialValue: TaskReminderDateTime.defaultDate(timeZone: timeZone))
  }

  var body: some View {
    let title = String(
      localized: "reminder.add", defaultValue: "Add Reminder",
      table: "Localizable", bundle: MobileL10n.bundle)
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
          // native-picker-editor: edit one instant in the task's product time zone.
          let picker = DatePicker(title, selection: $date, in: Date()..., displayedComponents: [.date, .hourAndMinute])
          #if os(iOS)
            picker.datePickerStyle(.graphical)
          #else
            picker
          #endif
          if let refusal = submission.refusal { MobileReminderFailure(refusal: refusal) }
        }
        .padding(.horizontal, LorvexDesign.Spacing.l)
        .disabled(submission.pending)
      }
      .scrollBounceBehavior(.basedOnSize)
      .mobileSheetTitle(title)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(
            String(localized: "common.cancel", defaultValue: "Cancel", table: "Localizable", bundle: MobileL10n.bundle)
          ) {
            dismiss()
          }
          .disabled(submission.pending)
          .accessibilityIdentifier("task.detail.reminders.back")
        }
        ToolbarItem(placement: .confirmationAction) {
          Button {
            save(date)
          } label: {
            if submission.pending {
              ProgressView()
            } else {
              Text(
                String(localized: "common.add", defaultValue: "Add", table: "Localizable", bundle: MobileL10n.bundle))
            }
          }
          .mobileProminentToolbarButtonStyle()
          .disabled(submission.pending || date <= Date())
          .accessibilityLabel(title)
          .accessibilityIdentifier("task.detail.reminders.confirm")
        }
      }
    }
    .lorvexClockLocale()
    .environment(\.timeZone, timeZone)
    .interactiveDismissDisabled(submission.pending)
    .mobileCompactEditorSheetPresentation(cardHeight: 500)
  }
}

/// Saving the reminder and delivering a local alert are separate outcomes.
/// Show the device setting next to the saved times, not as a failed write.
struct MobileReminderPermissionNotice: View {
  var body: some View {
    Link(destination: LorvexNotificationSettingsURL.settingsURL) {
      Label {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          Text(
            String(
              localized: "reminder.notifications_off", defaultValue: "Notifications are off on this device.",
              table: "Localizable", bundle: MobileL10n.bundle)
          )
          .foregroundStyle(Color.primary.opacity(0.76))
          Text(
            String(
              localized: "permissions.open_settings", defaultValue: "Open Settings",
              table: "Localizable", bundle: MobileL10n.bundle)
          )
          .foregroundStyle(LorvexDesign.Palette.accent)
        }
      } icon: {
        Image(systemName: "bell.slash").foregroundStyle(Color.primary.opacity(0.76)).accessibilityHidden(true)
      }
      .font(.footnote)
      .multilineTextAlignment(.leading)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("task.detail.reminders.notificationsOff")
  }
}
