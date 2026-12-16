import LorvexCore
import SwiftUI

struct MobileStoreTaskDetailView: View {
  @State private var handoffTask: LorvexTask?
  @State private var editDraft: MobileTaskEditDraft?
  @State private var isEditingRecurrence = false
  /// The field being edited from its property row or the Add menu, with a
  /// draft opened from the task for that one field.
  @State private var editingField: MobileTaskField?
  @Environment(\.mobileDetailPresentation) private var presentation
  @Environment(\.dismiss) private var dismiss
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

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
  let addReminder: (Date) async -> Bool
  let removeReminder: (TaskReminder) async -> Bool
  let cancel: () async -> Void
  let cancelRecurring: (RecurringTaskCancelScope) async -> Void
  let tagSuggestions: [String]
  let searchDependencyCandidates: (String, Set<LorvexTask.ID>) async -> [LorvexTask]
  let resolveDependencyTasks: ([LorvexTask.ID]) async -> [LorvexTask]

  private var showsStatusInContent: Bool {
    // At regular widths the iPad tab bar competes for toolbar space.
    // Keep Complete visible even when the system overflows toolbar items.
    horizontalSizeClass == .regular || task.status == .someday || dynamicTypeSize.isAccessibilitySize
  }

  var body: some View {
    MobileTaskDetailContent(
      task: task,
      timeZone: store.logicalTimeZone,
      logicalDay: store.logicalTodayString,
      toggleChecklistItem: toggleChecklistItem,
      addChecklistItem: addChecklistItem,
      removeChecklistItem: { item in _ = await removeChecklistItem(item) },
      addReminder: { date in _ = await addReminder(date) },
      removeReminder: { reminder in _ = await removeReminder(reminder) },
      resolveDependencyTasks: resolveDependencyTasks,
      dependencyRefreshKey: store.taskWorkspaceRevision,
      completeDependency: { dependency in _ = await store.completeTask(dependency.id) },
      isDependencyMutating: { store.taskIsMutating($0) },
      properties: MobileTaskProperties(task: task, listName: listName, logicalDay: store.logicalTodayString),
      delegate: { action in
        if action == .handToAssistant {
          handoffTask = task
        } else {
          await actions.delegate(action, task)
        }
      },
      shareText: MobileShareText.task(task, listName: listName, logicalDay: store.logicalTodayString),
      editField: edit,
      // The page pops before the task leaves the lists, so it slides away
      // intact and its row then disappears from the list beneath it. A split's
      // pane has nothing to pop; the eviction empties it. A failure surfaces
      // as the store's error.
      isMutating: isMutating, cancel: cancel, cancelRecurring: cancelRecurring,
      deleteTask: {
        dismiss()
        await store.permanentlyDeleteTask(task.id)
      }
    ) { isHeldUp in
      MobileTaskActionSection(
        task: task,
        statusBesideTitle: presentation == .pane || showsStatusInContent,
        isMutating: isMutating,
        isHeldUp: isHeldUp,
        actions: actions,
        markSomeday: markSomeday
      )
    } headerActions: {
      if presentation == .pane || showsStatusInContent { headerStatusButton }
      if presentation == .pane {
        editButton
          .labelStyle(.iconOnly)
          .buttonStyle(.bordered)
      }
    }
    .toolbar {
      // A screen of its own carries the actions in its bar; a split's pane
      // shows them in its header row instead (`headerActions` above).
      if presentation == .screen {
        ToolbarItem(placement: .primaryAction) {
          editButton
        }
        // Keep the longer Someday action and accessibility-size actions
        // beside the task title, where the label has room to wrap.
        if !showsStatusInContent {
          if #available(iOS 26, macOS 26, *) {
            ToolbarSpacer(.fixed, placement: .primaryAction)
          }
          ToolbarItem(placement: .primaryAction) {
            primaryStatusButton
          }
        }
      }
    }
    .sheet(item: $handoffTask) { reviewed in
      TaskHandoffSheet(task: reviewed, action: MobileTaskActionCopy.delegationAction(.handToAssistant)) { request, committed in
        await store.handOffReviewedTask(reviewed, request: request, onCommitted: committed)
      }
      .mobileCompactEditorSheetPresentation(cardHeight: 310, allowsExpansion: false)
    }
    .sheet(isPresented: editSheetIsPresented) {
      if let draft = Binding(unwrapping: $editDraft) {
        MobileTaskEditSheet(
          draft: draft,
          isSaving: isMutating,
          tagSuggestions: tagSuggestions,
          searchDependencyCandidates: searchDependencyCandidates,
          resolveDependencyTasks: resolveDependencyTasks,
          save: {
            guard let editDraft else { return false }
            let saved = await saveEditDraft(editDraft)
            if saved {
              self.editDraft = nil
            }
            return saved
          },
          cancel: { editDraft = nil }
        )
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
          await store.moveTask(task.id, toListID: listID)
          editingField = nil
        },
        cancel: { editingField = nil }
      )
    }
    #if DEBUG
      .onAppear {
        // Dev/QA only: the `lorvex://firsttask/field/…` screenshot hook raises
        // one word's editor, and `lorvex://firsttask/edit` the full Edit sheet,
        // so they can be captured without a tap.
        if let field = MobileTaskDetailDebugState.takeInitialField() { edit(field) }
        if MobileSheetDebugState.take(.editTask) { editDraft = store.taskEditDraft(for: task) }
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

  private var editButton: some View {
    Button {
      editDraft = store.taskEditDraft(for: task)
    } label: {
      Label(
        String(
          localized: "common.edit", defaultValue: "Edit", table: "Localizable",
          bundle: MobileL10n.bundle), systemImage: "pencil")
    }
  }

  // Which transition the button performs follows the task's status
  // (`MobileTaskPrimaryStatusAction`): Complete for an active task, Reopen for
  // a resolved one, Move to Open for a parked one. Title only — the tinted fill
  // already marks it as the primary action, and the text stays short in both
  // shipped languages.
  private var primaryStatusButton: some View {
    let action = MobileTaskPrimaryStatusAction(status: task.status)
    return Button {
      perform(action)
    } label: {
      Text(action.title)
    }
    .mobileProminentToolbarButtonStyle()
    .tint(action.tint(labelIsDark: colorScheme == .dark))
    .disabled(isMutating)
    .accessibilityIdentifier(action.accessibilityIdentifier)
  }

  /// The full status action beside the task title when it lives in the detail.
  private var headerStatusButton: some View {
    let action = MobileTaskPrimaryStatusAction(status: task.status)
    return Button {
      perform(action)
    } label: {
      Text(action.title).fixedSize(horizontal: false, vertical: true)
    }
    .buttonStyle(.borderedProminent)
    .tint(action.tint(labelIsDark: false))
    .disabled(isMutating)
    .accessibilityIdentifier(action.accessibilityIdentifier)
  }

  private func perform(_ action: MobileTaskPrimaryStatusAction) {
    Task {
      if action.performsReopen {
        await reopen()
      } else {
        await actions.complete()
      }
    }
  }

  private var editSheetIsPresented: Binding<Bool> {
    Binding(
      get: { editDraft != nil },
      set: { isPresented in
        if !isPresented {
          editDraft = nil
        }
      }
    )
  }
}
