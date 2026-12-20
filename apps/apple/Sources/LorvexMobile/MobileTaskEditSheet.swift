import LorvexCore
import SwiftUI

struct MobileTaskEditSheet: View {
  @Binding var draft: MobileTaskEditDraft
  let today: Date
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
        Section {
          TextField(titleLabel, text: $draft.title, axis: .vertical)
            .font(LorvexDesign.Typography.detailTitle)
            .lineLimit(1...)
            .accessibilityLabel(titleLabel)
            .focused($focusedField, equals: .title)
            .submitLabel(.next)
            .onSubmit { focusedField = .notes }
          MobilePlainTextEditor(
            text: $draft.notes,
            placeholder: String(
              localized: "task_edit.notes_placeholder", defaultValue: "Notes", table: "Localizable",
              bundle: MobileL10n.bundle),
            minHeight: draft.notes.isEmpty && focusedField != .notes ? 44 : 120
          )
          .focused($focusedField, equals: .notes)
        }

        Section {
          MobileEditPriority(selection: $draft.priority)
        } header: {
          Text(
            String(
              localized: "task_edit.priority", defaultValue: "Priority", table: "Localizable",
              bundle: MobileL10n.bundle))
        }

        Section(
          String(
            localized: "task_edit.section.planning", defaultValue: "Planning", table: "Localizable",
            bundle: MobileL10n.bundle)
        ) {
          MobileEditDay(
            title: String(
              localized: "task_edit.planned_date", defaultValue: "Planned Date",
              table: "Localizable", bundle: MobileL10n.bundle),
            systemImage: "calendar", hint: MobileTaskFieldCopy.doOnHint,
            today: today, hasDay: $draft.hasPlannedDate, date: $draft.plannedDate,
            idElement: "plannedDate")
          if draft.hasPlannedDate {
            MobileTaskTimeRows(
              time: $draft.plannedTime, day: draft.plannedDate, length: draft.parsedEstimatedMinutes)
          }
          estimateRow
          MobileEditDay(
            title: String(
              localized: "task_edit.due_date", defaultValue: "Due Date", table: "Localizable",
              bundle: MobileL10n.bundle),
            systemImage: "flag", hint: MobileTaskFieldCopy.dueHint,
            today: today, hasDay: $draft.hasDueDate, date: $draft.dueDate,
            idElement: "dueDate")
          MobileEditDay(
            title: String(
              localized: "task_edit.available_from", defaultValue: "Available From",
              table: "Localizable", bundle: MobileL10n.bundle),
            systemImage: "eye.slash", hint: MobileTaskFieldCopy.hideHint,
            today: today, hasDay: $draft.hasAvailableFrom, date: $draft.availableFrom,
            idElement: "availableFrom")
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
        Label {
          Text(title)
        } icon: {
          Image(systemName: "hourglass").foregroundStyle(.secondary)
        }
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
}

/// The field always shows its value. Opening the editor does not insert
/// today's date into the draft or clear a planned time.
private struct MobileEditDay: View {
  let title: String
  let systemImage: String
  let hint: String
  let today: Date
  @Binding var hasDay: Bool
  @Binding var date: Date
  let idElement: String
  @State private var choosing = false

  var body: some View {
    let value =
      hasDay
      ? LorvexDateFormatters.string(date, dateStyle: .medium, timeZone: .autoupdatingCurrent)
      : MobileTaskFieldCopy.noDate
    Button {
      choosing = true
    } label: {
      Label {
        MobileDateTimeLabel(title: title, value: value)
          .tint(hasDay ? LorvexDesign.Palette.accent : .secondary)
      } icon: {
        Image(systemName: systemImage).foregroundStyle(.secondary)
      }
    }
    .buttonStyle(.borderless)
    .foregroundStyle(.primary)
    .accessibilityLabel(title)
    .accessibilityValue(value)
    .listRowInsets(EdgeInsets(top: 2, leading: 20, bottom: 2, trailing: 20))
    .accessibilityHint(hint)
    .accessibilityIdentifier("task.edit.\(idElement).picker")
    .popover(isPresented: $choosing) {
      NavigationStack {
        Form {
          MobileTaskDayPicker(title: title, hint: hint, today: today, hasDay: $hasDay, date: $date) {
            choosing = false
          }
        }
        .mobileSheetTitle(title)
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button(MobileTaskFieldCopy.done) { choosing = false }
          }
        }
      }
      .frame(idealWidth: 420, idealHeight: 580)
      #if os(iOS)
        .presentationCompactAdaptation(.sheet)
        .mobileCompactEditorSheetPresentation(cardHeight: 580)
      #endif
    }
  }
}

struct MobileEditPriority: View {
  @Binding var selection: LorvexTask.Priority

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 0) { choices(stacked: false) }
      VStack(spacing: 0) { choices(stacked: true) }
    }
    .listRowInsets(
      EdgeInsets(
        top: LorvexDesign.Spacing.xs, leading: LorvexDesign.Spacing.xs,
        bottom: LorvexDesign.Spacing.xs, trailing: LorvexDesign.Spacing.xs))
  }

  @ViewBuilder
  private func choices(stacked: Bool) -> some View {
    choice(.p1, stacked: stacked)
    choice(.p2, stacked: stacked)
    choice(.p3, stacked: stacked)
  }

  private func choice(_ priority: LorvexTask.Priority, stacked: Bool) -> some View {
    let selected = selection == priority
    return Button {
      selection = priority
    } label: {
      HStack(spacing: LorvexDesign.Spacing.xs) {
        let mark = Image(systemName: "checkmark").font(.footnote.weight(.bold))
        mark.opacity(selected ? 1 : 0)
        Text(priority.localizedName)
          .font(LorvexDesign.Typography.primaryEmphasis)
          .fixedSize(horizontal: !stacked, vertical: true)
        if !stacked { mark.hidden() }
      }
      .padding(.horizontal, stacked ? LorvexDesign.Spacing.m : LorvexDesign.Spacing.xs)
      .padding(.vertical, stacked ? LorvexDesign.Spacing.s : 0)
      .frame(maxWidth: .infinity, minHeight: 44, alignment: stacked ? .leading : .center)
      .multilineTextAlignment(.leading)
      .foregroundStyle(selected ? LorvexDesign.Palette.accent : .primary)
      .background(
        selected ? LorvexDesign.Palette.selectionFill : .clear,
        in: RoundedRectangle(cornerRadius: stacked ? LorvexDesign.Radius.card : 22, style: .continuous)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(priority.localizedPhrase)
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityIdentifier("task.edit.priority.\(priority.rawValue)")
  }
}
