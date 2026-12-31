import LorvexCore
import SwiftUI

struct MobileStoreTaskDetailView: View {
  @State private var handoffTask: LorvexTask?
  @State private var isEditingRecurrence = false
  @State private var editingStep: TaskChecklistItem?
  /// The field being edited from its property row or the Add menu, with a
  /// draft opened from the task for that one field.
  @State private var editingField: MobileTaskField?
  @Environment(\.dismiss) private var dismiss

  @Bindable var store: MobileStore
  let task: LorvexTask
  let isMutating: Bool
  let saveEditDraft: (MobileTaskEditDraft) async -> Bool
  let actions: MobileTaskRowActions
  let reopen: () async -> Void
  let markSomeday: () async -> Void
  let toggleChecklistItem: (TaskChecklistItem) async -> Void
  let addChecklistItem: (String) async -> Bool
  let removeChecklistItem: (TaskChecklistItem) async -> Bool
  let addReminder: (Date) async throws -> Void
  let removeReminder: (TaskReminder) async -> Bool
  let cancel: () async -> Void
  let cancelRecurring: (RecurringTaskCancelScope) async -> Void
  let tagSuggestions: [String]
  let searchDependencyCandidates: (String, Set<LorvexTask.ID>) async -> [LorvexTask]
  let resolveDependencyTasks: ([LorvexTask.ID]) async -> [LorvexTask]

  var body: some View {
    MobileTaskDetailContent(
      task: task,
      suggestedTime: store.proposedDayTimes?.suggestedTime(for: task, on: store.logicalTodayString),
      timeZone: store.logicalTimeZone,
      logicalDay: store.logicalTodayString,
      toggleChecklistItem: toggleChecklistItem,
      addChecklistItem: addChecklistItem,
      editChecklistItem: { editingStep = $0 },
      removeChecklistItem: { item in _ = await removeChecklistItem(item) },
      notificationsDenied: !task.reminders.isEmpty && store.lastTaskReminderScheduleReport.status == .permissionDenied,
      addReminder: addReminder,
      removeReminder: { reminder in _ = await removeReminder(reminder) },
      resolveDependencyTasks: resolveDependencyTasks,
      dependencyRefreshKey: store.taskWorkspaceRevision,
      dependencyLists: store.lists?.lists ?? [],
      toggleDependency: { dependency in _ = await store.toggleTaskCompletion(dependency) },
      isDependencyMutating: { store.taskIsMutating($0) },
      properties: MobileTaskProperties(task: task, listName: listName, logicalDay: store.logicalTodayString),
      delegate: { action in
        // The assistant is handed what the page says, and the review checks it against the task.
        guard await store.openWriting.save(for: task.id) else { return }
        let task = store.resolveTask(task.id) ?? task
        if action == .handToAssistant {
          handoffTask = task
        } else {
          await actions.delegate(action, task)
        }
      },
      listName: listName,
      editField: edit,
      isMutating: isMutating, complete: actions.complete, reopen: reopen,
      saveTitle: { title in await store.saveTaskWriting(task) { $0.title = title } },
      saveNotes: { notes in await store.saveTaskWriting(task) { $0.notes = notes } },
      writing: store.openWriting,
      cancel: cancel, cancelRecurring: cancelRecurring,
      // The page pops before the task leaves the lists, so it slides away
      // intact and its row then disappears from the list beneath it. A split's
      // pane has nothing to pop; the eviction empties it. A failure surfaces
      // as the store's error.
      deleteTask: {
        dismiss()
        await store.permanentlyDeleteTask(task.id)
      }
    ) { isHeldUp in
      MobileTaskActionSection(
        task: task,
        isMutating: isMutating,
        isHeldUp: isHeldUp,
        actions: actions,
        markSomeday: markSomeday,
        moveToOpen: reopen
      )
    }
    .sheet(item: $handoffTask) { reviewed in
      TaskHandoffSheet(
        task: reviewed, action: MobileTaskActionCopy.delegationAction(.handToAssistant),
        requestLabel: String(
          localized: "task.delegation.your_request", defaultValue: "Your request",
          table: "Localizable", bundle: MobileL10n.bundle),
        contextLabel: MobileTaskPropertyCopy.assistantContext
      ) {
        request, committed in
        await store.handOffReviewedTask(reviewed, request: request, onCommitted: committed)
      }
      .mobileSheetErrorAlert()
      .mobileCompactEditorSheetPresentation(
        cardHeight: HandoffReference(reviewed) == nil ? 310 : 410, allowsExpansion: false)
    }
    .sheet(item: $editingStep) { step in
      MobileChecklistEditor(item: step, text: step.text) { text in
        await store.updateChecklistItem(step, text: text)
      }
    }
    .sheet(item: $editingField) { field in
      MobileTaskFieldEditor(
        field: field,
        draft: store.taskEditDraft(for: task),
        lists: store.lists?.lists ?? [],
        currentListID: task.listID,
        today: store.logicalTodayPickerDate,
        tagSuggestions: tagSuggestions,
        searchDependencyCandidates: searchDependencyCandidates,
        resolveDependencyTasks: resolveDependencyTasks,
        isSaving: isMutating,
        save: { draft in
          if await saveEditDraft(draft) { editingField = nil }
        },
        moveToList: { listID in
          if await store.moveTasks([task.id], toListID: listID) { editingField = nil }
        },
        cancel: { editingField = nil }
      )
    }
    #if DEBUG
      .onAppear {
        // Dev/QA only: the `lorvex://firsttask/field/…` screenshot hook raises
        // one word's editor, so it can be captured without a tap.
        if let field = MobileTaskDetailDebugState.takeInitialField() { edit(field) }
      }
    #endif
    .sheet(isPresented: $isEditingRecurrence) {
      MobileStoreRecurrenceEditor(
        store: store,
        isSaving: isMutating,
        dismiss: { isEditingRecurrence = false }
      )
      // The recurrence editor is a dense form (frequency, interval, weekdays,
      // end), so it opens at full height, where a weekly rule's weekdays show
      // without dragging the sheet up.
      .mobileFullEditorSheetPresentation()
    }
  }

  /// Opens the editor behind one field: the recurrence editor for Repeat,
  /// otherwise the single-field sheet over a draft of the task.
  private func edit(_ field: MobileTaskField) {
    if field == .recurrence {
      store.beginRecurrenceEditing()
      isEditingRecurrence = true
    } else {
      editingField = field
    }
  }

  private var listName: String? {
    guard let listID = task.listID else { return nil }
    return store.lists?.lists.first { $0.id == listID }?.displayName
  }

  /// Saves words written on the page itself. The patch holds only what
  /// `change` sets, so a field changed elsewhere meanwhile keeps its value.
}
