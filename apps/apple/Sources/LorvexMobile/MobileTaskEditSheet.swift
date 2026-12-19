import LorvexCore
import SwiftUI

struct MobileTaskEditSheet: View {
  @Binding var draft: MobileTaskEditDraft
  let isSaving: Bool
  let tagSuggestions: [String]
  let searchDependencyCandidates: (String, Set<LorvexTask.ID>) async -> [LorvexTask]
  let resolveDependencyTasks: ([LorvexTask.ID]) async -> [LorvexTask]
  /// Saves the draft; true when it saved and the sheet is closing.
  let save: () async -> Bool
  let cancel: () -> Void
  @FocusState private var focusedField: Field?
  /// A tag typed into the tag field but not yet added with Return.
  @State private var pendingTag = ""
  /// Set when the save succeeds, so the sheet keeps its spinner and its
  /// disabled button while it slides away instead of offering a second save.
  @State private var saved = false

  private enum Field {
    case title
    case notes
  }

  /// The title field's placeholder, which also names it for VoiceOver.
  private var titleLabel: String {
    String(
      localized: "task_edit.title_placeholder", defaultValue: "Title", table: "Localizable",
      bundle: MobileL10n.bundle)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section(
          String(
            localized: "task_edit.section.task", defaultValue: "Task", table: "Localizable",
            bundle: MobileL10n.bundle)
        ) {
          TextField(
            titleLabel, text: $draft.title, axis: .vertical
          )
          .lineLimit(1...)
          // A TextField that grows vertically exposes its placeholder as a
          // value, not as the name VoiceOver reads before it.
          .accessibilityLabel(titleLabel)
          .focused($focusedField, equals: .title)
          .submitLabel(.next)
          .onSubmit { focusedField = .notes }
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
            Text(
              String(
                localized: "task_edit.priority", defaultValue: "Priority", table: "Localizable",
                bundle: MobileL10n.bundle)
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)
            LorvexFlowLayout(spacing: LorvexDesign.Spacing.s, lineSpacing: LorvexDesign.Spacing.s) {
              ForEach(LorvexTask.Priority.allCases, id: \.self) { priority in
                MobileFieldChip(title: priority.localizedName, isSelected: draft.priority == priority) {
                  draft.priority = priority
                }
                .accessibilityLabel(priority.localizedPhrase)
                .accessibilityIdentifier("task.edit.priority.\(priority.rawValue)")
              }
            }
          }
          MobilePlainTextEditor(
            text: $draft.notes,
            placeholder: String(
              localized: "task_edit.notes_placeholder", defaultValue: "Notes", table: "Localizable",
              bundle: MobileL10n.bundle),
            minHeight: 120
          )
          .focused($focusedField, equals: .notes)
        }

        Section(
          String(
            localized: "task_edit.section.planning", defaultValue: "Planning", table: "Localizable",
            bundle: MobileL10n.bundle)
        ) {
          estimateRow
        }

        Section {
          dateField(
            title: String(
              localized: "task_edit.due_date", defaultValue: "Due Date", table: "Localizable",
              bundle: MobileL10n.bundle),
            systemImage: "flag",
            isOn: $draft.hasDueDate,
            date: $draft.dueDate,
            idElement: "dueDate")
        } footer: {
          Text(
            String(
              localized: "task_edit.due_date.hint", defaultValue: "The deadline to finish by.",
              table: "Localizable", bundle: MobileL10n.bundle))
        }

        Section {
          dateField(
            title: String(
              localized: "task_edit.planned_date", defaultValue: "Planned Date",
              table: "Localizable", bundle: MobileL10n.bundle),
            systemImage: "calendar",
            isOn: $draft.hasPlannedDate,
            date: $draft.plannedDate,
            idElement: "plannedDate")
          if draft.hasPlannedDate {
            MobileTaskTimeRows(
              time: $draft.plannedTime, day: draft.plannedDate, length: draft.parsedEstimatedMinutes)
          }
        } footer: {
          Text(
            String(
              localized: "task_edit.planned_date.hint",
              defaultValue: "The day you plan to work on it.", table: "Localizable",
              bundle: MobileL10n.bundle))
        }

        Section {
          dateField(
            title: String(
              localized: "task_edit.available_from", defaultValue: "Available From",
              table: "Localizable", bundle: MobileL10n.bundle),
            systemImage: "eye.slash",
            isOn: $draft.hasAvailableFrom,
            date: $draft.availableFrom,
            idElement: "availableFrom")
        } footer: {
          Text(
            String(
              localized: "task_edit.available_from.hint",
              defaultValue: "Hidden from your lists until this day.", table: "Localizable",
              bundle: MobileL10n.bundle))
        }

        Section(
          String(
            localized: "task_edit.section.tags", defaultValue: "Tags", table: "Localizable",
            bundle: MobileL10n.bundle)
        ) {
          MobileTagTokenField(tags: $draft.tags, suggestions: tagSuggestions, entry: $pendingTag)
        }

        Section(
          String(
            localized: "task_edit.section.dependencies", defaultValue: "Dependencies",
            table: "Localizable", bundle: MobileL10n.bundle)
        ) {
          MobileDependencyField(
            dependencyIDs: $draft.dependencyIDs,
            ownTaskID: draft.id,
            searchCandidates: searchDependencyCandidates,
            resolveTitles: resolveDependencyTasks
          )
        }
      }
      .mobileSheetTitle(
        String(
          localized: "sheet.edit_task", defaultValue: "Edit Task", table: "Localizable",
          bundle: MobileL10n.bundle)
      )
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          MobileDraftCancelButton(
            requiresConfirmation: { draft.requiresDiscardConfirmation(pendingTag: pendingTag) },
            discard: cancel
          )
          .disabled(isSaving || saved)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button {
            Task { await commitPendingTagAndSave() }
          } label: {
            if isSaving || saved {
              ProgressView().tint(.white)
            } else {
              Text(
                String(
                  localized: "common.save", defaultValue: "Save", table: "Localizable",
                  bundle: MobileL10n.bundle))
            }
          }
          .mobileProminentToolbarButtonStyle()
          .disabled(!draft.canSave || isSaving || saved)
        }
      }
    }
    .interactiveDismissDisabled(isSaving || saved || draft.hasUnsavedChanges(pendingTag: pendingTag))
    // Task editor detents: large only because tags, dependencies, and notes need full-height editing.
    .mobileFullEditorSheetPresentation()
  }

  /// The estimate as a row that opens the ring-and-chips editor of the task's
  /// How Long field, so a length is chosen in minutes it names, never typed as
  /// a bare number. The row shows the current length once there is one.
  private var estimateRow: some View {
    let title = String(
      localized: "task_edit.estimate", defaultValue: "Estimate", table: "Localizable",
      bundle: MobileL10n.bundle)
    return NavigationLink {
      Form { MobileTaskLengthEditor(minutesText: $draft.estimatedMinutesText) }
        .navigationTitle(title)
        #if os(iOS)
          .navigationBarTitleDisplayMode(.inline)
        #endif
    } label: {
      LabeledContent {
        if let minutes = draft.parsedEstimatedMinutes {
          Text(LorvexDurationFormat.minutes(minutes))
        }
      } label: {
        Label(title, systemImage: "hourglass")
      }
    }
    .accessibilityIdentifier("task.edit.estimate")
  }

  /// Saves with any tag typed but not yet added, so pressing Save before
  /// Return keeps it.
  private func commitPendingTagAndSave() async {
    if !pendingTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      draft.tags = MobileTagTokenField.merging(pendingTag, into: draft.tags)
      pendingTag = ""
    }
    saved = await save()
  }

  /// One schedulable-date row: a toggle that reveals a day `DatePicker` when on.
  /// The three task dates (due / planned / available-from) share this so they
  /// read and behave identically; each carries a distinct `surface.region.element`
  /// accessibility identifier off `idElement`.
  @ViewBuilder
  private func dateField(
    title: String,
    systemImage: String,
    isOn: Binding<Bool>,
    date: Binding<Date>,
    idElement: String
  ) -> some View {
    let enabled = isOn.reduceMotionAnimation(LorvexDesign.Motion.standard)
    Toggle(isOn: enabled) {
      Label(title, systemImage: systemImage)
        #if os(iOS)
          // The native switch handles its own taps and drags. Give the
          // label the rest of the row, as in the capture title toggle.
          .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
          .contentShape(Rectangle())
          .onTapGesture { enabled.wrappedValue.toggle() }
        #endif
    }
    .accessibilityIdentifier("task.edit.\(idElement).toggle")
    if isOn.wrappedValue {
      MobileDateTimeField(
        String(
          localized: "task_edit.date", defaultValue: "Date", table: "Localizable",
          bundle: MobileL10n.bundle),
        selection: date,
        displayedComponents: .date
      )
      .accessibilityIdentifier("task.edit.\(idElement).picker")
      .transition(.opacity.combined(with: .move(edge: .top)))
    }
  }
}
