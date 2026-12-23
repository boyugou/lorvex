import LorvexCore
import SwiftUI

struct ContentView: View {
  @Bindable var store: AppStore
  var settings: AppSettingsStore

  @State private var layout = MainWindowLayout()
  @State private var toolbarContext = WorkspaceToolbarContext()
  @State private var workspaceTop: CGFloat = 0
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
          WorkspaceToolbarBoundary(
            layout: layout, selection: store.selection, toolbarContext: toolbarContext,
            currentSelection: { [weak store] in store?.selection }
          )
          .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).minY }) { workspaceTop = $0 }
          .background(
            InspectorSplitObserver(
              layout: layout,
              showsTask: { layout.inspectorShowsTask(selected: store.mainInspectorShowsTask) }))
        )
        .environment(settings)
        // Today reads the width right of the sidebar from the layout.
        .environment(layout)
        // Mounted here rather than in the inspector, so an edit sheet or a
        // delete confirmation outlives the inspector closing under it.
        .calendarEventActions(eventActions, store: store)
        .environment(\.mainCalendarEventActions, eventActions)
        .inspector(isPresented: inspectorPresented) {
          // Keep the column metrics even when a subject disappears mid-slide.
          // An inspector the person closed slides out showing its subject,
          // which stays selected until it is out, in the same view that
          // stood open, so nothing in it loads again, and it opens on it in
          // that view if the close is given up. On its way out it takes no
          // clicks or accessibility focus. The column's widths below reach
          // the split view only through a view, and without them the column
          // takes the split view's own width.
          Group {
            if !presentsInspector && !showsSubjectLeaving {
              Color.clear
            } else if store.selectedTaskID != nil {
              TaskDetailView(store: store)
            } else if let habitID = store.selectedHabitID {
              HabitDetailInspector(store: store, habitID: habitID)
            } else if let event = store.inspectorCalendarEvent {
              CalendarEventInspector(
                event: event,
                actions: .manage(
                  edit: { eventActions.beginEditing(event, store: store) },
                  requestDelete: { eventActions.requestDelete(event) }),
                close: { store.closeOpenInspector() },
                resolveSource: { await store.calendarEventSource(for: $0) },
                fixedWidth: nil,
                selectCopy: { store.selectCalendarEvent($0) }
              )
            } else {
              Color.clear
            }
          }
          .modifier(InspectorTopAlignment(workspaceTop: workspaceTop))
          .allowsHitTesting(!layout.inspectorIsLeaving)
          .accessibilityHidden(layout.inspectorIsLeaving)
          .inspectorColumnWidth(
            min: MainWindowLayoutMetrics.inspectorMinWidth,
            ideal: layout.inspectorColumnIdealWidth(
              presented: presentsInspector, showsTask: inspectorShowsTask),
            max: layout.inspectorWidthLimit(showsTask: inspectorShowsTask)
          )
        }
        // Navigation and removal clear the subject immediately. Give the
        // incoming workspace its full width in that same frame. An explicit
        // close (including sidebar replacement) still has content to slide
        // out. Limit this to a change of presentation so interactions in
        // the workspace keep their own animations.
        .transaction(value: presentsInspector) { transaction in
          if !presentsInspector && !showsSubjectLeaving {
            transaction.animation = nil
            transaction.disablesAnimations = true
          }
        }
    }
    .toolbar { WorkspaceModeToolbar(store: store, context: toolbarContext) }
    .navigationSplitViewStyle(.balanced)
    .lorvexWorkspaceSearchField(store: store, selection: store.selection)
    // Escape collapses the open task/habit inspector, matching its ✕ and the
    // re-click-to-close gesture. A focused text field consumes Escape first
    // (cancelling its edit), so this only fires once nothing else claims it.
    .onExitCommand { store.closeOpenInspector() }
    // Reserve the sidebar the person chose even when an inspector
    // temporarily replaces it. The inspector never enlarges this floor.
    .frame(minWidth: minimumWindowWidth)
    // `.contentMinSize` resizability only reads the content minimum at window
    // creation; this enforcer re-clamps the live window whenever the minimum
    // changes and reports the window's width and its screen's to the layout.
    .background(WindowMinWidthEnforcer(store: store, layout: layout))
    .onChange(of: presentsInspector) { _, isOpen in
      lorvexAnimated(LorvexDesign.Motion.standard) { layout.inspectorDidChange(isOpen: isOpen) }
    }
    .onChange(of: presentedInspectorShowsTask, initial: true) { _, isTask in
      if let isTask { layout.inspectorSubjectDidChange(isTask: isTask) }
    }
    .onChange(of: layout.columnVisibility) { store.mainSidebarVisibilityDidChange(in: layout) }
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
      store.mainWindowLayout = layout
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
      if store.databaseRecoveryBackup != nil {
        Button(DatabaseRecoveryOffer.restoreTitle) {
          Task { await store.restoreDatabaseRecoveryBackup() }
        }
        Button(
          String(localized: "setup.not_now", defaultValue: "Not Now", table: "Localizable", bundle: LorvexL10n.bundle),
          role: .cancel
        ) {
          store.dismissDatabaseRecoveryNotice()
        }
      } else {
        Button(String(localized: "common.ok", defaultValue: "OK", table: "Localizable", bundle: LorvexL10n.bundle)) {
          store.dismissDatabaseRecoveryNotice()
        }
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
    .lorvexSnoozeDaySheet(store)
  }

  /// Before attachment the screen is unknown. Applying the uncapped
  /// floor even once can widen a restored window beyond its display.
  private var minimumWindowWidth: CGFloat? {
    guard layout.screenWidth != nil else { return nil }
    return layout.minimumContentWidth
  }

  /// Whether the split view shows the inspector: what the selection asks
  /// for, taken up only while the inspector is at rest
  /// (``MainWindowLayout/presentsInspector(wanted:)``).
  private var presentsInspector: Bool {
    layout.presentsInspector(wanted: store.isMainInspectorOpen)
  }

  /// Whether the inspector slides out showing the subject the person closed
  /// it on (``MainWindowLayout/inspectorSubjectLeaving``), which is still
  /// selected. Reads the selection only while such a close is under way.
  private var showsSubjectLeaving: Bool {
    guard let leaving = layout.inspectorSubjectLeaving else { return false }
    return leaving == store.mainInspectorSubject
  }

  /// Whether the inspector's column is sized for a task
  /// (``MainWindowLayout/inspectorShowsTask(selected:)``).
  private var inspectorShowsTask: Bool {
    layout.inspectorShowsTask(selected: store.mainInspectorShowsTask)
  }

  /// What the inspector on screen shows, a task (true) or a habit or an
  /// event (false); nil while the split view does not show the inspector.
  private var presentedInspectorShowsTask: Bool? {
    presentsInspector ? store.mainInspectorShowsTask : nil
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
    // The ID and not the task: finding the task can read the inspector's
    // draft, and this view would then be built again on each keystroke there.
    case .calendar where store.selectedTaskID != nil:
      LorvexTaskCommandContext(store: store, selectionSurface: nil)
    case .calendar, .habits, .reviews, .memory:
      nil
    }
  }

  /// The inspector is shown whenever a task, habit, or event in Today or
  /// Calendar is selected (``AppStore/isMainInspectorOpen``), from the
  /// moment the inspector is at rest (``presentsInspector``). The
  /// selection is cleared on navigation into workspaces that don't surface
  /// it (see `AppStore.selection`'s didSet), so this stays empty by default;
  /// tapping a scheduled task in the Calendar, which sets the selection
  /// itself, opens the inspector too. Dismissing it clears the selection so
  /// it doesn't silently reopen. The layout makes the binding
  /// (``MainWindowLayout/inspectorPresentation(wanted:dismiss:)``), which
  /// counts a dismissal only while the inspector stands open.
  private var inspectorPresented: Binding<Bool> {
    layout.inspectorPresentation(
      wanted: { store.isMainInspectorOpen }, dismiss: { store.dismissOpenInspector() })
  }
}

/// The native split can give its inspector the whole window height with a
/// zero top safe area after the toolbar separator attaches. Align the two
/// panes in window coordinates, adding only the part AppKit hasn't reserved.
/// This also leaves a hidden toolbar and standalone detail windows alone.
private struct InspectorTopAlignment: ViewModifier {
  let workspaceTop: CGFloat

  func body(content: Content) -> some View {
    GeometryReader { pane in
      content.padding(.top, max(0, workspaceTop - pane.frame(in: .global).minY))
    }
  }
}
