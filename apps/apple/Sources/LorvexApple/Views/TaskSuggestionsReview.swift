import LorvexCore
import SwiftUI

struct TaskSuggestionsReview: View {
  let cards: [TaskSuggestion]
  let lists: [LorvexList]
  let day: String?
  let timezone: String?
  let session: SuggestionReviewSession
  let commitDismissals: (Set<String>) async -> Bool
  let resolve: (String, TaskSuggestionDecision) async -> AppStore.SuggestionOutcome
  @Environment(\.dismiss) private var dismiss
  // A successful write removes the offer before calendars, widgets and
  // lists finish refreshing. Keep the clicked row in place during that
  // interval so a fitted sheet never collapses to its title while saving.
  @State private var submitting: [TaskSuggestion]?
  private var busy: Bool { submitting != nil }
  private var displayed: [TaskSuggestion] { submitting ?? cards }
  @State private var showProgress = false
  // An assistant can replace a card while this sheet is open. Only the
  // decision id identifies the version the person actually saw.
  @State var marked = Set<String>()
  private var pending: Set<String> { marked.intersection(displayed.map(\.id)) }
  @State var edits = [String: SuggestionDraftEdit]()
  @State private var requestedTask: LorvexTask.ID?
  @State private var confirmsDiscard = false
  @State private var comparisons = [String: TaskSuggestionMatch]()
  @State private var stale: TaskSuggestion?
  private var staleTitle: String? {
    guard let stale, !cards.contains(where: { $0.reviewID == stale.reviewID && $0.id != stale.id }) else { return nil }
    return stale.title
  }
  @State private var resolved = false

  // Keep typed work in this sheet only. A different card ID always
  // requires its own decision, even if the title didn't change.
  private var staleIDs: [String] {
    let pending = Set(cards.map(\.reviewID))
    return edits.compactMap { id, edit in edit.changed && !pending.contains(id) ? id : nil }.sorted()
  }

  private var hasChanges: Bool { edits.values.contains(where: \.changed) }

  var body: some View {
    VStack(spacing: 0) {
      SuggestionReviewHeader(
        total: displayed.count, count: pending.count, saving: busy && showProgress,
        close: { requestClose() }, cancel: { marked.removeAll() }, commit: dismissMarked
      )
      .disabled(busy)
      Divider()
      if !busy && staleIDs.isEmpty && (staleTitle != nil || (cards.isEmpty && !resolved)) {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          Image(systemName: "info.circle").foregroundStyle(.secondary).accessibilityHidden(true)
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
            if let staleTitle { Text(userContent: staleTitle).fontWeight(.medium).lineLimit(2) }
            Text(DeadlineCopy.stale).foregroundStyle(.secondary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, LorvexDesign.Spacing.l)
        .padding(.vertical, LorvexDesign.Spacing.m)
        .background(LorvexDesign.Palette.insetFill)
        .accessibilityElement(children: .combine)
        Divider()
      }
      ScrollViewReader { proxy in
        LorvexScrollView {
          VStack(alignment: .leading, spacing: 0) {
            if !busy {
              ForEach(staleIDs, id: \.self) { id in
                if let draft = edits[id]?.value {
                  HStack(alignment: .top, spacing: LorvexDesign.Spacing.m) {
                    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
                      Label(SuggestionRevisionCopy.stale, systemImage: "info.circle")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                      Text(userContent: draft.draft.title).font(LorvexDesign.Typography.primaryEmphasis)
                      if !draft.draft.notes.isEmpty { Text(userContent: draft.draft.notes) }
                    }
                    .textSelection(.enabled)
                    Spacer()
                    Button(
                      String(
                        localized: "common.close", defaultValue: "Close", table: "Localizable",
                        bundle: LorvexL10n.bundle)
                    ) {
                      edits[id] = nil
                      stale = nil
                      if cards.isEmpty && !hasChanges { dismiss() }
                    }
                  }
                  .padding(LorvexDesign.Spacing.m)
                  .background(
                    LorvexDesign.Palette.insetFill, in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.card)
                  )
                  .padding(.top, LorvexDesign.Spacing.m)
                }
              }
            }
            ForEach(displayed) { card in
              if card.id != displayed.first?.id { Divider() }
              Group {
                if marked.contains(card.id) {
                  MarkedSuggestionRow(title: edits[card.reviewID]?.value.draft.title ?? card.title) {
                    marked.remove(card.id)
                  }
                  .padding(.vertical, LorvexDesign.Spacing.m)
                } else {
                  suggestion(card) { decide($0, for: card) }
                    .padding(.vertical, LorvexDesign.Spacing.l)
                }
              }
              .disabled(busy)
              .id(card.reviewID)
            }
          }
          // Reserve the legacy scroller's gutter during ideal-size
          // measurement too. Otherwise wrapping one more line can make
          // an otherwise short sheet scroll by just that line.
          .frame(
            maxWidth: SuggestionReviewSession.sheetWidth - 2 * LorvexDesign.Spacing.l - SuggestionReviewSession.gutter,
            alignment: .leading
          )
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, LorvexDesign.Spacing.l)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onChange(of: Set(edits.keys)) { previous, current in
          if let opened = current.subtracting(previous).first {
            proxy.scrollTo(opened, anchor: .top)
          }
        }
      }
      if !session.added.isEmpty && !displayed.isEmpty {
        Divider()
        SuggestionReceipt(tasks: session.added, lists: lists, open: { requestClose(opening: $0) })
          .padding(.horizontal, LorvexDesign.Spacing.m)
          .padding(.vertical, LorvexDesign.Spacing.s)
          .disabled(busy)
      }
    }
    .task(id: busy) {
      showProgress = false
      guard busy else { return }
      do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
      showProgress = true
    }
    .onChange(of: displayed) { _, latest in
      marked.formIntersection(latest.map(\.id))
      for card in latest {
        guard let edit = edits[card.reviewID], edit.version != card.id else { continue }
        if edit.recovery(for: card) == nil { edits[card.reviewID] = nil }
      }
    }
    .interactiveDismissDisabled(busy || hasChanges || !pending.isEmpty)
    .alert(
      String(
        localized: "memory.composer.discard_title", defaultValue: "Discard unsaved changes?",
        table: "Localizable", bundle: LorvexL10n.bundle), isPresented: $confirmsDiscard
    ) {
      Button(
        String(
          localized: "common.cancel", defaultValue: "Cancel", table: "Localizable",
          bundle: LorvexL10n.bundle), role: .cancel
      ) { requestedTask = nil }
      Button(
        String(
          localized: "memory.composer.discard", defaultValue: "Discard", table: "Localizable",
          bundle: LorvexL10n.bundle), role: .destructive
      ) { finish() }
    }
    .onChange(of: !busy && resolved && cards.isEmpty && !hasChanges && staleTitle == nil) { _, finished in
      if finished { dismiss() }
    }
  }

  private func decide(_ decision: TaskSuggestionDecision, for card: TaskSuggestion) {
    guard !busy else { return }
    if decision == .dismiss {
      marked.insert(card.id)
      return
    }
    submitting = cards
    stale = nil
    Task { @MainActor in
      defer { submitting = nil }
      switch await resolve(card.id, decision) {
      case .added(let task):
        session.record(task)
        let list = lists.first { $0.id == task.listID }
        let message = list.map { AppStore.captureToastMessage(count: 1, listName: $0.displayName) } ?? task.title
        AccessibilityNotification.Announcement(message).post()
        fallthrough
      case .resolved:
        edits[card.reviewID] = nil
        resolved = true
      case .compare(let match): comparisons[card.id] = match
      case .stale: stale = card
      case .failed: break
      }
    }
  }

  private func dismissMarked() {
    let ids = pending
    guard !busy, !ids.isEmpty else { return }
    stale = nil
    submitting = cards
    Task { @MainActor in
      defer { submitting = nil }
      guard await commitDismissals(ids) else { return }
      marked.subtract(ids)
      edits = edits.filter { !ids.contains($0.value.version) }
      resolved = true
    }
  }

  private func requestClose(opening task: LorvexTask.ID? = nil) {
    requestedTask = task
    if hasChanges || !pending.isEmpty { confirmsDiscard = true } else { finish() }
  }

  private func finish() {
    session.openOnDismiss = requestedTask
    dismiss()
  }

  @ViewBuilder
  private func suggestion(
    _ card: TaskSuggestion, decide: @escaping (TaskSuggestionDecision) -> Void
  ) -> some View {
    switch card.action {
    case .create(let original):
      let previous = edits[card.reviewID]
      TaskSuggestionRow(
        card: card, original: original, lists: lists, day: day,
        zone: timezone.flatMap(TimeZone.init(identifier:)) ?? .autoupdatingCurrent,
        prior: previous?.recovery(for: card),
        edit: Binding(
          get: {
            guard let active = edits[card.reviewID], active.version == card.id else { return nil }
            return active.value
          },
          set: { value in
            edits[card.reviewID] = value.map {
              SuggestionDraftEdit(version: card.id, original: original, value: $0)
            }
            stale = nil
          }),
        comparison: $comparisons[card.id], decide: decide)
    case .deadline(let change):
      DeadlineSuggestionRow(
        card: card, change: change, list: lists.first { $0.id == card.listID }?.displayName,
        day: day, decide: decide)
    }
  }
}

/// A person can take the idea without taking the assistant's guesses.
/// Edits stay local to this row until Add. A sibling decision leaves them intact.
struct TaskSuggestionRow: View {
  let card: TaskSuggestion
  let original: TaskProposal
  let lists: [LorvexList]
  let day: String?
  let zone: TimeZone
  let prior: SuggestionDraftEdit?
  @Binding var edit: TaskProposal?
  @Binding var comparison: TaskSuggestionMatch?
  let decide: (TaskSuggestionDecision) -> Void
  @FocusState private var writingTitle: Bool
  @State private var reminderCheck = Date()
  private var reminders: SuggestionReminderReview {
    SuggestionReminderReview(value.reminders, now: reminderCheck)
  }
  private var value: TaskProposal { edit ?? original }
  private var editedProposal: Binding<TaskProposal> {
    Binding(get: { value }, set: { edit = $0 })
  }
  private var task: TaskCreateDraft { value.draft }

  private var existing: TaskSuggestionMatch? {
    if let comparison { return comparison }
    let initial = original.draft
    guard task.title == initial.title, task.listID == initial.listID,
      task.plannedDate == initial.plannedDate, task.plannedTime == initial.plannedTime,
      task.dueDate == initial.dueDate,
      task.recurrence == initial.recurrence
    else { return nil }
    return card.match
  }

  private var listName: String? {
    lists.first { $0.id == task.listID }?.displayName
  }

  private var needsReview: Bool {
    !task.notes.isEmpty || !value.checklist.isEmpty || !(task.dependsOn ?? []).isEmpty
      || task.recurrence != nil || !value.reminders.isEmpty || task.availableFrom != nil
      || !(task.tags ?? []).isEmpty || listName == nil || isPast
  }

  private var isPast: Bool {
    guard let day else { return false }
    return [task.plannedDate, task.dueDate].compactMap { $0 }
      .contains { LorvexDateFormatters.ymdUTC.string(from: $0) < day }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
      HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.m) {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
          if edit != nil {
            TextField(
              String(
                localized: "tasks.column.title", defaultValue: "Title", table: "Localizable",
                bundle: LorvexL10n.bundle), text: editedProposal.draft.title, axis: .vertical
            )
            .textFieldStyle(.plain)
            .font(LorvexDesign.Typography.detailTitle)
            .focused($writingTitle)
            .padding(LorvexDesign.Spacing.s)
            .workspaceWritingSurface(focused: writingTitle)
          } else {
            Text(userContent: card.title).font(LorvexDesign.Typography.primaryEmphasis)
          }
          if edit == nil && !needsReview && prior == nil {
            let label = String(
              localized: "common.edit", defaultValue: "Edit", table: "Localizable",
              bundle: LorvexL10n.bundle)
            Button {
              edit = original
            } label: {
              InspectorActionChip(systemImage: "pencil", title: nil).fixedSize()
            }
            .buttonStyle(.plain).accessibilityLabel(label).help(label)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if edit == nil && existing == nil && prior == nil {
          Button(TodayCalmCopy.dismissSuggestion) { decide(.dismiss) }
            .buttonStyle(WorkspaceToolbarButtonStyle())
            .accessibilityIdentifier("today.suggestions.dismiss")
          if needsReview {
            reviewButton.frame(minWidth: 68, alignment: .trailing)
          } else {
            addButton.frame(minWidth: 68, alignment: .trailing)
          }
        }
      }
      HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.s) {
        if card.revisedOn != nil {
          Label(SuggestionRevisionCopy.updated, systemImage: "arrow.triangle.2.circlepath")
            .foregroundStyle(LorvexDesign.Palette.accent)
            .fixedSize()
        }
        Text(userContent: card.context(day: day)).foregroundStyle(.secondary)
      }
      .font(LorvexDesign.Typography.secondaryText)
      if edit != nil {
        TaskSuggestionEditor(
          proposal: editedProposal, original: original, card: card, lists: lists, zone: zone,
          reminders: reminders)
        if let existing { comparisonRow(existing) }
        HStack {
          if existing != nil {
            Button(SuggestionMatchCopy.keep) { decide(.dismiss) }
              .buttonStyle(.plain).foregroundStyle(.secondary)
          }
          Spacer()
          Button(
            String(
              localized: "common.cancel", defaultValue: "Cancel", table: "Localizable",
              bundle: LorvexL10n.bundle)
          ) { edit = nil }
          .buttonStyle(WorkspaceToolbarButtonStyle())
          addButton
            .disabled(
              task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || listName == nil
                || !reminders.problems.isEmpty)
        }
      } else {
        HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.xs) {
          Image(systemName: "tray").accessibilityHidden(true)
          Text(userContent: metadata)
        }
        .foregroundStyle(isPast ? LorvexDesign.Palette.textTint(LorvexDesign.Palette.warning) : .secondary)
        if let rule = task.recurrence {
          Label(rule.localizedDisplaySummary(anchorDay: task.dueDate), systemImage: "repeat")
            .foregroundStyle(LorvexDesign.Palette.accent)
        }
        ForEach(value.reminders.indices, id: \.self) { i in
          let date = value.reminders[i]
          Label(LorvexDateFormatters.dayAndClockTime(date, timeZone: zone), systemImage: "bell")
            .foregroundStyle(
              reminders.problems[i] != nil ? LorvexDesign.Palette.textTint(LorvexDesign.Palette.warning) : .secondary)
        }
        if !value.checklist.isEmpty {
          HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.sm) {
            Image(systemName: "checklist").accessibilityHidden(true)
            Text(userContent: value.checklist.prefix(3).joined(separator: "  ·  "))
              .lineLimit(2)
            if value.checklist.count > 3 {
              Text(verbatim: "+\(value.checklist.count - 3)").fixedSize()
            }
          }
          .foregroundStyle(.secondary)
        }
        if let prior {
          SuggestionRevisionDecision(changes: prior, lists: lists, zone: zone) { edit = $0 }
        } else if let existing {
          comparisonRow(existing)
          HStack {
            Spacer()
            Button(SuggestionMatchCopy.keep) { decide(.dismiss) }
              .buttonStyle(WorkspaceToolbarButtonStyle())
              .accessibilityIdentifier("today.suggestions.dismiss")
            if needsReview { reviewButton } else { addButton }
          }
        }
      }
    }
    .task(id: value.reminders) {
      await SuggestionReminderReview.observe(value.reminders) { reminderCheck = $0 }
    }
    .onChange(of: edit) { comparison = nil }
    .font(LorvexDesign.Typography.secondaryText)
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityElement(children: .contain)
  }

  private func comparisonRow(_ match: TaskSuggestionMatch) -> some View {
    TaskSuggestionMatchRow(
      match: match, list: lists.first { $0.id == match.listID }?.displayName,
      showFrequency: task.recurrence != nil)
  }

  private var reviewButton: some View {
    Button {
      edit = original
    } label: {
      InspectorActionChip(
        systemImage: "pencil",
        title: String(
          localized: "today.task_suggestions.review", defaultValue: "Review", table: "Localizable",
          bundle: LorvexL10n.bundle)
      ).fixedSize()
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("today.suggestions.review")
  }

  private var addButton: some View {
    Button {
      if let existing {
        decide(.addSeparately(edit, confirming: existing))
      } else {
        decide(edit.map(TaskSuggestionDecision.edited) ?? .accept)
      }
    } label: {
      InspectorActionChip(
        systemImage: "plus", title: existing == nil ? TodayCalmCopy.addTask : SuggestionMatchCopy.separate,
        isPrimary: edit != nil
      ).fixedSize()
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("today.suggestions.add")
  }

  private var metadata: String {
    var parts = [
      listName
        ?? String(
          localized: "task_detail.dependencies.unavailable", defaultValue: "Unavailable",
          table: "Localizable", bundle: LorvexL10n.bundle)
    ]
    if let planned = task.plannedDate {
      parts.append(LorvexDateFormatters.string(planned, template: "yMMMd", timeZone: .gmt))
      if let time = task.plannedTime {
        parts.append(TodayCalmCopy.timeRange(start: time.lowerBound, end: time.upperBound))
      }
    }
    if let due = task.dueDate, task.recurrence == nil || task.plannedDate != due {
      parts.append(
        TaskDetailSentenceCopy.addDue + " " + LorvexDateFormatters.string(due, template: "yMMMd", timeZone: .gmt))
    } else if task.plannedDate == nil {
      parts.append(
        String(
          localized: "task_detail.picker.no_date", defaultValue: "No Date", table: "Localizable",
          bundle: LorvexL10n.bundle))
    }
    if let estimate = LorvexTaskFieldChoices.estimateLabel(
      minutes: task.estimatedMinutes, scheduledMinutes: task.plannedTime?.count)
    {
      parts.append(estimate)
    }
    if task.priority != .p2 { parts.append(task.priority.localizedPhrase) }
    return parts.joined(separator: "  ·  ")
  }
}

extension TaskSuggestion {
  func context(day: String?) -> String {
    guard let key = revisedOn ?? offeredOn, key != day, let date = LorvexDateFormatters.utcMidnight(ofDayKey: key)
    else { return reason }
    return LorvexDateFormatters.string(date, template: "MMMd", timeZone: .gmt) + " · " + reason
  }
}
