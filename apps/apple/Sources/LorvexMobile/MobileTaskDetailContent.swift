import LorvexCore
import LorvexMarkdownUI
import SwiftUI

/// A task's detail: the title, actions, notes and the task's fields with an
/// Add Detail menu for the rest, the tasks it depends on, assistant context,
/// the checklist and reminders when it has any, and assistant handoff.
///
/// Everything is edited where it stands: the circle completes or reopens the
/// task, a tap on the title or the notes edits them, and each field opens its
/// own editor. As a screen of its own the page's bar holds a More menu, which
/// gives way to Done while the person writes, and the task's title once the
/// headline has scrolled under it. A split's pane has them beside the title.
///
/// `actions` receives whether a task the detail's task waits on is still
/// unfinished (``LorvexTask/isHeldUp(by:)``), judged from the same resolved
/// tasks the Waits On rows show. A nil answer means the read is still pending.
struct MobileTaskDetailContent<Actions: View>: View {
  let task: LorvexTask
  let suggestedTime: Range<Int>?
  let timeZone: TimeZone
  /// The product's logical today, `yyyy-MM-dd`, which the reminders' days
  /// are named relative to.
  let logicalDay: String
  let toggleChecklistItem: ((TaskChecklistItem) async -> Void)?
  let addChecklistItem: ((String) async -> Bool)?
  let editChecklistItem: ((TaskChecklistItem) -> Void)?
  let removeChecklistItem: ((TaskChecklistItem) async -> Void)?
  let notificationsDenied: Bool
  let addReminder: ((Date) async throws -> Void)?
  let removeReminder: ((TaskReminder) async -> Void)?
  let resolveDependencyTasks: (([LorvexTask.ID]) async -> [LorvexTask])?
  /// Changes whenever the store's task data may have changed, which reads
  /// the tasks this task waits on again.
  let dependencyRefreshKey: UInt64
  let dependencyLists: [LorvexList]
  let toggleDependency: ((LorvexTask) async -> Void)?
  let isDependencyMutating: (LorvexTask.ID) -> Bool
  /// The task's fields, whose rows and Add menu open one field each through
  /// `editField`.
  let properties: MobileTaskProperties
  let delegate: (LorvexTaskDelegationAction) async -> Void
  let listName: String?
  let editField: (MobileTaskField) -> Void
  let isMutating: Bool
  let complete: () async -> Void
  let reopen: () async -> Void
  let saveTitle: (String) async -> Bool
  let saveNotes: (String) async -> Bool
  let writing: MobileOpenWriting
  let cancel: () async -> Void
  let cancelRecurring: (RecurringTaskCancelScope) async -> Void
  let deleteTask: () async -> Void
  @ViewBuilder let actions: (_ isHeldUp: Bool?) -> Actions
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.mobileDetailPresentation) private var presentation

  // A task with no checklist or reminders shows neither section; the Add
  // Detail menu unfolds the section with its composer open. A section that
  // has items keeps an "Add …" row for the next one.
  @State private var isComposingChecklistItem = false
  // List can reuse the composer rows when another reminder is added.
  // Each opening owns an independent save and any failure it reports.
  @State private var reminderSubmission: MobileReminderSubmission?
  private var isComposingReminder: Bool { reminderSubmission != nil }
  @State private var noteEntry: MobileTaskNotesSection.Entry?
  @FocusState private var writingTitle: Bool
  @State private var writingNotes = false
  /// Observe the keyboard outside the scroll reader. On iOS 26 a focus
  /// read only inside the closure can leave More in place of Done.
  @State private var isWriting = false
  @State private var isConfirmingDelete = false
  @State private var isChoosingCancelScope = false
  /// The tasks this task waits on, as the Waits On section last resolved them.
  @State private var resolution: TaskDependencyResolution?

  private var dependencyKey: TaskDependencyResolution.Key {
    .init(taskID: task.id, dependsOn: task.dependsOn, revision: dependencyRefreshKey)
  }

  private var dependencies: [LorvexTask]? {
    guard resolveDependencyTasks != nil, !task.dependsOn.isEmpty else { return [] }
    return resolution?.tasks(for: dependencyKey)
  }

  init(
    task: LorvexTask,
    suggestedTime: Range<Int>? = nil,
    timeZone: TimeZone = .autoupdatingCurrent,
    logicalDay: String,
    toggleChecklistItem: ((TaskChecklistItem) async -> Void)? = nil,
    addChecklistItem: ((String) async -> Bool)? = nil,
    editChecklistItem: ((TaskChecklistItem) -> Void)? = nil,
    removeChecklistItem: ((TaskChecklistItem) async -> Void)? = nil,
    notificationsDenied: Bool = false,
    addReminder: ((Date) async throws -> Void)? = nil,
    removeReminder: ((TaskReminder) async -> Void)? = nil,
    resolveDependencyTasks: (([LorvexTask.ID]) async -> [LorvexTask])? = nil,
    dependencyRefreshKey: UInt64 = 0,
    dependencyLists: [LorvexList] = [],
    toggleDependency: ((LorvexTask) async -> Void)? = nil,
    isDependencyMutating: @escaping (LorvexTask.ID) -> Bool = { _ in false },
    properties: MobileTaskProperties,
    delegate: @escaping (LorvexTaskDelegationAction) async -> Void,
    listName: String?,
    editField: @escaping (MobileTaskField) -> Void,
    isMutating: Bool,
    complete: @escaping () async -> Void,
    reopen: @escaping () async -> Void,
    saveTitle: @escaping (String) async -> Bool,
    saveNotes: @escaping (String) async -> Bool,
    writing: MobileOpenWriting,
    cancel: @escaping () async -> Void,
    cancelRecurring: @escaping (RecurringTaskCancelScope) async -> Void,
    deleteTask: @escaping () async -> Void,
    @ViewBuilder actions: @escaping (_ isHeldUp: Bool?) -> Actions
  ) {
    self.task = task
    self.suggestedTime = suggestedTime
    self.timeZone = timeZone
    self.logicalDay = logicalDay
    self.toggleChecklistItem = toggleChecklistItem
    self.addChecklistItem = addChecklistItem
    self.editChecklistItem = editChecklistItem
    self.removeChecklistItem = removeChecklistItem
    self.notificationsDenied = notificationsDenied
    self.addReminder = addReminder
    self.removeReminder = removeReminder
    self.resolveDependencyTasks = resolveDependencyTasks
    self.dependencyRefreshKey = dependencyRefreshKey
    self.dependencyLists = dependencyLists
    self.toggleDependency = toggleDependency
    self.isDependencyMutating = isDependencyMutating
    self.properties = properties
    self.delegate = delegate
    self.listName = listName
    self.editField = editField
    self.isMutating = isMutating
    self.complete = complete
    self.reopen = reopen
    self.saveTitle = saveTitle
    self.saveNotes = saveNotes
    self.writing = writing
    self.cancel = cancel
    self.cancelRecurring = cancelRecurring
    self.deleteTask = deleteTask
    self.actions = actions
  }

  var body: some View {
    ScrollViewReader { scroll in
      detailList
        .onChange(of: isComposingChecklistItem) { _, open in
          if open { reveal(.checklist, in: scroll) }
        }
        .onChange(of: isComposingReminder) { _, open in
          if open { reveal(.reminder, in: scroll) }
        }
    }
    .onChange(of: writingTitle || writingNotes) { _, active in isWriting = active }
    // Start is visible even when the dependency rows are far below the fold.
    // Read from the detail itself, and discard late results after a change.
    .task(id: dependencyKey) {
      let key = dependencyKey
      guard let resolveDependencyTasks, !key.dependsOn.isEmpty else {
        resolution = nil
        return
      }
      let tasks = await resolveDependencyTasks(key.dependsOn)
      guard !Task.isCancelled else { return }
      resolution = TaskDependencyResolution(key: key, tasks: tasks)
    }
  }

  private func reveal(_ row: MobileTaskComposerAnchor, in scroll: ScrollViewProxy) {
    lorvexAnimated(LorvexDesign.Motion.standard) { scroll.scrollTo(row, anchor: .center) }
  }

  private var detailList: some View {
    List {
      Section {
        titleAndControls
          // Inset grouped lists clip even transparent rows to their rounded ends.
          .padding(LorvexDesign.Spacing.s)
          .listRowInsets(EdgeInsets())
          .listRowBackground(Color.clear)
      }
      .mobileListSectionSpacing(handoff == nil ? LorvexDesign.Spacing.xs : LorvexDesign.Spacing.m)
      if let handoff { handoffSection(handoff) }
      actions(dependencies.map { task.isHeldUp(by: $0) })
      MobileTaskDependenciesSection(
        task: task,
        resolvedDependencies: dependencies,
        lists: dependencyLists,
        edit: { editField(.waitsOn) },
        isMutating: isMutating,
        toggleDependency: toggleDependency,
        isDependencyMutating: isDependencyMutating)
      if checklistLeads { checklistSection }
      if !task.notes.isEmpty || noteEntry != nil {
        MobileTaskNotesSection(
          notes: task.notes, of: task.id, entry: $noteEntry, focus: $writingNotes, writing: writing,
          save: saveNotes)
      }
      MobileTaskPropertiesSection(
        properties: properties,
        edit: editField,
        addNotes: !task.notes.isEmpty || noteEntry != nil ? nil : { noteEntry = .init() },
        addChecklist: showsChecklist || addChecklistItem == nil
          ? nil : { setComposingChecklistItem(true) },
        addReminder: showsReminders || addReminder == nil
          ? nil : { setComposingReminder(true) })
      if !leadsWithReply, let notes = assistantNotes {
        Section {
          assistantText(notes)
        } header: {
          Text(MobileTaskPropertyCopy.assistantContext)
            .foregroundStyle(Color.primary.opacity(0.72))
        }
      }
      if showsChecklist, !checklistLeads {
        checklistSection
      }
      if showsReminders {
        Section {
          ForEach(task.reminders) { reminder in
            MobileReminderRow(
              reminder: reminder,
              logicalDay: logicalDay,
              timeZone: timeZone,
              removeReminder: removeReminder
            )
            .accessibilityIdentifier("task.detail.reminders.saved.\(reminder.id)")
          }
          if let addReminder {
            if let submission = reminderSubmission {
              MobileReminderComposerRow(
                timeZone: timeZone,
                submission: submission,
                dismiss: {
                  if reminderSubmission === submission { setComposingReminder(false) }
                },
                addReminder: addReminder
              )
              .disabled(isMutating)
            } else {
              addRow(
                String(
                  localized: "reminder.add", defaultValue: "Add Reminder",
                  table: "Localizable", bundle: MobileL10n.bundle),
                accessibilityIdentifier: "task.detail.reminders.add"
              ) { setComposingReminder(true) }
            }
          }
        } header: {
          let heading = Text(
            String(
              localized: "task_detail.section.reminders", defaultValue: "Reminders",
              table: "Localizable", bundle: MobileL10n.bundle)
          )
          .foregroundStyle(Color.primary.opacity(0.72))
          if isComposingReminder {
            let cancel = Button(
              String(
                localized: "common.cancel", defaultValue: "Cancel", table: "Localizable",
                bundle: MobileL10n.bundle)
            ) { setComposingReminder(false) }
            .font(LorvexDesign.Typography.secondaryText)
            .foregroundStyle(LorvexDesign.Palette.accent)
            .textCase(nil)
            .disabled(isMutating || reminderSubmission?.pending == true)
            .accessibilityIdentifier("task.detail.reminders.cancel")
            ViewThatFits(in: .horizontal) {
              HStack(alignment: .firstTextBaseline) {
                heading.fixedSize()
                Spacer()
                cancel.fixedSize()
              }
              VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
                heading
                cancel
              }
              .fixedSize(horizontal: false, vertical: true)
            }
          } else {
            heading
          }
        } footer: {
          if notificationsDenied, !task.reminders.isEmpty, !isComposingReminder {
            MobileReminderPermissionNotice()
          }
        }
      }
      if handoff == nil, !LorvexTaskDelegationAction.available(for: task).isEmpty {
        Section { delegationActions }
      }
    }
    .mobileListSectionSpacing(LorvexDesign.Spacing.l)
    #if os(iOS)
      .contentMargins(.top, LorvexDesign.Spacing.m, for: .scrollContent)
    #endif
    #if DEBUG
      .onAppear {
        // Dev/QA only: the `lorvex://firsttask/compose/…` screenshot hook unfolds
        // one composer so its expanded state can be captured without a tap.
        switch MobileTaskDetailDebugState.takeInitialComposer() {
        case .checklist?: isComposingChecklistItem = true
        case .reminder?: reminderSubmission = MobileReminderSubmission()
        case .notes?: noteEntry = .init()
        case nil: break
        }
      }
    #endif
    .mobileDetailScreenChrome(title: task.title) {
      ToolbarItem(placement: .primaryAction) { barAction }
    }
  }

  private var titleAndControls: some View {
    HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.m) {
      MobileTaskCompletionCircle(
        task: task, isMutating: isMutating, complete: complete, reopen: reopen, font: .title2
      )
      .accessibilityIdentifier(task.status.isResolved ? "task.detail.reopen" : "task.detail.complete")
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        MobileTaskTitleField(task: task, focus: $writingTitle, writing: writing, save: saveTitle)
        if let suggestedTime {
          let range = lorvexClockRangeLabel(
            startMinutes: suggestedTime.lowerBound, endMinutes: suggestedTime.upperBound)
          detailChip(
            MobileTodayCalmCopy.suggestionTitle + " · " + MobileCaptureCopy.today + " " + range, systemImage: "clock",
            tint: .accentColor
          )
          .accessibilityIdentifier("task.detail.suggestedTime")
        }
        if let statusChip {
          detailChip(statusChip.text, systemImage: statusChip.icon, tint: statusChip.tint)
        }
      }
      if presentation == .pane {
        MobileDetailPaneActions { barAction }
      }
    }
  }

  /// More, or Done while the title or the notes hold the keyboard.
  @ViewBuilder private var barAction: some View {
    if isWriting {
      Button(MobileTaskFieldCopy.done) {
        writingTitle = false
        writingNotes = false
      }
      .mobileProminentToolbarButtonStyle()
      .accessibilityIdentifier("task.detail.writing.done")
    } else {
      moreMenu
    }
  }

  private var checklistLeads: Bool {
    task.status == .inProgress && showsChecklist
  }

  private var checklistSection: some View {
    Section {
      MobileTaskChecklistRows(
        task: task, isMutating: isMutating, toggle: toggleChecklistItem, edit: editChecklistItem,
        remove: removeChecklistItem
      )
      .id(task.id)
      if let addChecklistItem {
        if isComposingChecklistItem {
          MobileChecklistComposerRow(
            addChecklistItem: addChecklistItem,
            dismiss: { setComposingChecklistItem(false) }
          )
          .id(MobileTaskComposerAnchor.checklist)
        } else {
          addRow(
            String(
              localized: "checklist.add", defaultValue: "Add Checklist Item",
              table: "Localizable", bundle: MobileL10n.bundle),
            accessibilityIdentifier: "task.detail.checklist.add"
          ) { setComposingChecklistItem(true) }
        }
      }
    } header: {
      HStack(spacing: LorvexDesign.Spacing.s) {
        Text(MobileTaskPropertyCopy.checklist)
          .fixedSize(horizontal: false, vertical: true)
        if !task.checklistItems.isEmpty {
          let total = task.checklistItems.count
          let done = task.checklistItems.count { $0.completedAt != nil }
          Spacer(minLength: 0)
          if !dynamicTypeSize.isAccessibilitySize {
            LorvexProgressBar(value: Double(done) / Double(total))
              .frame(maxWidth: 68)
              .accessibilityHidden(true)
          }
          Text("\(done)/\(total)")
            .monospacedDigit()
            .fixedSize()
            .accessibilityIdentifier("task.detail.checklist.count")
        }
      }
      .foregroundStyle(Color.primary.opacity(0.72))
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isHeader)
    }
  }

  private var showsChecklist: Bool {
    !task.checklistItems.isEmpty || isComposingChecklistItem
  }

  private var showsReminders: Bool {
    !task.reminders.isEmpty || isComposingReminder
  }

  private var moreMenu: some View {
    Menu {
      shareActions
      Divider()
      if task.status != .completed && task.status != .cancelled {
        Button(role: .destructive) {
          if task.cancelAsksForScope {
            isChoosingCancelScope = true
          } else {
            Task { await cancel() }
          }
        } label: {
          Label(
            String(
              localized: "task_detail.actions.cancel_task", defaultValue: "Cancel Task",
              table: "Localizable", bundle: MobileL10n.bundle), systemImage: "xmark.circle")
        }
        .disabled(isMutating)
        .accessibilityIdentifier("task.detail.cancel")
      }
      Button(role: .destructive) {
        isConfirmingDelete = true
      } label: {
        Label(MobileTaskDeleteCopy.action, systemImage: "trash")
      }
      .disabled(isMutating)
      .accessibilityIdentifier("task.detail.delete")
    } label: {
      Label(
        String(localized: "common.more", defaultValue: "More", table: "Localizable", bundle: MobileL10n.bundle),
        systemImage: "ellipsis")
    }
    .accessibilityIdentifier("task.detail.more")
    .mobileRecurringCancelDialog(isPresented: $isChoosingCancelScope) { scope in
      Task { await cancelRecurring(scope) }
    }
    .mobileDeleteConfirmation(
      isPresented: $isConfirmingDelete, title: MobileTaskDeleteCopy.title(for: task),
      message: MobileTaskDeleteCopy.message, confirmTitle: MobileTaskDeleteCopy.confirm
    ) { Task { await deleteTask() } }
  }

  @ViewBuilder private var shareActions: some View {
    ShareLink(item: MobileShareText.task(task, listName: listName, logicalDay: logicalDay)) {
      Label(
        String(
          localized: "common.share", defaultValue: "Share", table: "Localizable",
          bundle: MobileL10n.bundle), systemImage: "square.and.arrow.up")
    }
    .accessibilityIdentifier("task.detail.share")
    if LorvexTaskShareText.hasAssistantContext(task) {
      ShareLink(
        item: MobileShareText.task(
          task, listName: listName, logicalDay: logicalDay, includingAssistantContext: true)
      ) {
        Label(
          String(
            localized: "task.share.with_context", defaultValue: "Share with Assistant Context",
            table: "Localizable", bundle: MobileL10n.bundle),
          systemImage: "square.and.arrow.up")
      }
      .accessibilityIdentifier("task.detail.shareWithContext")
    }
  }

  // MARK: Composer rows

  private func addRow(
    _ title: String, accessibilityIdentifier: String, expand: @escaping () -> Void
  ) -> some View {
    Button(action: expand) {
      Label(title, systemImage: "plus.circle.fill")
    }
    .accessibilityIdentifier(accessibilityIdentifier)
  }

  private func setComposingChecklistItem(_ isComposing: Bool) {
    lorvexAnimated(LorvexDesign.Motion.standard) { isComposingChecklistItem = isComposing }
  }

  private func setComposingReminder(_ isComposing: Bool) {
    lorvexAnimated(LorvexDesign.Motion.standard) {
      reminderSubmission = isComposing ? MobileReminderSubmission() : nil
    }
  }

  private var handoff: LorvexTaskDelegationMarker? { LorvexTaskDelegationMarker(task: task) }
  private var leadsWithReply: Bool { handoff == .assistantReplied }

  private var delegationActions: some View {
    MobileTaskDelegationActions(task: task, isMutating: isMutating, delegate: delegate)
  }

  private var assistantNotes: String? {
    guard let text = task.aiNotes, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    return text
  }

  /// Keep the original request and the assistant's text apart. Returning
  /// a task need not replace its notes, so never label them a new message.
  /// An earlier reply stays with the other notes during a follow-up.
  private func handoffSection(_ marker: LorvexTaskDelegationMarker) -> some View {
    Section {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
        if marker == .withAssistant {
          ViewThatFits(in: .horizontal) {
            if !dynamicTypeSize.isAccessibilitySize {
              HStack(spacing: LorvexDesign.Spacing.m) {
                markerLabel(marker).fixedSize()
                Spacer(minLength: 0)
                delegationActions.fixedSize()
              }
            }
            VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
              markerLabel(marker)
              delegationActions
            }
          }
        } else {
          markerLabel(marker)
        }
        if let request = task.visibleHandoffRequest {
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
            Text(
              String(
                localized: "task.delegation.your_request", defaultValue: "Your request",
                table: "Localizable", bundle: MobileL10n.bundle)
            )
            .font(LorvexDesign.Typography.tertiaryText.weight(.medium))
            .foregroundStyle(.secondary)
            Text(userContent: request)
              .fixedSize(horizontal: false, vertical: true)
              .textSelection(.enabled)
              .accessibilityIdentifier("task.detail.handoffRequest")
          }
        }
        if leadsWithReply, let notes = assistantNotes {
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
            // Beside a request the two texts need telling apart. Alone, the
            // section's own heading already says whose words these are.
            if task.visibleHandoffRequest != nil {
              Text(MobileTaskPropertyCopy.assistantContext)
                .font(LorvexDesign.Typography.tertiaryText.weight(.medium))
                .foregroundStyle(.secondary)
            }
            assistantText(notes)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if leadsWithReply { delegationActions }
    }
    .mobileListSectionSpacing(LorvexDesign.Spacing.s)
  }

  private func markerLabel(_ marker: LorvexTaskDelegationMarker) -> some View {
    Label {
      Text(MobileTaskDisplayText.delegation(marker))
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: LorvexTaskDelegationMarker.systemImage).foregroundStyle(marker.tint)
    }
    .labelStyle(.titleAndIcon)
    .font(LorvexDesign.Typography.secondaryText.weight(.semibold))
    .accessibilityAddTraits(.isHeader)
    .accessibilityIdentifier("task.detail.delegation")
  }

  private func assistantText(_ aiNotes: String) -> some View {
    MarkdownSourceView(
      aiNotes,
      taskItemAccessibility: .init(
        completedFormat: String(
          localized: "markdown.task.completed_a11y", defaultValue: "Completed: %@",
          table: "Localizable", bundle: MobileL10n.bundle),
        todoFormat: String(
          localized: "markdown.task.todo_a11y", defaultValue: "To do: %@",
          table: "Localizable", bundle: MobileL10n.bundle))
    )
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func detailChip(_ text: String, systemImage: String, tint: Color) -> some View {
    // An explicit HStack, not a `Label`: a bare `Label` placed by the custom
    // `LorvexFlowLayout` renders icon-only (it still reports the title's width,
    // so the capsule looks padded but the text never draws).
    HStack(spacing: LorvexDesign.Spacing.xs) {
      Image(systemName: systemImage)
        .imageScale(.small)
        .accessibilityHidden(true)
      Text(text)
        .foregroundStyle(Color.primary.opacity(0.82))
        .fixedSize(horizontal: false, vertical: true)
    }
    .font(LorvexDesign.Typography.tertiaryText.weight(.medium))
    .foregroundStyle(tint)
    .padding(.horizontal, LorvexDesign.Spacing.s)
    .padding(.vertical, LorvexDesign.Spacing.xs)
    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.m, style: .continuous))
  }

  private var statusChip: (text: String, icon: String, tint: Color)? {
    switch task.status {
    case .open:
      return nil
    case .inProgress:
      return (LorvexTask.Status.inProgress.localizedName, "play.fill", Color.accentColor)
    case .completed:
      return (
        task.completionLabel(timeZone: timeZone) ?? LorvexTask.Status.completed.localizedName,
        "checkmark.circle.fill", LorvexDesign.Palette.done
      )
    case .cancelled:
      return (LorvexTask.Status.cancelled.localizedName, "xmark.circle.fill", Color.secondary)
    case .someday:
      return (LorvexTask.Status.someday.localizedName, "moon.zzz.fill", LorvexDesign.Palette.someday)
    }
  }
}
