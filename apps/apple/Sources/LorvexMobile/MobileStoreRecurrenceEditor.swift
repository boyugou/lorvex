import LorvexCore
import SwiftUI

/// Phone/iPad recurrence builder for the selected task, at parity with the
/// macOS detail editor: an enable toggle, a frequency picker, an interval
/// stepper with the unit label, and weekday chips (shown only for weekly
/// frequency). Reads and writes the `MobileStore` recurrence draft state and
/// persists through `saveSelectedTaskRecurrence()`.
struct MobileStoreRecurrenceEditor: View {
  @Bindable var store: MobileStore
  let isSaving: Bool
  let dismiss: () -> Void
  /// The task as it stood when Save was tapped, kept once the save succeeds.
  /// The footer reads it from then on, so it keeps naming the rule it named
  /// while the sheet slides away, and Save stays disabled.
  @State private var savingTask: LorvexTask?

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Toggle(
            String(
              localized: "recurrence.repeat_task", defaultValue: "Repeat this task",
              table: "Localizable", bundle: MobileL10n.bundle), isOn: $store.taskDetailHasRecurrence
          )
        } footer: {
          if let recurrence = shownTask?.recurrence {
            Text(
              String(
                format: String(
                  localized: "recurrence.currently", defaultValue: "Currently %@",
                  table: "Localizable", bundle: MobileL10n.bundle),
                recurrence.localizedDisplaySummary(
                  exceptions: shownTask?.recurrenceExceptions ?? [],
                  anchorDay: anchorDay)))
          }
        }

        if store.taskDetailHasRecurrence {
          Section(
            String(
              localized: "recurrence.section.frequency", defaultValue: "Frequency",
              table: "Localizable", bundle: MobileL10n.bundle)
          ) {
            Picker(
              String(
                localized: "recurrence.anchor.label", defaultValue: "Repeat Mode",
                table: "Localizable", bundle: MobileL10n.bundle),
              selection: $store.taskDetailRecurrenceAnchor
            ) {
              ForEach(TaskRecurrenceRule.Anchor.allCases, id: \.self) { anchor in
                Text(anchor.localizedDisplayName).tag(anchor)
              }
            }
            Text(store.taskDetailRecurrenceAnchor.localizedHint)
              .font(LorvexDesign.Typography.tertiaryText)
              .foregroundStyle(.secondary)

            Picker(
              String(
                localized: "recurrence.repeats", defaultValue: "Repeats", table: "Localizable",
                bundle: MobileL10n.bundle), selection: frequencyBinding
            ) {
              ForEach(TaskRecurrenceRule.Frequency.allCases, id: \.self) { frequency in
                Text(frequency.localizedDisplayName).tag(frequency)
              }
            }
            .pickerStyle(.menu)  // lorvex-design-token: allow — frequency menu in the recurrence editor

            Stepper(
              value: intervalBinding,
              in: 1...TaskRecurrenceEditorDraft.maximumInterval
            ) {
              Text(store.taskDetailRecurrenceFrequency.localizedEveryInterval(intervalBinding.wrappedValue))
            }
          }

          if store.taskDetailRecurrenceAnchor == .schedule
            && store.taskDetailRecurrenceFrequency == .weekly
          {
            Section(
              String(
                localized: "recurrence.section.on_days", defaultValue: "On Days",
                table: "Localizable", bundle: MobileL10n.bundle)
            ) {
              MobileWeekdayPicker(
                selection: weekdaySelection,
                idPrefix: "task-recurrence",
                allowsEmpty: true
              )
              .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            }
          }
        }
      }
      .disabled(isSaving)
      .mobileSheetTitle(
        String(
          localized: "recurrence.title", defaultValue: "Recurrence", table: "Localizable",
          bundle: MobileL10n.bundle)
      )
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(
            String(
              localized: "common.cancel", defaultValue: "Cancel", table: "Localizable",
              bundle: MobileL10n.bundle), action: dismiss)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(
            store.taskDetailHasRecurrence
              ? String(
                localized: "common.save", defaultValue: "Save", table: "Localizable",
                bundle: MobileL10n.bundle)
              : String(
                localized: "recurrence.remove", defaultValue: "Remove", table: "Localizable",
                bundle: MobileL10n.bundle)
          ) {
            Task {
              savingTask = store.selectedTask
              if await store.saveSelectedTaskRecurrence() {
                dismiss()
              } else {
                savingTask = nil
              }
            }
          }
          .mobileProminentToolbarButtonStyle()
          .disabled(isSaving || savingTask != nil || !store.taskDetailRecurrenceCanSave)
        }
      }
    }
    .interactiveDismissDisabled(store.taskDetailRecurrenceDraft.hasChanges)
  }

  private var shownTask: LorvexTask? { savingTask ?? store.selectedTask }

  private var frequencyBinding: Binding<TaskRecurrenceRule.Frequency> {
    Binding(
      get: { store.taskDetailRecurrenceFrequency },
      set: { store.setRecurrenceFrequency($0) }
    )
  }

  private var intervalBinding: Binding<Int> {
    Binding(
      get: { store.parsedTaskDetailRecurrenceInterval ?? 1 },
      set: { store.taskDetailRecurrenceIntervalText = String($0) }
    )
  }

  /// The stored day the task's repeat counts from
  /// (``LorvexTask/recurrenceAnchorDay(logicalDay:)``), which names the day a
  /// weekly repeat without chosen weekdays falls on.
  private var anchorDay: Date? {
    store.selectedTask?.recurrenceAnchorDay(logicalDay: store.logicalTodayString)
  }

  /// The draft's weekdays as the picker's `Set<Int>` (0 = Mon … 6 = Sun); with
  /// no weekday chosen it shows the anchor's weekday, the day the rule falls
  /// on (``TaskRecurrenceEditorDraft/shownWeeklyDays(anchorDay:)``).
  private var weekdaySelection: Binding<Set<Int>> {
    Binding(
      get: {
        Set(
          store.taskDetailRecurrenceDraft.shownWeeklyDays(anchorDay: anchorDay).compactMap {
            TaskRecurrenceWeekday.allCases.firstIndex(of: $0)
          })
      },
      set: { indices in
        store.taskDetailRecurrenceDraft.weeklyDays = Set(
          indices.compactMap { index in
            TaskRecurrenceWeekday.allCases.indices.contains(index)
              ? TaskRecurrenceWeekday.allCases[index] : nil
          })
      })
  }
}
