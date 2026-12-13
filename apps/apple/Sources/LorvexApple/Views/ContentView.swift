import LorvexCore
import SwiftUI

struct ContentView: View {
  @Bindable var store: AppStore
  var settings: AppSettingsStore

  @State private var layout = MainWindowLayout()
  @State private var toolbarContext = WorkspaceToolbarContext()
  @State private var showSetupWizard: Bool = false
  /// Owns the event sheet and confirmations for Today and Calendar.
  @State private var eventActions = CalendarEventActions()

  init(store: AppStore, settings: AppSettingsStore, layout: MainWindowLayout = MainWindowLayout()) {
    self.store = store
    self.settings = settings
    _layout = State(initialValue: layout)
  }

  var body: some View {
    NavigationSplitView(columnVisibility: $layout.columnVisibility) {
      SidebarView(store: store)
        // Measured inside the column-width modifier, which the split view
        // reads only as the column's outermost modifier.
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { layout.sidebarWidth = $0 }
        .navigationSplitViewColumnWidth(
          min: SidebarMetrics.columnMinWidth,
          ideal: SidebarMetrics.columnIdealWidth,
          max: SidebarMetrics.columnMaxWidth
        )
    } detail: {
      // The workspace owns the full main area, so the calendar grid, Habits, and
      // every other workspace render edge-to-edge rather than in a middle
      // column. A task's, habit's, or event's detail rides in a trailing
      // inspector that appears only while one is selected, so nothing heavy
      // shows by default.
      WorkspaceView(store: store)
        .environment(toolbarContext)
        .background(
          WorkspaceToolbarBoundary(layout: layout, selection: store.selection)
            .background(
              InspectorSplitObserver(layout: layout, showsTask: { store.selectedTaskID != nil }))
        )
        .environment(settings)
        // Today reads the width right of the sidebar from the layout.
        .environment(layout)
        // Mounted here rather than in the inspector, so an edit sheet or a
        // delete confirmation outlives the inspector closing under it.
        .calendarEventActions(eventActions, store: store)
        .environment(\.mainCalendarEventActions, eventActions)
        .inspector(isPresented: inspectorPresented) {
          Group {
            if store.selectedTaskID != nil {
              TaskDetailView(store: store)
            } else if let habitID = store.selectedHabitID {
              HabitDetailInspector(store: store, habitID: habitID)
            } else if let event = store.inspectorCalendarEvent {
              CalendarEventInspector(
                event: event,
                actions: .manage(
                  edit: { eventActions.beginEditing(event, store: store) },
                  requestDelete: { eventActions.requestDelete(event) }),
                close: { store.clearSelectedCalendarEvent() },
                resolveSource: { await store.calendarEventSource(for: $0) },
                fixedWidth: nil,
                selectCopy: { store.selectCalendarEvent($0) }
              )
            }
          }
          .inspectorColumnWidth(
            min: MainWindowLayoutMetrics.inspectorMinWidth,
            ideal: store.selectedTaskID == nil
              ? MainWindowLayoutMetrics.inspectorIdealWidth : layout.taskInspectorIdealWidth,
            max: store.selectedTaskID == nil
              ? MainWindowLayoutMetrics.inspectorMaxWidth : MainWindowLayoutMetrics.taskInspectorMaxWidth
          )
        }
    }
    .toolbar { WorkspaceModeToolbar(store: store, context: toolbarContext) }
    .navigationSplitViewStyle(.balanced)
    .lorvexWorkspaceSearchField(store: store, selection: store.selection)
    // Escape collapses the open task/habit inspector, matching its ✕ and the
    // re-click-to-close gesture. A focused text field consumes Escape first
    // (cancelling its edit), so this only fires once nothing else claims it.
    .onExitCommand { store.dismissOpenInspector() }
    // The inspector lives inside the detail column, so a fixed window minimum
    // would over-constrain the split view whenever it opens, and the split
    // view would slide the sidebar half off the window. The minimum follows
    // the visible columns instead, capped at the screen's width, and on a
    // screen too narrow for all three columns the inspector takes the
    // sidebar's place (`MainWindowLayout`).
    .frame(minWidth: minimumWindowWidth)
    // `.contentMinSize` resizability only reads the content minimum at window
    // creation; this enforcer re-clamps the live window whenever the minimum
    // changes and reports the window's width and its screen's to the layout.
    .background(WindowMinWidthEnforcer(store: store, layout: layout))
    .onChange(of: store.isMainInspectorOpen) { _, isOpen in
      lorvexAnimated(LorvexDesign.Motion.standard) { layout.inspectorDidChange(isOpen: isOpen) }
    }
    .onChange(of: layout.columnVisibility) {
      if layout.sidebarVisibilityDidChange(inspectorOpen: store.isMainInspectorOpen) {
        store.dismissOpenInspector()
      }
    }
    // Publish the live column visibility so the View-menu "Show/Hide Sidebar"
    // command (⌃⌘S) drives the same state as the toolbar's sidebar toggle.
    .focusedSceneValue(\.sidebarVisibility, $layout.columnVisibility)
    .focusedSceneValue(\.lorvexTaskCommandContext, taskCommandContext)
    .sheet(isPresented: $showSetupWizard) {
      SetupWizardSheet(store: store, settings: settings) {
        showSetupWizard = false
        // The wizard flag only gates this sheet; assistants read the core's
        // setup state. Mirror completion so get_setup_status agrees.
        // `store.isSetupCompleted` gates the background reminder re-plan's
        // authorization request (see `rescheduleReminders`); flip it and
        // re-plan immediately so any reminder withheld during onboarding
        // arms right away instead of waiting for the next unrelated refresh.
        store.isSetupCompleted = true
        Task {
          await store.markCoreSetupComplete()
          await store.rescheduleReminders()
        }
      }
      // An explicit exit persists setup completion before dismissing the sheet.
      .interactiveDismissDisabled(true)
    }
    .sheet(isPresented: $store.showCommandPalette) {
      CommandPaletteView(store: store)
    }
    .onAppear {
      layout.windowDidAppear(inspectorOpen: store.isMainInspectorOpen)
      if !settings.setupCompleted {
        showSetupWizard = true
      }
    }
    .onChange(of: settings.setupCompleted) { _, completed in
      if !completed {
        showSetupWizard = true
      }
    }
    .lorvexErrorAlert(store)
    .alert(
      String(
        localized: "database.recovery.title",
        defaultValue: "Previous data set aside",
        table: "Localizable",
        bundle: LorvexL10n.bundle),
      isPresented: Binding(
        get: { store.databaseRecoveryMessage != nil },
        set: { if !$0 { store.dismissDatabaseRecoveryNotice() } }
      )
    ) {
      Button(String(localized: "common.ok", defaultValue: "OK", table: "Localizable", bundle: LorvexL10n.bundle)) {
        store.dismissDatabaseRecoveryNotice()
      }
    } message: {
      if let message = store.databaseRecoveryMessage {
        Text(message)
      }
    }
    .lorvexToast(message: store.toastMessage, edge: store.selection == .today ? .top : .bottom) {
      store.toastMessage = nil
    }
    .lorvexMilestoneCelebration(store.milestoneCelebration) {
      lorvexAnimated(LorvexDesign.Motion.standard) {
        store.milestoneCelebration = nil
      }
    }
    // Recurring-cancel scope choice for the main workspace store. Detached
    // task/list windows mount the same modifier on their per-window stores.
    .lorvexRecurringCancelDialog(store)
    .lorvexPermanentDeleteDialog(store)
  }

  /// The window's minimum content width: the sum of the visible columns,
  /// capped at the screen's width, as ``MainWindowLayout`` defines it.
  private var minimumWindowWidth: CGFloat {
    layout.minimumContentWidth(inspectorOpen: store.isMainInspectorOpen)
  }

  private var taskCommandContext: LorvexTaskCommandContext? {
    switch store.selection {
    case .today:
      LorvexTaskCommandContext(
        store: store,
        selectionSurface: .today,
        fallbackTaskID: store.selectedTaskID
      )
    case .tasks:
      LorvexTaskCommandContext(
        store: store,
        selectionSurface: .taskWorkspace,
        fallbackTaskID: store.selectedTaskID
      )
    case .lists:
      LorvexTaskCommandContext(
        store: store,
        selectionSurface: .selectedList,
        fallbackTaskID: store.selectedTaskID
      )
    case .calendar where store.selectedTask != nil:
      LorvexTaskCommandContext(store: store, selectionSurface: nil)
    case .calendar, .habits, .reviews, .memory:
      nil
    }
  }

  /// The inspector is shown whenever a task, habit, or event in Today or
  /// Calendar is selected (``AppStore/isMainInspectorOpen``). The
  /// selection is cleared on navigation into workspaces that don't surface
  /// it (see `AppStore.selection`'s didSet), so this stays empty by default;
  /// tapping a scheduled task in the Calendar, which sets the selection
  /// itself, opens the inspector too. Dismissing it clears the selection so
  /// it doesn't silently reopen.
  private var inspectorPresented: Binding<Bool> {
    Binding(
      get: { store.isMainInspectorOpen },
      set: { presented in
        if !presented {
          store.dismissOpenInspector()
        }
      }
    )
  }
}
