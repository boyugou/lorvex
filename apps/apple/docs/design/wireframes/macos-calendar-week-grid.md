# macOS Calendar Week Grid — As-Built Wireframe

> ASCII transcription of the macOS calendar week grid, derived from the SwiftUI source.
> Current-state reference, not a redesign. Line numbers are intentionally omitted
> (they drift); cite files and types instead.

**Entry view:** `CalendarWorkspaceView.calendarColumn`
(`Sources/LorvexApple/Views/CalendarWorkspaceView.swift`) switches on
`mode: CalendarPresentationMode` and, for `.week` (and for `.day`, reusing the identical
view at `visibleDayCount: 1`), mounts `CalendarWeekGridView`
(`Views/CalendarWeekGridView.swift`). `CalendarWorkspaceView.body` itself is an `HStack`
of that calendar column plus, only while `store.selectedCalendarEvent` is set, a
trailing `CalendarEventInspector` panel — a read-only, calendar-local inspector
distinct from the main window's task/habit `.inspector` described in `macos-shell.md`.

**Backing state:** `AppStore.calendarTimeline: CalendarTimelineSnapshot?`
(`Stores/AppStoreCalendarState.swift`, stored in `AppStoreCalendarStorage`) and `AppStore.scheduledTasks`
(`Stores/AppStoreTaskDerivedState.swift`). The grid reads both directly — there is no
separate search-filtered projection for the calendar — and assembles them into
per-day columns with `CalendarGridModel.buildDays(...)`
(`Sources/LorvexCore/Support/CalendarGridModel.swift`), a platform-neutral layout
function shared with the iPhone day / 3-day view. A `nil` `calendarTimeline` shows the
loading overlay (`CalendarWorkspaceView`).

Scope note: this wireframe covers the **week time-grid** (`mode == .week`). Day mode
reuses the identical `CalendarWeekGridView` at `visibleDayCount: 1`; Month mode
(`CalendarMonthGridView`) is a different view and is not drawn here. Selecting a block
opens the read-only inspector described above; editing goes through
`CalendarEventSheet`, reached from the inspector's Edit button or from the
block's right-click menu.

## Layout (as built)

```
┌──────────────────────────────────────────────────────────────────────────────────┐
│ [‹] Jun 1 – Jun 7 [›]  [This Week]        Day | Week | Month              [ + ]  │  window toolbar
├──────────────────────────────────────────────────────────────────────────────────┤  (navigation · principal · primary action)
│ 📅 Calendar                                                                       │  CalendarWorkspaceHeader (title only)
├──────────────────────────────────────────────────────────────────────────────────┤  Divider
│                                                                                    │
│  ── grid (CalendarWeekGridView) ──────────────────────────────────────────────    │
│           │ SUN │ MON │ TUE │ WED │ THU │ FRI │ SAT │                              │  day-name header band:
│           │  1  │  2  │ (3) │  4  │  5  │  6  │  7  │   (today = tinted circle)     │   weekday, day number,
│           │2 hr │     │1 hr │ 30  │     │     │     │   workload caption           │   workload caption
│           │     │     │     │ over│     │     │     │   (blank when day is empty)  │
│           ├─────┼─────┼─────┼─────┼─────┼─────┼─────┤                              │  Divider
│  all-day  │▐Evt │┊Tsk┊│ +2  │     │     │     │     │   event pill (solid rail),   │  all-day strip
│           │     │     │     │     │     │     │     │   task pill (dashed), each   │
│           │     │     │     │     │     │     │     │   column's own "+N" pill     │
│           ├─────┼─────┼─────┼─────┼─────┼─────┼─────┤                              │  Divider
│  ┌ scroll region (24h, hourHeight=56) ─────────────────────────────────────────┐   │
│  │ 6 AM│     │     │     │     │     │     │     │                              │   │
│  │     │     │▐────┤     │     │     │     │     │  hour gutter ≥ 50pt +        │   │
│  │ 7 AM│     │▐ Evt│     │     │     │     │     │  7 day columns, each up to   │   │
│  │     │     │▐ 7a │     │┊○Tsk┊     │     │     │  3 overlap lanes             │   │
│  │ 8 AM│ ─ ─ │▐────┤ ─ ─ │┊    ┊ ─ ─ │ ─ ─ │ ─ ─ │  hour grid lines             │   │
│  │     │     │     │═════│┊    ┊ ← red now-line + dot on today's column          │   │
│  │ 9 AM│     │     │     │┊    ┊     │     │     │        (+2)                  │   │  +N overflow badge
│  │     │     │     │     │     │     │     │     │       (events + tasks past   │   │  (lane 3 and beyond)
│  │10 AM│     │     │     │     │     │     │     │        3 lanes, tap → popover)│   │
│  └──────────────────────────────────────────────────────────────────────────────┘   │
└──────────────────────────────────────────────────────────────────────────────────┘
```

`▐` marks an event block's solid tint fill and colored left rail; `┊ ┊` marks a task
block's or task pill's hollow dashed "calendar task surface" outline with a leading
completion circle. When every visible day is empty, a banner sits over the top of
the empty grid; see "Empty / unauthorized banner" below.

## Regions

| Region | What it renders | Data source (model field / store prop) | View file |
|---|---|---|---|
| Workspace header | The title "Calendar" with a calendar icon. The header only names the surface: the grid shows every event and planned task itself, so a count would restate it | — | `CalendarWorkspaceHeader` in `CalendarWorkspaceNavigationBar.swift` |
| Toolbar navigation group | `chevron.left` · range chip · `chevron.right`, plus a "Today / This Week / This Month" jump shown only while not viewing the current period | `anchorDate`, `weekRangeTitle`, `monthRangeTitle`, `isViewingCurrent`, `step(_:)`, `jumpToCurrent()` (`CalendarWorkspaceView.swift`) | `CalendarWorkspaceToolbar` in `CalendarWorkspaceNavigationBar.swift` |
| Range chip | Week/Month mode: the visible range; Day mode: the anchor date. Opens the month popover; picking a day re-anchors to its period | `LorvexDateChip(style: .toolbar)` | `LorvexDateChip.swift` |
| Toolbar principal slot | Segmented Day / Week / Month toggle | `mode: CalendarPresentationMode` | `CalendarModePicker` in `CalendarWorkspaceNavigationBar.swift` |
| Toolbar primary action | `plus` Create Event | `CalendarEventActions.beginCreating(store:)`: the create sheet on `store.newCalendarEventDraft()` | `CalendarWorkspaceToolbar` |
| Trailing panel | A single fixed-width space for unplanned tasks and event details. Opening an event takes over the pane, and closing it brings back the task rail if it was open | `store.selectedCalendarEvent`, `calendar.workspace.planRail` | `CalendarWorkspaceView.swift`, `CalendarEventInspector.swift`, `CalendarPlanRail.swift` |
| Day-name header band | Per-column weekday (`EEE`) and day number (today gets a tinted circle), with a workload caption underneath: the day's meeting + task time ("2 hr", "45 min"), or that length plus "over" once it exceeds the working window, in the overdue tint; the line is reserved but blank when the day has nothing planned, so day numbers stay level | `columns: [CalendarGridDay]`; `CalendarWeekDayLoadCaption` (built from `CalendarWeekGridView.weekLoad(_:)`) | `CalendarWeekGridChrome.swift` (header); `CalendarWeekGridDayLoad.swift` (caption + load math) |
| All-day strip | Per-column event pills (solid tint fill + colored rail) then task pills (dashed "calendar task surface" outline with a leading completion circle). A column shows up to its row cap, three until the person changes it; with more, it shows one fewer and gives the last row to its "+N" pill. The strip is as tall as its busiest column, and the rule under it is its bottom edge: dragging it sets the cap a row at a time, from two up to the busiest column's items while three hours of the grid stay on screen, and a double-click puts back three. The cap is stored per Mac and shared by Day and Week; Today's day rail keeps three | `day.allDayEvents`, `day.scheduledTasks`, `calendar.workspace.allDayRows` | `CalendarWeekGridChrome.swift`, `CalendarWeekGridAllDayRows.swift` |
| All-day overflow pill | A column's own "+N" pill once its all-day events and tasks number more than the row cap; opens a popover listing the hidden events and tasks, each tappable to open | `CalendarAllDayRows.shown(events:tasks:cap:)` | `CalendarWeekGridChrome.swift` |
| Hour gutter | 24 right-aligned localized hour labels | `hourLabel(_:)` | `CalendarWeekGridChrome.swift` |
| Opening position | The time axis opens on the anchor hour (one hour before the clock when today is shown, or the content-based anchor for other dates), snapped to the last whole hour a tall window can reach, and follows that hour until the person scrolls | `CalendarGridModel.initialScrollAnchorHour`; `CalendarTimeAxisGeometry`, `CalendarTimeAxisTracker` | `CalendarWeekGridView.swift`; `CalendarWeekGridTimeAxis.swift` |
| Day column | One column: hour grid lines, the now-line, the empty-slot interaction layer, event blocks, task blocks, and the overflow badge, layered in that z-order | one `CalendarGridDay` | `CalendarWeekGridView.dayColumn` |
| Hour grid lines | 24 stacked `hourHeight`-tall rows, each with a top divider and a fainter half-hour divider | constant `0..<24` | `CalendarWeekGridHourCell` in `CalendarWeekGridComponents.swift` |
| Empty-slot interaction layer | A transparent hit layer beneath the blocks: tap → fit a draft to the gap; drag → create with a custom duration | `createAt(date, minutes, duration)` (from `CalendarWorkspaceView`) | `CalendarWeekGridView.dayColumn`; gestures in `CalendarWeekGridGestures.swift` |
| Drag-to-create ghost | Translucent dashed preview block with a start–end time label, shown only in the column being dragged | `CalendarWeekGridView.CreateDraft` | `CalendarWeekGridView.dayColumn` |
| Timed event block | A positioned, colored block (title, and the start time once tall enough) at its lane offset; a small hint icon marks an editable block that cannot be dragged (recurring or multi-day), whose times change only through the edit sheet | `CalendarGridTimedBlock` (`startMin`/`endMin`/`lane`/`laneCount`/`event`) | `CalendarWeekGridEventBlock.swift` |
| Timed task block | A scheduled task at its time, in the accent tint on the dashed "calendar task surface" outline rather than an event's solid fill and rail, sharing the day's overlap lanes with event blocks; a leading circle completes or reopens it in place | `CalendarGridTaskBlock` (`startMin`/`endMin`/`lane`/`laneCount`/`task`) | `CalendarWeekGridTaskBlock.swift` |
| Resize handles (top/bottom) | Drag grips on an editable, single-day, non-recurring timed event block; visible on hover or selection, with an always-live hit area and resize cursor | `event.editable && !allDay && !supportsScopedMutation && !isMultiDay` | `CalendarWeekGridEventBlock.swift` |
| +N overflow badge | A capsule "+N" at the earliest hidden block's row once a day column holds more than 3 overlapping lanes of events and tasks combined; opens a popover ("Hidden events") listing that day's hidden tasks, then its hidden events, each group in time order | `day.timedBlocks` / `day.taskBlocks` filtered to `lane >= maxDisplayedLanes` (3) | `CalendarWeekGridView.overflowBadge` |
| Now guide | A red dot and 1.5pt line on today's column, a faint 1pt guide at the same minute on every other day, ticking once a minute | `TimelineView(.periodic(from: .now, by: 60))` | `CalendarWeekGridChrome.swift` |
| Empty / unauthorized banner | A banner over the top of the grid when every visible day is empty: "Calendar Access Off" with an Open Settings button while EventKit access needs recovery, otherwise an "Open Week" / "Open Day" prompt with a Create Event button | `EventKitAuthorizationHelper().needsSettingsRecovery`; `columns.allSatisfy(\.isEmpty)` | `CalendarWeekAuthorizeOverlay`, `CalendarWeekEmptyOverlay` in `CalendarWeekGridComponents.swift` |

## Interaction (as built)
- Tap an empty slot → open an editable draft at the nearest quarter hour within that gap. Allow up to an hour, ending by the next timed task, event or midnight. Use the whole gap when it is shorter than fifteen minutes.
- Drag empty space → sketches a dashed ghost; release commits a create whose duration is the dragged span, snapped to 15 minutes and floored at 15 minutes. A drag shorter than one snap row falls back to the same tap at the initial press point instead of committing a sliver event.
- Tap, or press Return/Space on, a timed event block, a resize handle, or an all-day event pill → `selectEvent`, which toggles `store.selectedCalendarEventID` and opens or closes the read-only event inspector panel. Right-click offers "Open Details" (the same action as a tap) and, when the event is editable, "Edit" (opens `CalendarEventSheet`) and "Delete". The inspector's Edit button opens the same sheet.
- While event details are open, the toolbar's "Unplanned Tasks" control returns directly to the task rail. If the rail was already open, its search and scroll position are restored. The grid keeps the same width throughout the switch.
- Tap a timed task block or an all-day task pill → `openTask(block.task)`, which opens the task; a leading circle on either completes or reopens the task in place without opening it.
- Drag a timed event block (single-day, non-recurring, editable only) → a live `rescheduleDraft` preview; vertical movement changes the start time, horizontal movement shifts days; release commits through `store.rescheduleCalendarEvent(...)`. An editable recurring or multi-day block shows a small hint icon instead, and its times change only through the edit sheet; a read-only event does not move.
- Drag the bottom or top edge of an editable event block → resizes the end or start time, snapped to 15 minutes and floored at 20 minutes (`CalendarGridModel.minBlockMinutes`), so a resize can never make a block shorter than the grid's own render floor.
- A move or a resize of an event registers one undo named "Move Event", which writes the event's previous start and end back and leaves its title, location, and notes as they are by then; the undo can be redone. An event deleted in between is left alone.
- Drag a timed task block (not finished) → the block follows the pointer in 15-minute steps and across columns, with the same live preview as an event block; release plans the task there through `store.planTasks(ids:on:time:undoManager:)`, keeping its length. A drag shorter than one step changes nothing.
- Drop a task (an all-day pill, or a task row dragged from a list) on a time in a day column → the column shows a line and the start time under the pointer; release plans the task on that day from that quarter hour. The task keeps its own length when it already has a time, else takes its estimate (half an hour with none); several dropped tasks stack one after another.
- Drop a task on a day's all-day strip → the task is planned on that day without a time; a task that had a time loses it. Every day column is a drop target, both on its strip and on its time axis.
- Month chips and cells carry right-click menus: an event chip shows `CalendarEventContextMenu` (Open Details, and Edit and Delete for a Lorvex-owned event; the week grid's blocks use the same view), a task chip shows `WorkspaceTaskContextMenu`, and a day cell shows Create Event for that day (an event today starts at the next full hour, another day at 9 AM) and exposes it as a VoiceOver action.
- Month cells take task drops the same way: a task dropped on a day is planned for it and keeps its own time; an open task chip drags to another day. The toolbar's "Unplanned Tasks" toggle shows `CalendarPlanRail` beside the grid in every mode: the open tasks with no planned day, in the canonical order, as the shared task row (completion circle, context menu, drag), with a search across all eligible tasks and Load More after each group of 40. It reloads on every task change while shown, and the choice persists (`calendar.workspace.planRail`).
- Every plan change from the grid registers one undo named "Plan Task", which restores each task's previous day and time; the undo can be redone. Finished and cancelled tasks never move.
- Tap a day's timed-grid "+N" overflow badge → opens a popover listing that day's hidden tasks, then its hidden events, each group in time order. Picking a task calls `openTask`; picking an event calls `selectEvent`. A read-only event's row is disabled and shows no pencil icon.
- Tap a column's all-day "+N" overflow pill → opens a separate popover listing that column's hidden all-day events and tasks.
- An all-day task pill's context menu adds "Plan a Day Later" and "Plan a Week Later" alongside Open Task and Complete/Reopen; a timed task block's context menu adds the same two items (the block keeps its time on the new day), except on a finished task.
- Every task row's shared context menu (`WorkspaceTaskContextMenu`, so the Unplanned Tasks rail too) has a "Plan Task" submenu — Today, Tomorrow, In 3 days, Next Week — for a pointer or keyboard that cannot drag. It calls `store.planTasks(ids:daysFromToday:undoManager:)`: the day counts from the product's logical today, the task keeps its time, and the change is the same undoable "Plan Task" action. The Task menu in the menu bar carries the same submenu for the whole selection (`LorvexTaskCommandContext.planSelection`, undo through the key window's undo manager), with no keyboard shortcut. `TaskPlanDayChoice` lists the four choices once for both menus. The submenus are disabled for finished and cancelled tasks.
- The time axis opens on `CalendarGridModel.initialScrollAnchorHour(...)`: one hour before the clock when today is shown, or the content-based anchor for other dates. A week change scrolls there again, and the axis follows the anchor until the person scrolls it.
- Prev / Next / "Today or This Week" change the anchor date, which reloads only the visible range.
- ⌘← / ⌘→ on the toolbar chevrons step the visible period: a day in Day mode, a week in Week mode, a month in Month mode.
- The View menu carries the Calendar's other toolbar controls while a window shows the Calendar (`CalendarViewCommands`, fed by the focused scene value `LorvexCalendarCommandContext` that `CalendarWorkspaceView` publishes): the jump back to the current period (⌘T, disabled when the visible period already holds today), an inline Day/Week/Month choice, and Show/Hide Unplanned Tasks (⌥⌘U). The items drive the same `mode` and `planRail` settings as the toolbar, and are absent from the menu on every other workspace.
- An empty week or day shows the banner described in the Regions table above.

## Notes for improvement (analysis — NOT yet implemented)
- Overlap clusters beyond 3 lanes rely on the "+N" popover rather than an expanded-column view; a denser inline layout could still help very busy days.
- Keyboard navigation covers period paging (⌘←/⌘→) but not the grid itself: there is no arrow-key way to move slot-by-slot through a day column, and no focusable "now" target.
