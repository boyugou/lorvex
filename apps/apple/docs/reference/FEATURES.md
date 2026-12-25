# Feature Status Catalogue

Status tags: `[SHIPPED]` = present and functional, `[PARTIAL]` = code present but incomplete or has known gaps, `[PLANNED]` = not yet built.

MCP tool count: 126. Scoped calendar edit/delete tools are Apple-specific. Apple Swift is the only Apple ecosystem shipping line for macOS App Store, iOS, iPadOS, watchOS, CloudKit/iCloud, WidgetKit, and App Intents.

---

## Apple Surfaces

| Surface | Status | Notes |
|---|---|---|
| macOS — sidebar + all workspaces | [SHIPPED] | Today, Calendar, All Tasks, Review, Habits (⌘1–⌘5), then the user's lists as task scopes and an Archived section; Memory (⌘6, no detached-window scene) and Settings sit in a pinned footer. Lists have no sidebar row — they are managed inline, with the catalog reached via ⌘K |
| macOS — multi-window | [SHIPPED] | Detached list/workspace windows + floating task stickies |
| macOS — menu bar extra | [SHIPPED] | Today / Next 7 Days panel: date, quick-add with dates, times, durations and #lists, an in-place confirmation naming the destination and Unsent drafts for failed saves during this session, today's schedule and tasks with one-click complete, habit check-in rings, the seven-day agenda, events that open in the main window, Open Lorvex and Quit; the icon carries the due-today/overdue count |
| macOS — Quick Capture window | [SHIPPED] | A floating one-field window over any app, opened by an optional system-wide shortcut (⌃⌥Space, ⌃Space, ⌥Space, or ⌃⇧Space, chosen in Settings → General; off by default), File → Quick Capture (⌥⌘N), the Command Palette, or the Dock menu. It reads the line like every capture field, shows the details under the field, confirms the list the task landed in, keeps a dismissed draft, and reports a shortcut another app already owns |
| macOS — Open at Login | [SHIPPED] | A switch in Settings → General that makes Lorvex open when the user signs in (`SMAppService.mainApp`), so the menu bar icon and the Quick Capture shortcut are ready. It shows the system's state, follows a change made in System Settings, and, when macOS waits for approval, offers a button to the Login Items pane |
| macOS — full command menus + keyboard shortcuts | [SHIPPED] | |
| macOS — settings (General/Assistant/Calendar/CloudSync/Diagnostics/Data/Permissions) | [SHIPPED] | |
| macOS — workspace loading states | [SHIPPED] | Primary async workspaces show a native loading overlay |
| macOS — global error toast | [SHIPPED] | `ContentView.lorvexToast` handles transient app/notification-action failures |
| macOS — list reordering | [SHIPPED] | Lists and habits support persisted drag reordering |
| iPhone, iPad — permanent task delete | [SHIPPED] | The last row of a task's detail, Delete Permanently…, asks first (a destructive dialog from the row), then calls the core's `permanentlyDeleteTask`, pops the page, and evicts every cached copy of the task; no Undo, since the delete cannot be taken back |
| macOS — copy and share a task | [SHIPPED] | Right-click a task for Copy as Text, which puts the task on the clipboard as plain text (⌘C on a focused task list copies the highlighted tasks the same way, `CopySelectedTasksAsText.swift`), and Share, which opens the system share sheet with the same text (`TaskShareText.swift`). The layout is `LorvexTaskShareText` in LorvexCore, the same text the iPhone and iPad Share button sends. All three platforms offer Share with Assistant Context separately when assistant notes exist. |
| iOS/iPadOS — list and habit reordering | [SHIPPED] | Move Up and Move Down in a row's context menu and as VoiceOver actions (`MobileReorder.swift`), saved through the core's `reorderLists` / `reorderHabits`; the habit moves are withheld while a search narrows the rows |
| macOS — calendar navigation and View menu | [SHIPPED] | Day, Week, and Month modes with previous, next, a Today / This Week / This Month reset, and a date picker. The View menu repeats the mode choice and holds the reset (⌘T) and the Unplanned Tasks column (⌥⌘U) while the Calendar is on screen |
| macOS — calendar planning by drag | [SHIPPED] | A task dropped on a time in the week or day grid, on a day's all-day row, or on a month cell is planned there; a timed block moves by drag in 15-minute steps, and its top or bottom edge sets when the task starts or ends (the estimate stays as it is), showing the new time as you drag; the Unplanned Tasks rail lists open tasks with no planned day. Every placement and resize is one undoable Plan Task (⌘Z); dragging or resizing an event is undoable too |
| macOS — calendar context menus | [SHIPPED] | Right-clicking an event or a task on the week and month grids, or an event on Today's schedule or in the Calendar search results, opens its menu (Open Details, Edit, Delete for a Lorvex event; the shared task menu for a task); a month day also offers Create Event |
| macOS, iPhone, iPad — copy and share a calendar event | [SHIPPED] | Mac: Copy as Text and Share in the event context menu (week and month grids, search results, Today's schedule) and in the inspector's More menu (`CalendarEventShareMenuItems.swift`, `CalendarEventShareText.swift`). iPhone and iPad: a tap on an event a device calendar owns opens the read-only Event sheet (`MobileCalendarEventDetailSheet.swift`, presented by `MobileStoreCalendarEventSheet.swift` from Today, the day and week grids, the month grid, the agenda, and search), whose Share button sends the same text. The layout is `LorvexEventShareText` in LorvexCore, worded from each app's catalog |
| macOS, iPhone, iPad — Open in Calendar | [SHIPPED] | An event a device calendar owns is read-only in Lorvex; its Mac inspector and iOS detail sheet link to Apple Calendar on the day it starts (`CalendarTimelineEvent.appleCalendarURL`, a `calshow:` link) |
| macOS — arrow-key traversal | [SHIPPED] | ↑/↓, Home, and End move the selection through task rows (⇧ grows it), and on Today, while the schedule stands in the column, also through its events (`todayArrowKeyStops`); the Memory list and the Calendar's Unplanned Tasks panel move the focus between rows (`lorvexArrowKeyFocus`) |
| macOS — habit inspector | [SHIPPED] | In-place editing (name, encouragement, and Repeat / Reminder / Goal popovers), streak metrics, a history grid, and the by-weekday pattern |
| macOS, iPhone, iPad — habit skip days | [SHIPPED] | Skip Today sets a habit aside for one day as an excused day, neither done nor missed: it bridges daily and weekly streaks, leaves the 30-day rate, silences that day's reminder, and draws as a dotted ring with a skip mark, a dashed cell in the rhythm strip and history grid. Reachable from the card/row menus, the swipe, the detail page, and the assistant (`skip_habit`, `unskip_habit`); a check-in on a skipped day lifts the skip |
| macOS — habit milestones | [SHIPPED] | Streak/count milestone waypoints (auto-ladder + optional user target), a progress bar, and a celebration when a waypoint is crossed |
| macOS — Command Palette (⌘K) | [SHIPPED] | Fuzzy command/navigation palette; the New Task row reads the typed line like a capture field and names the task and details it will create; matching tasks, up to three habits (opened in Habits), and up to five calendar events (opened in the Calendar on their day) are listed under the typed word |
| macOS — Data export/import | [SHIPPED] | Settings → Data writes the version-1 Apple export: portable category JSON plus an independently versioned exact native task graph for same-app restore, including task-domain deletion high-waters and opaque future-field state. CloudKit account/transport state is never restored; JSON may carry the producing device ID only as non-applied provenance. ZIP v1 requires an exact closed manifest inventory and has no blob members. Exact task restore is used only for a fresh task domain with its list/tag roots; otherwise tasks use the portable merge path. With sync live, import runs one best-effort sync pass first and the imported rows upload through the outbox like any other change; with sync off, import is local-only. MCP/AI export stays portable, and cross-platform movement is AI-reconciled best-effort rather than a lossless interchange contract |
| iPhone — Today, Calendar, Tasks, Review tabs | [SHIPPED] | Daily-driver surfaces are first-class tabs; Today is one ordered list of the unfinished tasks whose day (the planned date, else the due date) is today or earlier, and of every started task, with optional planned times; deferring a task takes it off Today until the day it moved to; there is no separate Focus tab |
| iPhone — global quick-capture sheet | [SHIPPED] | Capture is an action, not a place: the round ＋ beside the tab bar (on every tab), ⌘N with a keyboard, the Home Screen Quick Capture action, and the Quick Capture control raise one capture sheet and leave the current tab selected |
| iPhone — task detail, edited in place | [SHIPPED] | |
| iPhone — create sheets (task/list/habit/event) | [SHIPPED] | |
| iPhone, iPad — task row actions | [SHIPPED] | Swipe a row for Start or Pause, Complete, and Defer; touch and hold (or right-click with a pointer) for those plus Move to List, a menu of every list but the task's own. A finished or cancelled task offers Reopen alone. Completing, cancelling, or moving tasks floats an Undo banner for a few seconds (Reopen for completion and cancellation, moved tasks back to their own lists); the latest change only |
| iPhone — secondary workspace reach (Habits, Memory, Settings) | [SHIPPED] | Habits and Memory are rows at the bottom of the Tasks tab home and Settings a toolbar button on Today, all pushed as typed routes; Lists is merged into the Tasks tab home |
| Daily backups (Mac, iPhone, iPad) | [SHIPPED] | The main app saves the complete export ZIP once per logical day beside the managed database (`DailyBackups/`), keeping the 7 newest plus the earliest of each of the 4 weeks before; it skips an empty store, is excluded from device backups, is never synced, and is erased with the device. A per-device switch the user alone controls (`daily_backups`, on by default) turns it off and deletes the copies. MCP `list_daily_backups` and `compare_with_daily_backup` let an assistant find what was deleted or overwritten and restore it with the normal write tools. **Recover Deleted Items** brings back a task, habit, event, or memory from the backup of a day as a copy, and restores a task in the Trash as it was, which needs no backup |
| iPhone — Settings screen | [SHIPPED] | Settings, diagnostics (incl. a read-only recent crash/hang diagnostics feed), privacy and acknowledgments, data export/import, notification/reminder toggles |
| iPhone — habit milestones | [SHIPPED] | Habit detail shows milestone progress and target editing; completion and batch completion surface milestone celebrations |
| iPad — tab shell (regular width) | [SHIPPED] | The iPhone shell at full width: one tab bar with Today, Calendar, Tasks, and Review plus the round ＋ capture button, each tab with its own navigation stack. Habits and Memory open from the Tasks tab home and Settings from Today; Lists is merged into the Tasks home. There is no sidebar — wide layouts add a second pane inside a tab |
| macOS — Today day rail | [SHIPPED] | Beside Today's task column the day stands on a time grid (`TodayDayRail`, the Calendar's day grid for today): events and timed tasks to scale, the now line, drag to move or resize a block, drop a task from the column onto a time, click or drag free time to create an event. It takes 320 to 460 pt beside a column of up to 720 pt (`TodayPageLayout`); the inspector takes its place unless the column at its full width and the narrowest rail fit beside the inspector at its own width (up to 500 pt for a task), where the rail narrows as the inspector slides in instead, and the rail returns where it was scrolled to when the inspector closes. A window too narrow for a 480 pt column beside it, and Today in a window of its own, list the schedule in the column instead |
| macOS — completing on Today | [SHIPPED] | While a Today page is on screen, a task completed there by its circle, the Complete command or a batch shows done in its row at once, before the write returns, and keeps its place (in the list, at the top, or on the schedule). Today's column stays as it stood at the click, its count of what is left included, until 1.5 s after the latest completion; the finished rows then move to Done together (`TodayCompletionHold`). The check, the completion sound and ⌘Z come with the click; ⌘Z or a second click on the circle shows the task open where it stands, and a failed write shows it open again. The hold is Today's alone: the menu bar and the widgets show the task done as soon as the write returns. Leaving Today or a new day moves held rows to Done at once |
| iPad — Today schedule pane | [SHIPPED] | When space permits, the schedule stands beside the Today list. On iPhone, open it with the Schedule toolbar button |
| iPad — Tasks split workspace | [SHIPPED] | Query-backed status/search browser with persistent list + detail panes on regular width |
| iPad — Calendar agenda workspace | [SHIPPED] | Time grid of one, two, or three day columns by width, with the agenda pane beside it from 860pt wide and quick create/edit affordances; Month mode names each day's events and tasks in the grid, beside (from 860pt) or above the chosen day's agenda |
| iPad — Habits split workspace | [SHIPPED] | Active habit catalog pinned beside progress metrics and completion/edit/delete controls on regular width |
| iPad — Memory split workspace | [SHIPPED] | Save controls and full memory catalog pinned beside selected content, metadata, and delete controls on regular width |
| iPad — hardware keyboard shortcuts | [SHIPPED] | ⌘R, ⌘N, ⌘1-⌘4 for the tabs in bar order, ⌘5 Habits, ⌘6 Memory, ⌘, Settings (the Mac's numbering) |
| Apple Watch — root view (Today lead task + list, habits, capture) | [SHIPPED] | Snapshot-backed on device with WatchConnectivity write forwarding to iPhone |
| Apple Watch — Digital Crown page navigation | [SHIPPED] | Crown moves through the watch's pages (Today, habits, capture) and scrolls each page's list |
| Apple Watch — complications | [SHIPPED] | |
| Apple Watch — WCSession write forwarding | [SHIPPED] | The snapshot-backed watch forwards complete/cancel/defer/capture to the iPhone over WCSession; the phone applies the write and pushes back a fresh snapshot. Read-only only without a forwarder (previews) |
| Apple Watch — background complication refresh | [SHIPPED] | Phone-pushed snapshots reload watch WidgetKit timelines; providers also use periodic refresh policies |
| WidgetKit — Today widget (small/medium/large + accessory) | [SHIPPED] | Tapping the lead task's ring or a row's circle completes the task in place on the Home Screen families (small, medium, large); the Lock Screen accessory families draw the ring without the button |
| WidgetKit — ControlWidget (iOS, macOS) | [SHIPPED] | Shows the task at the top of Today and opens the app to Today when tapped |
| WidgetKit — Quick Capture control (iOS, iPadOS) | [SHIPPED] | A Control Center, Lock Screen, and Action button control that opens the app with the capture sheet ready, on a cold launch and on a resume. The tap leaves one request in the App Group handoff store and the app presents the sheet when its scene becomes active; the control carries no task data, so it has no snapshot to reload |
| WidgetKit — Today tasks widget | [SHIPPED] | |
| WidgetKit — Habits/streak widget | [SHIPPED] | |
| WidgetKit — daily-progress ring widget | [SHIPPED] | |
| WidgetKit — AppIntentConfiguration (user-configurable) | [SHIPPED] | Today widget can be scoped to a specific list with a native list picker |

---

## MCP Tool Catalog

All tools are implemented in `LorvexMCPHost`. The host runs `SwiftLorvexCoreService` over the pure-Swift core, opening the single Lorvex-managed App Group database resolved by the core's `DbLocator`. The dev `LORVEX_APPLE_DB_PATH` override is honored only on an unsandboxed build; there is no external-DB picker or database bookmark. Preview/in-memory stores are test-injected development paths, not user-facing MCP configuration.

### Task Tools — Read
`get_task`, `list_tasks`, `get_deferred_tasks`, `get_upcoming_tasks`, `search_tasks`, `get_dependency_graph`

### Task Tools — Write
`create_task`, `update_task`, `cancel_task`, `defer_task`, `reopen_task`, `complete_task`, `start_task`, `pause_task`, `move_task_to_list`, `set_task_someday`, `archive_task`, `unarchive_task`, `append_to_task_body`, `set_task_ai_notes`, `set_list_ai_notes`

### Tasks Handed to the Assistant
`delegate_task`, `return_task`, `clear_task_delegation`. A task the user hands to their assistant carries `delegation` (`state` `assistant` or `returned`, the user's `request`, `since`) in every task object; `list_tasks` filters on it (`delegation`: `assistant`, `returned`, `any`), and `get_overview`'s compact stats count both states (`delegated_to_assistant_count`, `returned_by_assistant_count`). `return_task` writes what the assistant did into the task's AI notes and leaves the task open for the user to confirm.

### Task Batch Tools
`batch_create_tasks`, `batch_update_tasks`, `batch_complete_tasks`, `batch_cancel_tasks`, `batch_cancel_tasks_in_list`, `batch_defer_tasks`, `batch_reopen_tasks`, `batch_move_tasks`, `permanent_delete_task`

### Task Checklist Tools
`add_task_checklist_item`, `remove_task_checklist_item`, `toggle_task_checklist_item`, `update_task_checklist_item`, `reorder_task_checklist_items`

### Task Reminder Tools
`add_task_reminder`, `remove_task_reminder`, `set_task_reminders`, `get_due_task_reminders`, `get_upcoming_task_reminders`

### Task Recurrence Tools
`set_task_recurrence`, `remove_task_recurrence`, `add_task_recurrence_exception`, `remove_task_recurrence_exception`

### List Tools
`get_list`, `get_lists`, `create_list`, `update_list`, `delete_list`, `archive_list`, `unarchive_list`, `reorder_lists`, `get_list_health_snapshot`, `list_all_tags`, `rename_tag`, `merge_tags`, `delete_tag`

### Day Planning Tools
`propose_task`, `propose_task_deadline`, `withdraw_task_proposal`, `propose_daily_schedule`, `get_daily_schedule`, `save_daily_schedule`, `get_free_time`, `set_daily_briefing`

### Calendar Tools
`create_calendar_event`, `batch_create_calendar_events`, `update_calendar_event`, `delete_calendar_event`, `edit_scoped_calendar_event`, `delete_scoped_calendar_event`, `search_calendar_events`, `get_calendar_timeline`, `export_calendar_ics`, `add_calendar_event_exception`, `remove_calendar_event_exception`, `link_task_to_event`, `unlink_task_from_event`, `link_task_to_provider_event`, `unlink_task_from_provider_event`, `get_linked_events_for_task`, `get_linked_tasks_for_event`

### Habit Tools
`get_habits`, `create_habit`, `update_habit`, `delete_habit`, `reorder_habits`, `complete_habit`, `uncomplete_habit`, `skip_habit`, `unskip_habit`, `adjust_habit_completion`, `batch_complete_habits`, `get_habit_stats`, `get_habit_completions`, `get_habit_reminder_policies`, `upsert_habit_reminder_policy`, `delete_habit_reminder_policy`

### Memory Tools
`read_memory`, `write_memory`, `rename_memory`, `delete_memory`

### Review Tools
`get_daily_review`, `add_daily_review`, `amend_daily_review`, `get_review_history`, `get_weekly_brief`

### System / Context Tools
`get_overview`, `get_session_context`, `get_ai_changelog`, `undo_ai_change`, `get_recent_logs`, `get_sync_status`, `get_setup_status`, `complete_setup`, `get_guide`

### Preferences Tools
`get_preference`, `get_all_preferences`, `set_preference`, `delete_preference`

### Data Tools
`export_data`, `list_daily_backups`, `compare_with_daily_backup`

---

## Core Infrastructure

| Feature | Status | Notes |
|---|---|---|
| Pure-Swift core (LorvexWorkflow, LorvexStore, LorvexSync) | [SHIPPED] | `LorvexAppleCore` package via `LorvexCoreServicing` (`SwiftLorvexCoreService`) |
| SQLite persistence | [SHIPPED] | `LorvexStore` (GRDB) over `schema/schema.sql` |
| Canonical ai_changelog funnel for all MCP mutations | [SHIPPED] | Enforced in Swift `LorvexWorkflow` (`ChangelogWrite`); durable write-through is suppressed only by the user's explicit `off` privacy policy |
| CloudKit sync (read + write) | [SHIPPED] | Live mode runs on `CKSyncEngine`: outbound record export from the local outbox, the engine's private database subscription and change fetches, inbound record application, and engine-state checkpoints in SQLite; distributed builds still require CloudKit entitlement/container provisioning |
| HLC conflict resolution | [SHIPPED] | Typed HLC generation/receive, parse-first LWW gates, conflict logging, merge HLCs, and device-suffix collision detection |
| Idempotency cache (MCP write retry) | [SHIPPED] | In-memory 24h TTL + durable mcp_idempotency DB table backing for cross-restart replay |
| Prompt-injection fencing on MCP read responses | [SHIPPED] | Structured read payloads carrying user-controlled text are key-aware fenced through `SecurityFencing.fenceValue`, including task, calendar, list/tag, day-planning, habit, review, and memory reads |
| MCP argument normalization | [SHIPPED] | Before a tool runs, the dispatcher removes fence tokens from every string argument and checks each `enum`-declared argument (top level, array items, nested batch objects) against the tool's input schema; any other value fails with a `validation` error listing the allowed values |
| App Group widget snapshot sharing | [SHIPPED] | Requires LORVEX_WIDGET_APP_GROUP_ID |
| Managed App Group storage | [SHIPPED] | Every surface (app, MCP helper, widgets, App Intents, notifications) resolves the single Lorvex-managed App Group database via `DbLocator` — no external-DB picker or security-scoped bookmark. The only override is the dev `LORVEX_APPLE_DB_PATH`, honored on unsandboxed builds only; portability is export/import. `ManagedStorageInvariantTests` pins this |
| App Intents (Shortcuts, Spotlight) | [SHIPPED] | Every intent declares its lock-screen policy in its own body, where the build's metadata step reads it: navigation and capture run on a locked device, changes need the device unlocked, and content reads and exports need authentication on the device itself. `verify_system_entrypoints.py` checks each declaration against the intent's tier, and the Mac metadata step fails on an action without one |
| Siri reminder actions (macOS 27, iOS 27, iPadOS 27) | [SHIPPED] | Tasks and lists conform to Apple's reminders app schema, so Siri creates, changes, completes, reopens and cancels tasks and creates lists (`CreateLorvexSiriTaskIntent`, `UpdateLorvexSiriTaskIntent`, `DeleteLorvexSiriTasksIntent`, `CreateLorvexSiriListIntent`). A reminder's date is the task's planned day and time, a flag is priority P1, a link joins the notes, and a delete cancels (`SiriTaskMapping`). The actions are hidden from Shortcuts, which has its own. Verified by tests against the core and by the built app's intent metadata; what Siri does with them is not exercised by automation |
| EventKit mirroring (read) | [SHIPPED] | Settings exposes native all-except / only-selected calendar filtering before provider events enter the mirror |
| EventKit write-back (Lorvex calendar create/update/delete) | [SHIPPED — macOS only] | macOS writes Lorvex-originated events through to the dedicated EventKit calendar; iPhone/iPad are read-only (ingest for display, create Lorvex-native events only, never write to Apple Calendar). Provider-owned external events remain read-only mirrors everywhere |
| Notifications (macOS) | [SHIPPED] | |
| Notifications (iOS — scheduling parity) | [SHIPPED] | Task reminders, rich actions, permission recovery, and app-icon badge wiring |
| Habit milestones | [SHIPPED] | Streak/count milestone waypoints (auto-ladder + optional `milestone_target`). `create_habit`/`update_habit` accept `milestone_target`; `get_habits`/`get_habit_stats` expose the milestone metric, next waypoint, and progress; `complete_habit`/`batch_complete_habits` return `reached_milestone` |
| Defer-note history | [SHIPPED] | The free-text defer note persists into `ai_changelog` (reserved `_defer` object); `get_task` returns a read-only `defer_history` (note fenced) |
| Undo an assistant's edit of a task, event, list, habit or memory | [SHIPPED] | `undo_ai_change` takes a `get_ai_changelog` entry marked `undoable` (an assistant's task update, move to another list, task deferral, or update of an event, list, habit or memory with a recorded before-and-after) and restores each field that change moved to its earlier value, but only where the field still holds what the change set; a field edited since stays and is listed as kept. A task's fields are title, notes, priority, estimate, due, planned day and time, available from, tags, dependencies, and list (unless the earlier list was deleted or archived); an event's are title, description, location, url, color, type, person, attendees, and its schedule (dates, times, all-day flag, and time zone go back together as one field). A list's are name, description, color and icon; a habit's are name, encouraging line, rhythm (cadence and target count together), goal, color, icon and whether it is archived; a memory's are its title, unless another memory has it by now, and its text (`SwiftLorvexCoreService+UndoAICatalogChange.swift`). Deleting a memory removes its text from the log. A deferral restores the plan and defer history together. It can also resume the task and restore unchanged future reminders. Later edits and expired reminders stay as they are. The restore is logged and synced. A person's own change cannot be undone this way, nor an update that gave a repeating event another first day or pattern, or changed only part of a series (`SwiftLorvexCoreService+UndoAIChange.swift`). On Mac, [Assistant Activity](../USER_GUIDE.md) and Assistant Task Edits in a task’s More menu let you compare individual task edits, choose fields to undo, or reverse a deferral as one action. Assistant Activity does the same for a list, a habit, a memory and a one-off event; for an event it leaves out the type and person, which the app does not show. `batch_update_tasks`, `batch_move_tasks` and `batch_defer_tasks` log each task with its own before-and-after, so an assistant and a person can take back one task of a batch; Assistant Activity shows the batch as one row and offers Undo All. |
| Assistant change log | [SHIPPED] | Every assistant write is recorded in `ai_changelog`, listed on the Mac by day in the Assistant Activity window (Workspace menu, Settings > Assistant) in the app's language, and returned by `get_ai_changelog`; Today does not list it. The log is device-local, so iPhone and iPad have no such list. Task rows carry before/after enriched JSON, briefing rows the day's previous briefing text, and saved-schedule rows the previous planned dates and times, so the log shows what each change replaced. A task an assistant archived is in no list; its rows in the window restore it, and those of a task it completed or cancelled reopen it with its plan, future reminders, and dependencies (each task of a batch is logged with its own before-and-after) |
| Crash/diagnostics observability (MetricKit) | [SHIPPED] | A MetricKit subscriber persists crash/hang/CPU/disk diagnostics into `error_logs`; the iOS Settings surface shows a read-only Recent Diagnostics list |
| On-device failure diagnosis | [SHIPPED] | The iOS Recent Diagnostics feed also carries the `error`-level rows Lorvex logs itself, each tappable for its full detail; the Diagnostics summary adds the outbox's retrying depth and the newest transport error still attached to an unsynced row |
| Widget snapshot publishing | [SHIPPED] | One `WidgetSnapshotPublisher` engine in `LorvexWidgetKitSupport` drives every surface's App Group snapshot |
