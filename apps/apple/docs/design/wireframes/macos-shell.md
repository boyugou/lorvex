# macOS Shell — As-Built Wireframe

> ASCII transcription of the macOS shell layout, derived from the SwiftUI source.
> Current-state reference, not a redesign. Line numbers are intentionally omitted
> (they drift); cite files and types instead.

**Entry view:** `ContentView` (`Sources/LorvexApple/Views/ContentView.swift`), a
two-column `NavigationSplitView`.
**Backing state:** `AppStore.selection: SidebarSelection`,
`AppStore.selectedTaskID`, `AppStore.selectedHabitID`,
`AppStore.todayInspectorEvent`, `AppStore.showCommandPalette`.

## Layout (as built)

Two columns — sidebar + workspace. The workspace owns the full main area; a
trailing `.inspector` is shown only while it has a subject: a selected task, a
selected habit, or an event opened from Today's schedule. It shows one subject
at a time. All Tasks, Memory, and Calendar carry a toolbar search field
(the main split view in `ContentView` mounts it through `lorvexWorkspaceSearchField`; ⌘F focuses it,
and from any other workspace opens All Tasks first); no other workspace has
one. The Calendar's field lists the events it finds on any date by day over the
grid (`CalendarSearchResultsView`). The toolbar is not customizable.

The sidebar opens with its five fixed destinations in one section without a
header: `SidebarSelection.sidebarGroups` holds a single group
(`SidebarGroupKind.plan`), and `SidebarView.planSection` renders it as a
`Section` with no header. A "Lists" section (the lists, then a closing "New
List" row that opens the create sheet) and an "Archived" section (present only
once at least one list has been archived) follow. Memory and Settings are not
part of the scrolling list at all: `SidebarView.utilitiesFooter` pins them
below a divider at the foot of the column, so they never scroll away.

```
┌───────────────────┬──────────────────────────────────┬─────────────────────────┐
│ SIDEBAR (column)  │ WORKSPACE (detail column)        │ INSPECTOR (trailing)    │
│ NavigationSplitVw │   WorkspaceView fills the area   │ .inspector — present    │
│   sidebar         │                                  │ only while a task, a    │
│                   │  switch store.selection          │ habit, or a Today event │
│  ☀ Today          │   .today    → TodayView          │ is selected             │
│  ▦ Calendar       │   .tasks    → TasksView          │  TaskDetailView         │
│  ✓ All Tasks      │   .lists    → ListsWorkspaceView │  HabitDetailInspector   │
│  ☑ Review         │   .calendar → CalendarWorkspaceV.│  CalendarEventInspector │
│  ↻ Habits         │   .habits   → HabitsWorkspaceView│                         │
│ ── Lists ──       │   .reviews  → ReviewsWorkspaceV. │ Closes when the subject │
│  🗂 <list rows>    │   .memory   → MemoryWorkspaceView│ is deselected (the      │
│  ＋ New List       │                                  │ standard inspector      │
│ ── Archived ──    │  Exhaustive switch, one case per │ control clears it).     │
│  🗂 <archived>     │  destination.                    │                         │
│ ───────────────   │                                  │ The window's minimum    │
│  🧠 Memory         │                                  │ width grows while the   │
│  ⚙ Settings       │  The chosen view fills the full  │ inspector is open.      │
│                   │  width; the inspector shares it  │                         │
│                   │  only while a subject is open.   │                         │
└───────────────────┴──────────────────────────────────┴─────────────────────────┘
```

The `.calendar` destination's row reads "Calendar", the `.tasks` row reads
"All Tasks", and the `.reviews` row reads "Review"
(`SidebarSelection.macOSLocalizedTitle`); the enum cases and routes keep the
names `calendar`, `tasks`, and `reviews`. The Calendar workspace's own title,
in `CalendarWorkspaceNavigationBar`, is likewise "Calendar".

The main window hides its title-bar text (`.windowStyle(.hiddenTitleBar)` in
`App/LorvexPrimaryScenes.swift`): each workspace names itself with a large
in-content title, several through the shared `WorkspacePlanHeaderChrome`, and
puts its navigation and actions in the unified toolbar through `.toolbar`. A
workspace's `.navigationTitle` still sets the window's title, which the title
bar does not show. A detached single-list window (`DetachedListWindow.swift`)
keeps the standard window style, so its `ListDetailPane` removes the title
text with `.toolbar(removing: .title)`; the list's name appears once, in the
pane's own header.

## Regions

| Region | What it renders | Data source | View file |
|---|---|---|---|
| Split container | Two-column `NavigationSplitView`; detail = inspector, not a third column | `store.selectedTaskID` / `store.selectedHabitID` / `store.todayInspectorEvent` (inspector presentation) | `Views/ContentView.swift` |
| Sidebar list | `List(selection:)` styled `.sidebar`; scrolling content only — the footer below is pinned outside it | `store.selection` and the task list scope (as a `SidebarRowSelection`), behind a row just picked: `SidebarPick` shows the pick at once and navigates the store after that frame is drawn | `Views/SidebarView.swift`, `Views/SidebarPick.swift` |
| Sidebar destinations | One section without a header — Today, Calendar, All Tasks, Review, Habits, in that order | `SidebarSelection.sidebarGroups` (`Support/SidebarNavigation.swift`) | `Views/SidebarView.swift` |
| Lists section | Every user list, each badged with its open-task count while that count is above zero, then a closing "New List" row (a plus and a secondary-style label, no selection tag) that opens the create sheet; per-row context menu (Edit, Open in New Window, Move Up/Down, Archive, Delete) | `store.orderedLists` | `Views/SidebarListSection.swift` |
| Archived section | Archived lists, muted tint; shown only once `store.orderedArchivedLists` is non-empty; per-row context menu (Unarchive, Open in New Window, Delete) | `store.orderedArchivedLists` | `Views/SidebarListSection.swift` |
| Sidebar footer | Memory and Settings, pinned below a divider so they never scroll with the list above; Memory is excluded from `sidebarGroups` on purpose (it is the assistant's context, not a daily workspace) | `store.selection == .memory`; `SettingsLink` | `Views/SidebarView.swift` (`utilitiesFooter`) |
| Workspace (main) column | Workspace view chosen by selection, filling the full width; the switch is exhaustive over all seven `SidebarSelection` cases | `store.selection` (`switch`) | `Views/WorkspaceView.swift` |
| Inspector | `TaskDetailView` while a task is selected, else `HabitDetailInspector` while a habit is, else `CalendarEventInspector` for an event opened from Today's schedule | `store.selectedTaskID` / `store.selectedHabitID` / `store.todayInspectorEvent` | `Views/ContentView.swift`; `Views/TaskDetailView.swift`; `Views/HabitDetailInspector.swift`; `Views/CalendarEventInspector.swift` |
| Toolbar search | A `.searchable` field in the toolbar for All Tasks ("Search All Tasks", or a list-specific prompt while a list is scoped), Memory ("Search Memory"), and Calendar ("Search Events"); the other workspaces mount none | `store.searchText`; `AppStore.searchableSelections` | `Views/ContentView.swift`; `Views/WorkspaceSearchField.swift` |
| Command palette sheet | `CommandPaletteView` (⌘K): a panel as tall as its results, hanging from a fixed top edge inside a clear sheet of one size | `$store.showCommandPalette`; `CommandPaletteModel` holds the line, the rows and the highlight, `CommandPaletteIntent` decides whether Return opens or creates | `Views/CommandPaletteView.swift`; `Stores/CommandPaletteModel.swift`; `Support/CommandPaletteIntent.swift` |
| Setup wizard sheet | `SetupWizardSheet` on first run | `showSetupWizard` (gated on `settings.setupCompleted`) | `Onboarding/SetupWizardSheet.swift` |

## Interaction (as built)
- Click/arrow-select a sidebar row → sets `store.selection`, swapping the workspace.
- Per-destination ⌘ accelerators jump to a workspace via the Navigate menu
  (`Support/SidebarNavigation.swift`; `App/LorvexAppCommands.swift`).
- ⌘K → toggles `store.showCommandPalette`.
- ⌘F (the "Find…" item in the Edit menu) → `AppStore.beginSearch()` focuses the
  toolbar search field of All Tasks, Memory, or Calendar; from any other
  workspace it opens All Tasks across every list and focuses its field.
- Selecting a task (incl. a Calendar grid tap via `selectTaskFromList`) presents
  the task inspector; selecting a habit card presents the habit inspector;
  opening an event from Today's schedule presents the event inspector. The
  inspector holds one subject: opening a task closes an open habit or Today
  event, opening a habit closes an open task (the `selectedTaskID` and
  `selectedHabitID` observers in `AppStore`), and opening a Today event closes
  an open task (`selectCalendarEvent`). Navigating to a workspace that
  carries no selection clears it. The inspector's close button, Escape, and
  a second click on its subject in the main window close it: it slides out
  still showing the subject, which stays selected until it is out
  (`AppStore.closeInspector(on:)`). A close asked for in another window
  clears the selection at once.
- "Pin as Sticky" (the task detail's More menu or the task right-click menu) opens
  a floating, always-on-top sticky note window for the task
  (`Views/StickyTaskWindow.swift`).
- A list row's context menu offers Edit, Open in New Window (a detached window
  hosting `ListDetailPane`), Move Up/Down, Archive, and Delete. Delete always
  asks first: an empty list is deleted outright, while a list that still holds
  tasks cannot be, so the dialog offers Archive instead, which retires the list
  and keeps its tasks. Dragging a task (or a multi-task selection) onto a list
  row moves it there, with the row outlined while the drag is over it, a toast
  naming the destination, and ⌘Z to undo; dragging onto the Today row plans the
  tasks for today. Dragging a list row itself reorders the Lists section. The
  task right-click menu offers the same move as Move to List. An archived list's
  row keeps Open in New Window and Delete, trading Edit/Archive for Unarchive;
  its Delete dialog, for a list that still holds tasks, explains that the list
  must be unarchived and emptied first and offers Unarchive.

## Notes for improvement (analysis — NOT yet implemented)
- The five fixed destination rows (Today, Calendar, All Tasks, Review, Habits) are
  intentionally unbadged: a destination has no honest count, and a total
  would only restate the list the destination opens. Only an active list's
  row shows a number, its open-task count, and only while that count is above
  zero; archived lists show none.
- The workspace column has no width persistence; proportions are left to
  `NavigationSplitView` defaults plus `lorvexMinimumWindowSize(.main)`, with the
  inspector using `inspectorColumnWidth(min:ideal:max:)`.
