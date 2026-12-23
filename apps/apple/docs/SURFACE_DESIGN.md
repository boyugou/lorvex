# Lorvex Apple — Surface Design Spec

This document defines what each Apple surface *should be*, the role it plays in
the product, and the bar for "done." Lorvex is an AI-first planner: the MCP host
is the primary **write** interface; the apps are the **read / review / today /
capture** surfaces with low-friction human actions. Every surface is scoped to
what that device is genuinely good at — not a uniform port of the macOS app.

The right-hand "Status" column reflects the honest audit: ✅ done,
◑ partial, ✗ missing.

---

## macOS — the command center

The full instrument panel. This is where a user reviews everything, plans the
day, works through Today's list, and drives keyboard-first workflows.

- Sidebar with the active workspaces: Today, Calendar, All Tasks, Review, and
  Habits (⌘1 to ⌘5), then the user's lists as task scopes. A pinned footer
  holds Memory (⌘6), which shows its selection there while open, above
  Settings. ✅ The Lists catalog has no sidebar row: lists are managed inline,
  with the catalog reached via ⌘K and the Navigate menu. Today's schedule and
  its tasks live inside Today, not as a separate workspace.
- Multi-window: detached list windows, dedicated workspace windows, and floating
  task "stickies". ✅
- Menu bar extra: today and the week ahead — date, a Today / Next 7 Days
  switch, quick-add, today's schedule, tasks, and habits with one-click
  complete and check-in, the agenda of the next seven days, and Open / Quit. ✅
- Quick Capture: a floating one-field window over whatever app is frontmost,
  opened by an optional system-wide shortcut (preset chords with Space, off by
  default), File → Quick Capture (⌥⌘N), the Command Palette, or the Dock menu.
  It takes the keyboard without activating Lorvex, reads the line like every
  capture field, shows the recognized details under the field, and confirms the
  list the task landed in before it closes. ✅
- Open at Login: a switch in Settings → General, under the Quick Capture group,
  that registers the app as a login item. It reads the system's state each time
  the app becomes active, shows an item that waits for approval as on with a
  row and a button to the Login Items pane, and, when a change did not take,
  says so in the footer and shows where the item really is. ✅
- Full command menus + keyboard shortcuts. ✅
- Command Palette (⌘K): search and navigation in one field, as tall as its
  results. Return opens the best match; a line nothing matches, or one that
  names a day, a time, a list or another detail, becomes a new task, and ⌘Return
  creates one from any line. ✅
- Settings: a sidebar of seven panes (General, Permissions, Calendar, Cloud
  Sync, Assistant, Data, Diagnostics), the current one named in the window's
  single toolbar row. Every control, action buttons included,
  sits at its row's trailing edge, and the copy that explains a control is the
  footer under its group. ✅
- Habit inspector, built from the task inspector's kit: the check-in ring with
  the name and encouragement typed in place; the period's standing (or, for a
  habit counted several times a day, a stepper for today's count) beside a "…"
  menu; Repeat, Reminder, and Goal rows edited in popovers; then Progress
  (streaks, check-ins, the 30-day share, the next milestone), History (the
  newest weeks of a year of days, filling the panel's width), and By Weekday
  (each weekday's share of its plan over twelve weeks, with the strongest and
  weakest day named). ✅
- Habit milestone waypoints (streak/count auto-ladder + optional user target) with
  a progress bar, a goal picker, and a celebration when a waypoint is crossed on
  both macOS and the iPhone/iPad habit surfaces. ✅
- List and habit drag reordering with persistence. ✅
- Global transient error toast. ✅
- Main-window toolbar actions and search stay before the native inspector
  tracking separator, which follows its live width. Calendar and Review mode
  controls center within the workspace; search narrows and collapses natively
  when that workspace has less room. The inspector toolbar stays empty. ✅
- Calendar opens in Day, Week, or Month, chosen with the toolbar's mode control,
  stepped by the visible period, and reset with Today, This Week, or This Month.
  The View menu repeats the mode choice and holds the reset (⌘T) and the
  Unplanned Tasks column (⌥⌘U) while a window shows the Calendar. An event or
  task on the week and month grids opens its context menu on a right-click; a
  month day also offers Create Event. ✅
- On the Mac Week and Month grids a continuous all-day event spans the
  dates it occupies on each visible week. Arrows at the ends signal that it
  continues beyond the row. Select anywhere on the strip to open the event.
  Drop a task on it to plan for the date under the pointer. Week clears the
  task's time in the all-day area. Month keeps its time. ✅
- The Calendar day and week grids draw the day's timed tasks on the clock: each
  task's saved time sits in the day's lanes beside the calendar's events, in
  the accent tint (the block the clock is inside on today gets a heavier rail;
  a completed task's block fades and strikes through). A task drawn on the clock
  leaves the all-day strip, so it appears once. Every day's header carries its
  load against the day hours: a short bar filled by the share its meetings and
  tasks take, or "45 min over" in the overdue tint, with the full sentence
  ("4 hr 35 min planned, 10 hr 25 min free") as the tooltip and VoiceOver
  label — the same arithmetic as the iPhone Calendar strip and Today's
  overrun headline. In the week that holds today, the days before it step
  back: their day numbers and bars take the secondary style, as their
  weekdays already do, and every word stays legible. Today's blocks follow
  the day's saved times, so setting or clearing times on Today updates the
  grid without a reload. ✅
- The task inspector's "Do on" value reads the task's saved time when it has
  one ("Today at 9:45 AM"), so a timed task never shows a bare "+ When". ✅
- Today is a column of the day's tasks with the day's schedule on a time
  grid in a rail beside it; every task is a row of the column once, and the
  window's trailing panel opens only for a selected task's or event's detail.
  The column opens with the date and a line of facts ("5 tasks left · about
  3 hr 30 min of work · 2 events"; the estimate drops out while the
  overbooked decision below states it), then the day's briefing when the
  assistant wrote one (`set_daily_briefing`), in the system face under the
  sparkles glyph — the same line the widgets show under their title. When the
  day holds more estimated work than the free working time left, one decision
  follows, offering to move the least urgent work to tomorrow. Suggested
  times, while one waits, stand next. Then the tasks in one list with no
  headers: started first, then the canonical order, a timed task with its
  time leading the metadata. Then the quick-add field, then Done, which folds
  on request. A row reveals its Start (or Pause) button and its Defer button
  on hover. Arrow keys follow the column's rows in that on-screen order.
  A task completed on Today, by its circle, the Complete command or a batch,
  shows done at once and keeps its place, in the list, at the top, or on the
  schedule. Today's column stays as it stood at the click, its count of what
  is left included, until 1.5 s after the latest completion; the finished rows
  then move to Done together. A run of completions therefore moves no row
  under the pointer, though a change from elsewhere to another task, such as
  an assistant's edit or another device's, shows as it arrives. The hold is
  Today's alone: the menu bar and the widgets show the task done as soon as
  the write returns. Clicking a finished row's circle again, or ⌘Z, shows it
  open where it stands. ✅
- The rail (`TodayDayRail`) is the Calendar's day grid for today: calendar
  events and timed tasks drawn to scale under a "Schedule" label, a red line
  where the clock sits, and free time as the room between blocks. It opens
  one hour before the clock, or on the day's earliest block when that is
  earlier, and follows that hour until the person scrolls it. A block moves
  and resizes by dragging, a task dragged from the column takes the time it
  is dropped on, a click or a drag on free time starts a new event, and a
  click on a block opens it in the inspector. The rail takes what is left
  once the column has its 720 pt of text and its insets, between 320 and
  460 pt (`TodayPageLayout`). An all-day strip stands above the grid on a day
  with an all-day event. While the inspector is open it takes the rail's place
  unless the pane beside it, at the inspector's own width (up to 500 pt for a
  task), holds the column's full width and the narrowest rail, so the column
  keeps its rows; the rail returns scrolled to where the person left it when
  the inspector closes. Where the rail stays, it narrows as the inspector
  slides in and widens as it slides out, and the column keeps its full width.
  ✅
- In a window too narrow for a 480 pt column beside the rail, the schedule
  stands in the column instead, under a "Schedule" label above the tasks
  without a time: events and timed tasks as rows in time order, a red line
  where the clock sits, and the finished rows that open the day folded behind
  "N earlier". An event row puts a bar in its calendar's color where a task
  has its circle, and the arrow keys stop on events too. Opening the
  inspector never moves the schedule between the column and the rail; the
  page decides again when the inspector closes. Today in a window of its own
  (⌥⌘1) keeps the schedule in the column at any width: that window has no
  inspector or event sheet for a block to open in. ✅
- ⇧⌘S starts or pauses the selected task; ⇧⌘D defers it to tomorrow. Both also
  reach from the row's hover buttons, its context menu, and the task detail's
  action row. ✅
- The toolbar's Suggest Times control lays today's open tasks into the free
  working time from the clock onward, around meetings: each task, in Today's
  order, takes the earliest free time that holds it, so a short task can fill
  a gap a longer one did not fit; a timed task already under way keeps its
  place, a task without an estimate takes 30 minutes, and a task whose time
  passed unfinished is placed again. When there is work to fit around
  saved times, Today preserves upcoming blocks first and offers Keep
  upcoming times only if turning it off changes the draft.
  The suggestion waits in the column,
  above the task list beside the rail or above the in-column schedule, until
  accepted or dismissed. Once any task has a time,
  the control becomes a split button whose menu holds Clear Times, which
  removes the day's times without moving any task off the day (⌘Z undoes it). ✅
- Workspace loading states for async panes. ✅
- Daily Review opens on a dated journal. The reflection grows as the user
  writes, with optional wins, blockers and learnings and a saved indicator.
  The two optional ratings sit below the entry. The review shows the day's
  calendar occurrences, checkable habits and tomorrow's agenda alongside the
  entry in a wide window and below it in a narrow one. An occurrence opens
  its time, location and notes in a popover over the journal; a button there
  shows it on its own day in Calendar. Completed tasks and open work planned
  for or due that day follow the ratings.
  Older entries show their saved prose and recorded ratings. ✅
- Weekly Review shows what moved forward, daily entries, overdue and deferred
  work, and the week ahead. Each daily entry opens its day. ✅

## iPhone — capture, glance, today

Thumb-first. The phone is for *getting things in* and *staying on today*, not
deep editing. Tab-first with `NavigationStack`.

- Tab bar is Today · Calendar · Tasks · Review plus a round ＋ — the daily-driver
  surfaces are first-class, not buried. Today's list and its optional schedule
  live inside Today (interleaved with EventKit). ✅
- Calendar has three modes, and a switch between them keeps the day. Day and
  Week are one time grid that differs only in how many days it shows: Day
  (the default) is one day on a phone held upright, swiped by day under a
  week strip, and three days on a phone on its side; Week is the seven days
  of a week, swiped by week, and tapping a day's header opens that day in
  Day. Month is six weeks of days, swiped by month, each day marked with a
  dot per event and a ring per task, over the agenda of the chosen day; a
  swipe chooses the month's first day (today in today's month), and a task
  dragged from the agenda onto a day is planned there. Above every grid sits
  one row: the month (or the week's range) and a Today button that keeps its
  slot, hidden while it has nothing to do, so nothing moves when it appears.
  The toolbar holds only the Day/Week/Month control, centered, and New Event,
  which on a phone stands at the bar's leading edge so the control has room
  in every language. The grid's all-day row is as tall as its pills, up to a
  limit, then scrolls; on a phone on its side each column header puts the
  weekday and the date on one line. ✅
- The grid draws each day's timed tasks as blocks beside the events — a plain
  outlined card with the task's priority ring, which completes it, in the accent
  while the block is running. A block opens its task; the day's times themselves are
  suggested, saved, and cleared on Today. On the Mac a block also moves by
  drag, in 15-minute steps and across days, and a task dropped on a time in a
  day column takes that time, keeping its length; every placement goes through
  one undoable "Plan Task" action. A toolbar toggle shows a rail of the open
  tasks with no planned day beside the grid; each row drags onto a time, a day's
  all-day row, or a month cell. ✅
- Today opens with the date and a tappable summary of the remaining work.
  The event count sits outside that button. The assistant's optional briefing
  and the current or next appointment lead into the tasks, habits, and Done.
  Open the full day from Schedule in the toolbar. On its side a phone can
  show the brief and the tasks beside each other, with independent scrolling.
  Task rows keep the same swipe and long-press actions as in lists. ✅
- Habits are listed by what is open. A habit pinned to weekdays rests on
  its other days; a monthly habit appears from its day of the month until it
  is done; a times-per-week habit stays until the week's quota is met. Each
  leaves the Today habit grid, the Mac menu bar, the widgets and the watch
  when it is not open, unless it was checked in that day
  (`LorvexHabit.isListed(on:)`). The day reviews' habit grid and count take
  the habits that were due that day or checked in that day
  (`LorvexHabit.isReviewed(on:)`), so a day a habit was not due never reads as
  that habit missed. The Habits pages keep listing every habit. ✅
- The leading swipe starts or pauses a task; the trailing swipe defers it to
  tomorrow. Both also reach from the context menu and the task detail. ✅
- The schedule sheet's ⋯ menu holds Suggest Times, which lays today's open
  tasks into the free working time from the clock onward around meetings by
  the same rule as on macOS (each task, in Today's order, takes the earliest
  free time that holds it; a timed task already under way keeps its place, an
  estimate-less task takes 30 minutes, and a task whose time passed
  unfinished is placed again). Keep upcoming times compares the same two
  drafts as on Mac. Once a task has a time, the menu also offers Clear
  Times, which asks for confirmation and then
  removes the day's times without moving any task off the day. A suggestion
  waits above the schedule with its own Use and Dismiss controls. ✅
- The calendar agenda's task rows state the day's time fact: the task's saved
  time when it is planned that day, else its estimate, plus "Due" on its due
  day; nothing else. ✅
- Quick capture is the round ＋ in the tab bar (a sheet), also raised from the
  task empty-state, ⌘N, the Home Screen action, and the Quick Capture control
  — capture is an action, not a tab. ✅
- Settings › Data Export exports the events from today through the next 30
  days as an `.ics` file (Export Calendar, then Share Calendar). ✅
- Task detail is edited where it stands. The circle beside the title
  completes or reopens the task, a tap on the title or the notes writes in
  place and leaving the field saves, and each set field is a row (icon, name,
  value; the same order and symbols as the macOS inspector) that opens its
  own editor. An Add Detail menu ends the list with the unset fields, notes,
  a checklist, and a reminder; those sections appear once they have content.
  Create sheets for task/list/habit/event. ✅
- Memory opens from a row on the Tasks tab home, alongside Lists; Settings
  opens from a toolbar button on Today. ✅
- Settings, diagnostics, privacy and acknowledgments, data export/import, and notification toggles. ✅
- A read-only "Recent Diagnostics" list on Settings over the `error_logs` ring:
  the crash/hang/CPU/disk rows the MetricKit subscriber persists, plus the
  `error`-level rows Lorvex writes itself. A row names its origin, and tapping
  one expands its full sanitized detail. Background failures — a Cloud Sync
  cycle above all — keep their technical detail out of the user-facing status
  line and route it here, so this is where they become diagnosable. ✅
- The Diagnostics summary reports the outbox's pending depth, how much of it has
  already failed an upload attempt, and the newest transport error still
  attached to an unsynced row. ✅

## iPadOS — the middle instrument

Keyboard- and pointer-aware; closer to macOS than iPhone. Should exploit the
larger canvas, not stretch the phone.

- The same tab bar as iPhone (Today, Calendar, Tasks, Review, +), drawn as the
  floating bar at the top of the window. ✅
- Today places the schedule beside tasks when both columns have room. Narrow
  windows and accessibility text sizes open Schedule from the toolbar. The
  pane and sheet share timed tasks, calendar events, suggestions, and the
  actions to suggest or clear times. The sheet and task draft stay open
  through window size changes. ✅
- Tasks workspace uses a query-backed status/search browser; on iPad regular
  width it presents a persistent task list and detail pane instead of stretching
  the phone push flow. ✅
- Calendar Week can display a chronological agenda or a seven-day time grid.
  The agenda opens by default at accessibility text sizes. Each presentation
  uses the same visible week and event editor. ✅
- Calendar's Day mode uses a regular-width agenda workspace: the 2- or 3-day
  time grid remains primary while a pinned agenda inspector lists the visible
  days that have something on them (and today whenever it is visible), with
  quick create/edit affordances. Week mode is the seven-day grid across the
  whole window. Month mode stands the chosen day's agenda beside a grid whose
  days name their events and tasks, as many as fit and then "+N"; in a
  window narrower than 860pt the agenda sits under the grid. ✅
- A list opens as the Tasks workspace scoped to it, the same screen whether
  the Tasks home, a deep link, Handoff, or a newly created list opens it: the
  list's description reads under its title, and a List Actions menu holds Edit
  List and Delete List (never for the Inbox; disabled, with the reason, while
  the list holds tasks). At regular width it keeps the task list beside the
  selected task's detail. A link to a list that no longer exists says List Not
  Found. ✅
- Habits uses a regular-width split workspace with the active habit catalog
  pinned beside progress metrics and completion/edit/delete controls. ✅
- Memory uses a regular-width split workspace with save controls and a complete
  memory catalog pinned beside selected content, metadata, and delete controls. ✅
- Hardware-keyboard shortcuts: ⌘R, ⌘N, ⌘1-⌘4 for the tabs in bar order, ⌘5 Habits, ⌘6 Memory,
  and ⌘, Settings, numbered as on the Mac. ✅
- **Bar for done:** keep tuning density, visual hierarchy, and pointer/keyboard
  ergonomics across the shipped iPad workspaces.

## Apple Watch — wrist glance + one-tap actions

Glanceable Today list and one-tap actions (complete, defer, capture).
Complications on the face.

- Root view: Today's list led by its lead task, then habits and capture as
  further pages; each task completes, starts or pauses, defers, or cancels. ✅
- Complication (circular/rectangular/inline/corner). ✅
- On device, the watch reads the App Group snapshot and forwards mutations to
  the phone through `WCSession`; the phone applies the write and publishes a
  fresh snapshot. ✅ Snapshot-only previews remain read-only by design.
  The watch retains a sent action until the phone returns a matching
  application acknowledgement. Lost replies retry the same command, which
  the phone can answer from its durable receipt without repeating the action.
- Phone-pushed snapshots write into the watch App Group and reload WidgetKit
  timelines immediately; complication providers also use periodic refresh
  policies when no push arrives. ✅
- A phone snapshot carries the last terminal Watch command from each
  installation, captured with the same revision as its tasks and habits.
  The watch overlays commands after its own sequence bound, including applied
  commands whose acknowledgements arrived before the replica. A caught-up
  replica clears those applied commands from the journal. Older snapshots
  still use receipt time for pending habit check-ins.
- A phone snapshot also carries the day after its own: the tasks that will be on
  Today if nothing changes, the habits with nothing checked in, and the counts.
  At midnight the watch app and the complications turn to it, since the phone
  app is usually asleep then and the watch cannot read its database. The copy's
  age keeps counting from when it was made. ✅
- The Digital Crown moves through the watch's pages — Today, then habits, then
  capture — and scrolls each page's list, so every task is reachable without
  hidden gestures. ✅
- A plus button beside the clock on Today and on the habits opens the system's
  text input, and its Done adds the task: one tap from opening the app. A note
  at the bottom repeats the title for three seconds, since dictation can
  mishear and the task goes to the inbox, not to the page in view. A title that
  could not be saved waits in the capture page's field with a button to try
  again, and the plus button then leads there. ✅
- The lead is the phone's: a task whose saved time contains the clock, else
  the first task on Today, so the wrist and Today's page agree on what leads.
  While the lead's time runs, it heads the page with its title, "Until" and
  the time it ends, and a ring that fills as the time passes and completes the
  task when tapped; every other task is a row whose circle completes it.
  Tapping a task's title opens its actions — Complete, Start or Pause,
  Tomorrow, and Cancel — forwarded to the phone over `WCSession`; a row's
  swipes reach the same actions, leading Start or Pause and trailing Tomorrow.
  With nothing left, the page says so and counts what got done. ✅
- Headless QA: `script/watch_sim_build.sh` builds the watch app for the
  simulator and `script/watch_sim_screenshots.sh <outdir> today habits
  capture actions` launches it with `-lorvexUIPreview`, a DEBUG sample day the
  app writes itself, so no paired phone has to push a replica (`actions` is
  Today with the lead task's actions sheet open, not a separate page). Run it
  on its own: under load the watch simulator misses launches. ✅

## Widgets — multiple kinds, configurable, interactive

A productivity app earns its home screen with more than one widget.

- Today widget (small, medium, large, and the Lock Screen families) in the
  calm page grammar. Small shows the lead task alone: its circle (the Done
  control, a filling ring while its time runs) beside the task's line, the
  task's title under them, and one quiet line for how many follow. Medium
  opens with the lead's circle and title over a line naming the widget and
  the task's time ("Today · Until 10:30 AM"), then the tasks after it in
  Today's order, each with its own circle on the ring's axis and its time or
  estimate at the trailing edge, then one of the day's events still ahead, a
  timed one first; with fewer than two tasks under the lead it lists as many
  events as fit. Large opens with the widget's name and the
  assistant's briefing in its serif voice, then the lead and the tasks after
  it, then up to three of the day's calendar events still ahead (an all-day
  event first, then by start), each with a bar in its calendar's color where
  a task has its circle and its time at the trailing edge ("Until 3:00 PM"
  in the accent while it runs), and closes with how much got done today.
  The events stay while two tasks fit above them, so the tasks after the
  second give way first; a widget configured with a list shows none. A task
  handed to the assistant leads its time with the sparkles glyph, and reads
  "Replied" in the accent once the assistant handed it back. When no task leads (nothing
  runs, is started, or is timed later today), every size names the widget
  and the work the tasks left hold, and lists Today from its top; medium
  and large also say how many are left. Small names the top two, each title
  on up to two lines, and its foot counts the rest: a title kept to one line
  there held about eight characters. A widget configured with a list is
  titled with the list's name. Where a size cannot hold every row (a larger
  text size, a long briefing), the last rows give way to an "N more today"
  line that counts them. The Mac desktop widgets set the same layouts in
  macOS's larger text styles (`WidgetType`). The timeline carries an entry at every saved time's edge and every ten minutes
  inside one, and at each event's start and end, so the ring advances and a
  finished event leaves between snapshot refreshes. Today widgets and Watch
  complications follow the workspace clock through offset changes. Timed
  timelines include the clock change and both occurrences of a repeated time.
  A reload is scheduled at the next day boundary. The Lock
  Screen accessoryCircular fills the lead's ring and holds its minutes left
  while its time runs, else holds how many tasks are left, with a checkmark
  once nothing is left; accessoryRectangular shows a small ring beside the
  lead's title, its line, and the task after it; accessoryInline shows one
  line — the lead's short line, then its title. A snapshot that cannot be
  read shows an explicit unavailable glyph rather than stale data. A widget
  or the Today control that reloads after midnight, while the app that wrote
  the snapshot is suspended, first rebuilds the snapshot for the new day from
  the shared database (`WidgetSnapshotDayRollover`). If that rebuild fails, the
  widget requests a retry in 15 minutes during the first hour of the workspace
  day and in one hour thereafter, capped at the next workspace midnight. ✅
- ControlWidget (iOS and macOS) names the task at the top of Today — a
  task whose time is running, else the first task on Today — shows "All
  clear" with nothing left, and opens the app to Today when tapped. ✅
- The Quick Capture control (iOS and iPadOS) is a second button for Control
  Center, the Lock Screen, and the Action button. It carries no task data, so
  it has no snapshot and is never reloaded. Tapping it runs an intent that
  opens the app and leaves one quick-capture request in the App Group handoff
  store; the app takes the request when its scene becomes active and presents
  the capture sheet, on a cold launch and on a resume alike, the same call the
  Home Screen action makes. The Mac has no counterpart: its Quick Capture
  window and shortcut already reach capture from any app. ✅
- Today, Habits/streak, and daily-progress widgets, with `accessoryCircular`
  gauges and deep links. ✅ The Today widget's `AppIntentConfiguration` takes
  an optional list that narrows it to that list's tasks; filtered widgets use
  list-scoped counts. ✅
- The widgets that support the small family appear on the CarPlay home screen
  on iOS 26. The system draws them; Lorvex ships no CarPlay scene or
  entitlement. ✅

## Menu bar (macOS) — Today at a glance

- A `.window`-style menu-bar extra. Its top stays put: the date with a
  Today / Next 7 Days switch (remembered across openings), the day's sentence,
  and a one-line quick-add (Return creates an inbox task). Under it a body that
  grows with its content and scrolls past about 440pt, which keeps the panel
  near 600pt tall. ✅
- Today reads the same `LorvexCalmToday` value and schedule as the Today
  workspace: the task happening now with its ring (the ring completes it, the
  title opens it in the main window) and its clock line, then Schedule (the
  all-day events, the events not yet over, and the open timed tasks, by
  start), Overdue and Tasks (the tasks without a time), and Habits, each habit
  with a ring in its color that checks it in (a habit counted several times a
  day adds one per click and is cleared only in the Habits workspace), then
  "N done today". An event row (a bar in the calendar's color, the title, the
  time) opens the event in Today's inspector. Section labels show only when
  more than one section is listed. When nothing is left on the day, the sun's
  arc shows where the day is. ✅
- Next 7 Days lists each of the seven days after today that has something on
  it — "Tomorrow", then the spelled-out date — with its events (the same rows,
  which open the event on its day in the Calendar) and its open scheduled
  tasks (ring and title, which opens the task in Tasks). A free week reads
  "Nothing planned for the next 7 days." ✅
- The footer holds Open Lorvex and Quit. The status-item glyph carries the
  due-today/overdue count. ✅

## Quick Capture window (macOS) — a thought from any app

- A borderless, non-activating panel that floats above other windows and
  Spaces and over full-screen apps; it becomes the key window so typing works
  while the app the user came from stays frontmost behind it and gets the focus
  back when the panel closes. It hangs from the upper fifth of the screen the
  pointer is on. ✅
- One field on an opaque card, with the recognized details (day, time, length,
  list, priority, repeat) under it as chips, the same as in the menu bar and the
  command palette. The card grows by the preview and stays fixed at its top
  edge. ✅
- Return writes the task through the shared capture path (an undated inbox task
  unless the line names a day or a list), then the card swaps to a check and the
  list's name for a moment and closes. A failed write keeps the line and says
  why in the card. Escape discards the draft; clicking away keeps it. ✅
- The system-wide shortcut is a Carbon hot key registered for this app only
  (no Accessibility access). It is off by default; Settings → General offers
  four modifier-plus-Space presets and says so under the picker when another app
  already owns the chosen one. The `--ui-preview` tour and the tests never
  register it. ✅

## Notifications & permissions — clear request, denied fallback, escape hatch

- Reminder scheduling + rich notification actions (complete/defer/snooze) on
  macOS and iOS. ✅ Rich actions route complete/defer/snooze on both app
  shells. ✅
- Onboarding permission steps for Calendar/Notifications. ✅
- Permissions status panel with denied-state Open Settings recovery. ✅
- App-icon badge for overdue/due-today tasks on macOS and iOS app
  entry points. ✅
- `EKEventStoreChanged` observer refreshes external calendar edits without a
  manual refresh. ✅

## EventKit — macOS write-back, read-only ingest elsewhere

- Calendar import (read), Lorvex-native calendar create, and ICS export on every
  platform. ✅
- **Write-back to the system Calendar is macOS-only.** On macOS, Lorvex-
  originated calendar events are written into a dedicated Lorvex EventKit
  calendar and create/update/delete propagate back to the matching `EKEvent`.
  iPhone/iPad are read-only: they ingest the system calendar for
  display and planning and create Lorvex-native events only — they never write
  to Apple Calendar. ✅
- The Mac also carries over changes its own window did not make (the assistant,
  a shortcut, another device): see
  [the copies in Apple Calendar](../../../docs/design/CALENDAR_BEHAVIOR.md#copies-in-apple-calendar). ✅
- External provider-owned EventKit events remain read-only mirrors on every
  platform by design. ✅
- The external EventKit mirror (`provider_calendar_events`) is a device-local,
  rebuildable cache and is never CloudKit-synced — the system Calendar syncs
  itself. ✅
- `EKEventStoreChanged` observer refreshes the local mirror. ✅
- EventKit ingest honors persisted per-calendar include/exclude filters before
  provider events enter the local mirror. ✅
- Calendar settings expose a native calendar picker with all-except
  and only-selected modes for EventKit mirroring. ✅

### Field-fidelity limits (current behavior, not overclaimed)

- **Recurrence:** macOS ingest maps only an event's first recurrence rule, and
  write-back emits a single recurrence rule; iPhone/iPad ingest does
  not map recurrence rules at all (recurring external events mirror as their
  individual occurrences).
- **Attendees:** participants without a parseable email address are dropped
  (the attendee projection keys on email).
- **Privacy tier:** each device defaults to Busy Only — provider events
  contribute occupancy for planning without storing or showing event detail.
  Settings exposes Off / Busy Only / Full Details explicitly; Full Details is
  never selected implicitly. The tier applies to Lorvex and connected
  assistants on that device. It is device-local, while the per-calendar filter
  separately chooses which Apple calendars are mirrored.

---

## Build priority (highest user-visible impact first)

1. **Apple Watch polish** — writes and live snapshot push are shipped; continue
   improving glance navigation and on-device ergonomics.
2. **iPhone/iPad full workspace reach** — shipped; continue polishing iPad
   workspace-specific layouts and keyboard ergonomics.
3. **Widgets** — Today + Habits + progress widgets, configurable, interactive
   complete.
4. **UI/UX polish** — loading states, error toast, reordering, calendar date
   nav, habit streaks.
5. **Notifications/permissions** — denied-state recovery, iOS scheduling parity,
   badge.

---

## CloudKit two-way sync — production requirements

The sync layer is implemented and settings-driven (Settings > iCloud Sync Mode).
The following remain as external provisioning or on-device verification tasks
and cannot be tested in the local simulator:

### CloudKit container provisioning (App Store Connect)

- Container `iCloud.com.lorvex.apple` must be registered and associated with
  the App ID before the `.live` mode can write to it.
- Deploy the checked-in `cloudkit/schema.ckdb` template. The app reads and
  writes one record type, `LorvexEntity`, which carries encrypted envelope
  fields (`entity_type`, `entity_id`, `operation`, `version`,
  `payload_schema_version`, `payload`, `device_id`). The template also
  declares record types the app neither reads nor writes; CloudKit never
  removes record types deployed to Production, so they stay declared.
- Development may learn record types while exercising a provisioned build, but
  an App Store build cannot rely on runtime schema creation. Promote the tested
  Development schema to Production in CloudKit Console before submission and
  retain the exported Production schema as release evidence.
- Domain records live in one custom zone named `Lorvex` in the private
  database. `CKSyncEngine` saves the zone before the first record batch; no
  zone is provisioned manually.

### Entitlements and capabilities

- Production macOS builds targeting iCloud sync must use
  `LorvexAppleCloudKitAppStore.entitlements` (see `docs/DISTRIBUTION.md`), which
  declares the CloudKit container, `Production` iCloud environment, and
  production APS environment. `LorvexAppleCloudKit.entitlements` is the
  development-only on-device template and must never be used for the final
  Developer ID DMG or Mac App Store candidate.
- The Push Notifications capability is required for silent-push delivery of
  remote-change notifications (APNs). Without it, the engine's push
  subscription (`lorvex-sync-engine`) is registered but no pushes arrive; sync
  then runs on launch, foreground activation, and local writes.

### What the local simulator validates

- `CloudSyncMode` persistence and factory wiring: verified by tests.
- `CloudSyncStatusReport` aggregation: verified by tests.
- HLC comparator correctness: verified by tests.
- Tombstone encoder/decoder/applicator round-trip: verified by tests.
- `CloudSyncController` event handling, driven by simulated `CKSyncEngine`
  events: fetched records, sent batches with each error class, account
  changes, zone deletions, apply failures, and replays after a crash between
  steps: verified by tests.
- Settings import with sync live: one best-effort sync pass, then the import,
  then a refresh, with the imported rows uploading through the outbox:
  verified by macOS/Mobile composition tests.
- Record encoding and decoding: verified by existing tests.

### Entity coverage

`CloudSyncController` sends the Swift sync outbox through `CKSyncEngine` and
applies inbound envelopes through the same `Apply.applyEnvelope` registry used
by the core sync tests. Core planning entities (`task`, `list`, `habit`,
`calendar_event`, `memory`) have outbound upsert/delete enqueue coverage and
registered inbound appliers; child rows and edges travel either as independent
sync entities or as embedded aggregate payloads.
`script/verify_cloudkit_sync_readiness.py` checks that this core entity
coverage stays wired.

Production live sync remains gated on Apple Developer provisioning: the app ID
must own the `iCloud.com.lorvex.apple` container and the CloudKit schema must be
deployed before real private-database writes can succeed.
