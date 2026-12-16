# Roadmap

Open work for Lorvex, grouped by what moves it forward. Shipped work is not
listed here. [GitHub Releases](https://github.com/boyugou/lorvex/releases)
has the published builds. Verification records are in `docs/releases/`.

Apple Swift is the only shipping line: macOS App Store, direct macOS builds,
iOS, iPadOS, watchOS, WidgetKit, App Intents, EventKit, CloudKit/iCloud, and
other Apple-native capabilities. visionOS is out of scope for now. The former
cross-platform Tauri line was removed from this repository on 2026-09-17. The
Apple core port has landed; its decision record is
`docs/decisions/pure-swift-core-port.md`.

When an entry ships, delete it and record the build in `docs/releases/`. Keep
a shipped entry only for the part of it that is still open.

## Choosing the next change

For open-ended work, check recent merges and the last decision on the issue
before continuing. The long investigations below include historical measurements.
Their length and position do not set priority. Compare the remaining user problem
with another frequent workflow before investing in the same symptom again.
Carry forward the stopping decision across builds and handoffs. Keep required
verification and treat credible data loss, crashes and access barriers urgently.

- **Task creation and editing** ([#136](https://github.com/boyugou/lorvex/issues/136#issuecomment-7755780737)).
  [Build 242](docs/releases/1.0.7-242.md) lets someone check an assistant’s
  proposed reminder before accepting. The [mobile confirmation change](https://github.com/boyugou/lorvex/pull/306)
  on main also shows saved work times and deadlines. In the next build
  containing that change, watch for someone reopening a task to check
  which time or reminder was saved. Record what the confirmation left
  uncertain before changing it again. Opening a task to start work is
  a successful outcome.
- **Comparing times on iPhone.** Checking a timed task in Current Schedule
  used to discard the draft. Keep the return and undo tests in
  [TodayScheduleButtonTests](apps/apple/Tests/LorvexMobileUITests/TodayScheduleButtonTests.swift).
  Revisit if a real comparison loses a choice or someone cannot find the
  task they need to check. Closing Schedule still discards an unconfirmed
  plan by design.
- **Crowded days on Mac.** The date above a populated column opens
  [the day’s agenda](apps/apple/docs/USER_GUIDE.md) without leaving the
  grid. Keep the mixed task and event tests. Revisit the entry point if
  someone still has to switch views to identify an overlapping item, or
  cannot find or open an entry. Another sample week alone adds little.
- **Evening review.** The daily planner and weekly journal now distinguish
  a task held by the assistant from a reply that needs reading. Keep the
  handoff and undo tests. Next, check in daily use whether someone has to
  reopen a task to tell what changed after planning tomorrow. Wait for a
  concrete missed decision or layout regression before revisiting the header.
- **All Tasks scrolling** ([#235](https://github.com/boyugou/lorvex/issues/235#issuecomment-7755772701)).
  Position jumps have regression coverage. The December 15 comparison
  showed mixed results. Keep the tests. Defer more tuning until a visible
  hitch can be reproduced on hardware, a trace identifies a cause, or a
  position test regresses. The open issue records uncertainty about real
  gestures. A fresh synthetic timing run alone would not resolve it.

## Evaluate in daily use

These shipped, and only use can say whether they are right. Each needs a
person living with the app, and then a decision.

- Evening review ([build 146](docs/releases/1.0.0-146.md)): can someone
  finish an evening review and trust next morning's plan without reopening
  the task list?
- The current task on Mac Today ([build 147](docs/releases/1.0.0-147.md)):
  the return from a meeting, including days without time slots.
- Morning and evening routines ([build 148](docs/releases/1.0.0-148.md)):
  whether the two-hour window suits actual mornings and evenings, especially
  with unusual schedules or a habit that belongs to both routines.
- The time grid beside Mac Today's task list
  ([build 172](docs/releases/1.0.0-172.md)): whether it replaces trips to
  Calendar, and whether suggested times should be drawn on it as draft
  blocks.
- Siri working with tasks ([build 173](docs/releases/1.0.0-173.md)), on a
  device where Siri AI is available: whether Siri picks Lorvex for a request
  that names it; whether a day given to Siri should be the planned day, as
  built, or the deadline; whether deleting asks twice, once in Siri's words
  and once in Lorvex's, and if so whether Lorvex's question should go; what
  Siri says when asked for a location reminder or an hourly repeat, which
  Lorvex does not have; and, for "every other week on Sunday and Monday" and
  "every month on the 31st", whether the days Lorvex lands on are the days
  Siri announced. Lorvex takes the week start from the rule Siri sends and
  skips a month without the day.
- Siri hearing the app's name ([build 174](docs/releases/1.0.0-174.md)).
  "Lorvex" is a coined word and Siri has heard it as "Lorax". The app now
  declares an alternative name with a pronunciation hint
  (`INAlternativeAppNames`, "Lore Vex") and a spoken name
  (`CFBundleSpokenName`). Apple documents both for this purpose; developer
  reports say the hint does not always help, and nothing here can measure
  it. Say "Add a task in Lorvex" ten times before and after the build and
  count how often Siri picks Lorvex. If it does not improve, the next step
  is a phrase that does not need the name, which only the Siri AI schemas
  allow.

## Product work

- Responsiveness and motion sprint (owner, 2026-11-23): how fast every
  surface answers a tap, how long and how smooth each animation is, and
  where scrolling or a screen change stutters, on the Mac, iPhone, iPad and
  Watch. Measure before changing anything: launch time, the time from a
  tap to its result on screen for the common actions (complete, defer,
  open a task, switch a tab or workspace), the hitch rate while scrolling
  long lists and the calendar, and each animation's duration and curve.
  MetricKit on the owner's Mac has one data point already: a 3.3 s launch
  against 0.7 to 1.2 s on other days (see "Disk writes and launch time"
  below). Then fix the slowest and the most visible first, and keep the
  measurements as a repeatable script.

  Animation timing is shared: every animation names one of the
  `LorvexDesign.Motion` tokens, chosen by the table in
  `apps/apple/docs/design/DESIGN_SYSTEM.md` section 9, and
  `verify_design_tokens.py` rejects a literal curve.

  The data layer is measured (2026-11-23, this repository's Mac, debug
  build; `LORVEX_BENCH=1` runs `StoreLatencyBenchmarks` and the core
  package's benchmarks). The core completes a task in about 1 ms and loads
  Today in 1 to 2 ms at 10,000 tasks. Over the stores, on a store like the
  owner's (about 130 tasks) a Mac refresh takes 63 ms and a completion
  17 ms; on a heavy store (4,400 tasks, a year of history for 20 habits,
  1,000 events) a Mac refresh takes 876 ms and a completion 199 ms, and the
  iPhone 389 ms and 356 ms. The screen changes within about 10 ms of the
  write either way, and the longest the stores hold the main actor is a
  median 2 to 4 ms. The rest of the heavy refresh is system surfaces built
  off the main actor on every refresh: the Spotlight content index (278
  ms), the widget snapshot (178 ms), the Spotlight task index (155 ms), and
  the badge (142 ms, the same stats read the widget makes). That is CPU and
  battery, not a wait. The badge now takes its count from the widget
  snapshot's read instead of making its own, and the Spotlight calendar
  index reads its events in one transaction.

  On 2026-12-04 the same 4,400-task fixture measured 160.4 ms before and
  9.1 ms after reducing the Spotlight task read to id, title, and due day
  (median of five calls to `reindexTasksForSpotlight`). The benchmark uses
  an inert Spotlight backend, so this covers the database read and index
  preparation. The system index still receives the complete searchable set.

  The Spotlight content pass on the same fixture (including 1,000 calendar
  events) fell from 268.2 ms to 44.4 ms after the calendar index reused the
  projected window's titles (median of five calls to `reindexContentForSpotlight`,
  with the same inert backend). A window with only an edited occurrence
  reads its series title in that same transaction.

  With 4,000 tasks completed in the same product day on that fixture, the
  same refresh benchmark measured widget snapshot preparation at 189.5 ms
  before and 45.1 ms after grouping completion counts in SQLite (median of
  five). The standalone badge refresh went from 154.1 ms to 4.0 ms. Both
  use inert system destinations. The widget still reads the same workspace
  revision, and Today reads full completed tasks for its Done list.

  Mac workspaces ([#84](https://github.com/boyugou/lorvex/issues/84),
  2026-12-11). From `apps/apple`, run `swift run LorvexApple --ui-preview
  -uiPreviewTour -uiPreviewResponse -lorvexSeedStressData -uiPreviewAppearance
  light -AppleLanguages "(en)" -AppleLocale en_US`. The debug tour uses a
  background window and an in-memory workspace. Each sample includes the
  action, any awaited refresh and 650 ms to settle. It reports main-thread CPU
  and the largest gap between main-queue timer ticks (4 ms nominal), both
  in ms. The gap includes scheduling delays. Measure visible frames and input
  latency separately on an optimized build.

  On M4 Pro, macOS 27.2.1, 23 tasks on Today, medians of rounds 2–6
  against a4dc9bf9 with the same probes, before and after field-level
  observation, numeric clock formatting and lazy Today rows:

  | Action | CPU (ms) | Largest gap (ms) |
  | --- | ---: | ---: |
  | Calendar | 670 → 486 | 521 → 369 |
  | Show unplanned tasks | 145 → 92 | 92 → 47 |
  | Hide unplanned tasks | 48 → 43 | 46 → 40 |
  | All Tasks | 525 → 305 | 315 → 282 |
  | Review | 332 → 291 | 131 → 186 |
  | Habits | 366 → 352 | 261 → 239 |
  | Today | 696 → 453 | 447 → 310 |
  | Complete | 1,335 → 690 | 166 → 92 |
  | Reopen | 1,188 → 637 | 144 → 92 |

  Quick Add grows the list after all other trials (602 ms CPU, 86 ms gap,
  no baseline). Follow up on the longer median gap entering Review and
  measure navigation, panel motion and task changes in the foreground with
  system integrations enabled before closing the issue.

  Mac frames ([#84](https://github.com/boyugou/lorvex/issues/84), 2026-12-12).
  `script/macos_responsiveness.sh <outdir>` drives the same interactions in a
  visible window on an optimized build and reports the gaps between frames and
  the stretches of main-thread work
  (`apps/apple/docs/development/VERIFICATION.md`). The CPU figures in the table
  above include a second window's layout: the tour opens a preview window
  beside the scene's own, and both draw the same store.

  Observing the lists and the habits by field, and writing a selection only
  when a task leaves it, shortened the task changes. On M4 Pro at 120 Hz,
  medians of six to eight repeats, the two builds run in turn. A second
  window was still laying out every change during this run and other builds
  were using the Mac, so the figures are high as absolute numbers and hold as
  a comparison:

  | Step | Longest main-thread stretch (ms) | Longest gap between frames (ms) |
  | --- | ---: | ---: |
  | Complete, All Tasks | 143 → 103 | 96 → 56 |
  | Reopen, All Tasks | 128 → 68 | 82 → 67 |
  | Complete, Today | 173 → 116 | 108 → 91 |
  | Reopen, Today | 253 → 230 | 115 → 95 |
  | Add, All Tasks | 74 → 67 | 58 → 56 |
  | Add, Today | 166 → 145 | 83 → 80 |

  The figures from here on are for one window, the scene's own, with little
  else running on the Mac: M4 Pro, a 1440 by 900 point window on a display
  that gave it 60 frames a second (16.7 ms a frame), the sample day, every
  view option at its default.

  A change of workspace, medians of eight visits after the first:

  | Open | Main thread busy (ms) | Longest gap between frames (ms) |
  | --- | ---: | ---: |
  | Calendar | 198 | 155 |
  | Today | 163 | 149 |
  | Review | 153 | 124 |
  | All Tasks | 124 | 123 |
  | Habits | 108 | 108 |
  | Memory | 86 | 79 |

  A pick in the sidebar is drawn before the workspace it opens
  (`SidebarPick`): the row is highlighted at once and the store navigates
  after that frame is committed. Picked through the sidebar's list, the
  build before and the build after run in turn three times with a load
  average near 6 from other work, medians of six visits after the first
  (three first visits in parentheses):

  | Open | Before: until anything is drawn (ms) | After: until the highlight is drawn (ms) | After: the workspace's own stretch (ms) |
  | --- | ---: | ---: | ---: |
  | Calendar | 167 (222) | 18 (29) | 161 (202) |
  | Today | 151 (165) | 21 (20) | 150 (149) |
  | Review | 144 (180) | 14 (12) | 123 (152) |
  | All Tasks | 113 (95) | 20 (15) | 97 (82) |
  | Habits | 100 (106) | 13 (16) | 90 (98) |

  The highlight was drawn within 30 ms in all 45 picks. The workspace is
  drawn up to about a frame later than before (the two stretches together
  run from 7 ms less to 20 ms more than the one before), and the total
  main-thread work is 2 to 15 ms more. Memory's footer row takes the same
  path but the probe cannot press it, so it is not in the table. While an
  arrow key is held in the sidebar, its first press opens its row, the
  repeats after it only move the highlight, and the row the key stops on
  opens two repeat intervals after the last repeat; a key set to repeat
  more slowly than every 150 ms opens each row. That path is covered by
  tests with an injected key state and has not been driven with a real
  keyboard.

  A list picked in the sidebar, the Lists catalog or the command palette
  opens once its first rows are read, at most 150 ms, so its header and
  rows are drawn in one frame; before, the header was drawn over a loading
  row that the rows replaced in a later frame. Each switch still builds the
  list's views anew, about 70 to 90 ms of main-thread work, nearly all of it
  SwiftUI's update and layout of the list. Holding the list's content
  constant in a probe build halves that; keeping the list's view across
  lists saves only about 10 ms, and its scroll position could not be reset
  in the same frame, so each list still gets a view of its own. Picked in
  turn in the sidebar, medians of 15 switches on the sample day and 11 with
  the stress data:

  | Data | Build | Until the list's rows are drawn (ms) | Main thread busy (ms) | Longest stretch (ms) |
  | --- | --- | ---: | ---: | ---: |
  | Sample day, 2 lists | Before | 79 | 84 | 29 |
  | Sample day, 2 lists | After | 78 | 81 | 50 |
  | Stress data, 4 lists | Before | 89 | 92 | 34 |
  | Stress data, 4 lists | After | 92 | 93 | 57 |

  The work that was split across the loading frame and the rows' frame now
  falls in one stretch, during which the sidebar's highlight is already
  drawn and nothing moves.

  The other steps, medians of three or four repeats:

  | Step | Main thread busy in the step (ms) | Longest stretch (ms) | Longest gap between frames (ms) |
  | --- | ---: | ---: | ---: |
  | Open the task inspector, All Tasks | 445 | 156 | 102 |
  | Close it, All Tasks | 246 | 71 | 78 |
  | Reopen, Today | 379 | 131 | 54 |
  | Complete, Today | 310 | 116 | 63 |
  | Complete, All Tasks | 252 | 62 | 51 |
  | Add, Today | 248 | 94 | 61 |
  | Reopen, All Tasks | 232 | 60 | 50 |
  | Add, All Tasks | 149 | 62 | 34 |
  | Show the sidebar, Today | 213 | 36 | 44 |
  | Hide the sidebar, Today | 184 | 41 | 42 |
  | Show the sidebar, All Tasks | 176 | 29 | 44 |
  | Hide the sidebar, All Tasks | 172 | 30 | 25 |

  Today is laid out once for the inspector's slide, for the width its
  column has when the slide is over, instead of once for each frame
  (`apps/apple/docs/development/ENGINEERING_TRAPS.md`, Layout). On the same
  Mac at 120 Hz, a 1440 point window, the build before the change and the
  build with it run in turn, medians of 16 repeats each (2026-12-12):

  | Step | Main thread busy in the step (ms) | Longest stretch (ms) | Late frames | Longest gap between frames (ms) |
  | --- | ---: | ---: | ---: | ---: |
  | Open the task inspector, Today | 469 → 393 | 134 → 132 | 8 → 4 | 96 → 86 |
  | Close it, Today | 473 → 364 | 158 → 70 | 7 → 4 | 124 → 73 |

  The first stretch of an opening, about 130 ms, builds the inspector's
  content and is the same in both builds. On All Tasks, one run of four
  repeats of each build gave 422 and 436 ms for an opening and 263 and
  264 ms for a closing. A recording of the window, read frame by frame,
  shows the difference in motion: before, the column kept its width for
  about 220 ms after an opening began and then narrowed in steps, and in a
  closing it was squeezed to 725 points for about 100 ms beside the
  returning rail and then widened in steps, wrapping the briefing again
  each time; after, the column has its final width in the first frame of
  each slide and the rail fades in place. The window stood behind another
  app's window during the timed runs, which the probe counts as visible.

  The inspector is told to show or hide only while it is at rest, and its
  column slides out from the width it stands at
  (`apps/apple/docs/development/ENGINEERING_TRAPS.md`, Layout). Before
  that, every closing began with the column snapping to 270 points. Run in
  turn with the build before it, medians of 12 repeats each (2026-12-13): a
  closing on Today 373 → 322 ms of main thread and 4 → 2 late frames, a
  closing on All Tasks 284 → 293 ms with the longest gap between frames
  70 → 56 ms, and openings unchanged (403 → 401 ms on Today, 429 → 435 ms
  on All Tasks). A screen too narrow for all three columns was stood in
  for by telling the layout that its screen is 1147 points wide; a real
  screen that narrow, and macOS 15 and 26, are not measured. There the
  layout takes a slide's end from the same readings of the split view, and
  a slide whose end it cannot tell is over after one second.

  Today decides whether its rail stays beside the open inspector by the
  pane's width beside the inspector at the inspector's own width, which for
  a task is up to 500 points, and where the rail stays it narrows as the
  inspector slides in and widens as it slides out, so the column keeps its
  full width (`TodayPageLayout`). Before, the rule took every inspector to
  be 320 points wide: in a window about 1680 to 1860 points wide (with a
  232 point sidebar) a task's inspector kept the rail on screen and
  squeezed the column below its full width, and where the rail stayed, the
  column was squeezed in the first frames of each closing. Run in turn with
  the build before it on the same Mac, with a 180 point sidebar, medians of
  12 repeats each (2026-12-13): in a 1760 point window, where a task's
  inspector now takes the rail's place, an opening on Today 336 → 304 ms
  of main thread and 9 → 2 late frames, a closing 321 → 276 ms and 8 → 1;
  in a 1843 point window, the widest this display allows, where the rail
  stays and narrows, an opening 344 → 334 ms and 7 → 8 late frames, a
  closing 299 → 281 ms and 6 → 6.

  Not measured for this change: macOS 15 and 26, whose split view the
  inspector's final width is read from (measured on macOS 27.2 only, with a
  check at run time that turns the single layout off where the reading
  does not hold); a screen too narrow for all three columns and a window
  that grows for the inspector, where Today follows its pane as before; an
  inspector edge dragged with the mouse (after the probe moved the divider,
  the inspector reopened at its ideal width both times); and an update that changes
  Today's rows as it closes the inspector, such as deleting the open task,
  where the column's own animation still animates its width.

  A click on a task row, a task block on Today's rail, a task in the
  Calendar's plan rail, a habit card or an event opens its inspector, or
  closes it when that subject is open. The second click of a double-click
  does nothing (`InspectorClickGate`), so a double-click leaves the
  inspector as its first click left it; before, it opened the inspector
  and closed it again, two whole slides of about 0.6 s together. Return
  and Space on a focused row are never taken for a second click. The gate
  uses the system's double-click interval, which a person can lengthen in
  Accessibility settings. With a longer interval, a click meant to close a
  subject soon after the click that opened it is taken for the second
  click of a double-click and does nothing, as it would be anywhere else
  on that Mac.

  A close the person makes, with the inspector's close button, Escape, or
  a second click on its subject, slides the inspector out still showing
  the subject, which stays selected until the slide is over
  (`AppStore.closeInspector(on:)`,
  `MainWindowLayout.closeInspectorAfterSlide(on:close:)`). A close asked
  for in another window that shares the selection, such as a click in the
  Calendar window, clears it at once. Every other close still clears the
  selection first, and an empty panel slides out: moving to another
  workspace, deleting or archiving the subject, and the sidebar taking the
  inspector's place on a narrow screen (#186).

  A task completed on Today shows done in its row at once, before the
  write returns, and Today's column stays as it stood at the click until
  1.5 s after the latest completion; the finished rows then move to Done
  together (`TodayCompletionHold`). Before, the row left the list in the
  frame its status changed, so its check and bounce were never seen, Done
  grew in a second change a moment later, and the next task could jump to
  the top. Three completions 0.8 s apart and then the held rows leaving,
  run three times on each build in turn, medians of the nine completions
  (2026-12-13, M4 Pro at 120 Hz, a 1440 point window): a completion 324 →
  510 ms of main thread, 79 → 51 ms longest stretch and 11 → 7 late frames;
  the three rows leaving together 332 ms, a 92 ms longest stretch and 6
  late frames. Over the three completions and the leave, the main thread
  works about 1.9 s against 1.0 s, with 27 late frames against 33. The
  check is committed after 18 to 37 ms of main-thread work from the click,
  where before the first change waited for the write. In an earlier version
  of the change, one run without the check and bounce measured about 400
  ms a completion, so about 125 ms of the added work is that feedback,
  which now plays; the rest is a second update of the page at the click.
  The bounce alone was measured on 2026-12-13 by building without it: it
  keeps the window updating on every frame for about 0.4 s after the row
  has settled, about 100 ms of main thread in all, but at 3 to 6 ms a
  frame it stays inside the frame and drops none, and the first 0.3 s and
  the late frames were the same without it. It is kept.

  What is left, by cause. Time Profiler recordings cut at the probe's steps
  put about a tenth of the main-thread time, or less, in the app's own
  functions; the rest is SwiftUI and AppKit building, measuring and laying
  out views, so each cause below is an amount of view work, not a slow
  function.

  - A change of workspace builds the workspace's whole view tree again on
    every visit, the first or the tenth, and SwiftUI makes each of its toolbar
    items again, 10 to 19 ms an item even with a stable identifier (49 ms of
    the 200 ms that opening Calendar takes). SwiftUI has no way to keep a
    hidden workspace without updating it: `TabView`, a `ZStack` with opacity,
    `.hidden()` and a layout that skips the hidden pages were each measured
    to re-evaluate the hidden pages on every change to the store. A hosting
    view per workspace, out of the window while another shows, stays idle
    while away, but returning to it is not cheap: built in full and compared
    with the bare `switch`, the two builds run in turn twice under a heavy
    load from other builds (so the figures are high as absolute numbers and
    hold as a comparison), the first stretch of main-thread work on
    re-entering a workspace went from 194 to 171 ms for Calendar, 183 to 104
    for Today, 143 to 114 for Review, 118 to 98 for All Tasks, 106 to 83 for
    Habits and 81 to 82 for Memory (medians of four visits). A sample of the
    main thread put 65 percent of what remained in SwiftUI's graph update:
    the returning page is laid out again and most of it evaluated again. It
    is not adopted: the gain is small, a nested hosting view is outside the
    scene, and several hosting views over one store can leave the window's
    root view on old state
    (`apps/apple/docs/development/ENGINEERING_TRAPS.md`, Layout).
  - A change of workspace also replaces the content pane of the inspector's
    split view, because each workspace is that pane's content under an
    identity of its own. One container around the workspaces keeps the pane
    and was measured to take 15 to 35 ms off each change (10 to 23 percent).
    It is not adopted: SwiftUI then drops a change of workspace that lands in
    the same update as a change of sidebar visibility and of window width,
    and the pane and the toolbar go on showing the workspace before
    (`apps/apple/docs/development/ENGINEERING_TRAPS.md`, Layout). Any way of
    keeping a workspace alive has to pass that sequence first.
  - While the sidebar slides, and while the inspector slides beside a
    workspace other than Today, each frame lays the workspace out again at
    the new width: text is measured again, and AppKit rebuilds the window's
    drag region through every hosted AppKit view. Today is laid out once
    for the inspector's slide. What an opening still costs there, about 390
    ms, is close to what it costs on All Tasks: the inspector's own content
    and the split view's frames. A sidebar slide on Today (2026-12-13, 120
    Hz, a 1440 point window) holds the main thread for a longest stretch of
    24 to 33 ms (medians; worst 41) with 3 to 5 late frames (worst 15), and 18 to 28 ms
    (worst 32) with 2 on All Tasks. Of its 212 ms of main thread, SwiftUI's
    layout pass is about 107 ms, of which measuring views, the sidebar's and
    the workspace's together, is about 20 ms; the rest of the pass updates
    and draws the window on each frame. The drag region takes 27 ms and the
    split view's own resizing about 15 ms. Laying the workspace out once for
    the slide, as Today does for the inspector, would save at most those 20
    ms, so it is not built: the split view's
    traps listed in `apps/apple/docs/development/ENGINEERING_TRAPS.md`
    (Layout) make it a large change for a small gain.
  - A task change on Today no longer notifies Today's readers twice. A
    write returns a Today snapshot read before the write advances the change
    sequence, and the full local refresh that follows every commit (the
    process-wide change signal that keeps other windows current) reads the
    same day with the next sequence, so every reader of Today was redrawn
    again in the middle of the row's animation. The store now replaces its
    snapshot only when a new one shows something different, observes the
    product day and time zone apart from the day's tasks, and gives a task
    row what it shows of its list apart from the list catalogs. For one
    completion with seven rows on screen that took the evaluations of
    Today's page, column and row views from about 85 to about 10, the scene
    roots' time zone modifier from 4 to 0, and the menu bar item from two or
    three drawings to one (the item's label hangs under that modifier, and AppKit draws
    the item once for each display's menu bar, about 11 ms a time).
    Main-thread CPU in the 0.7 s after the step, medians of six pairs of
    Time Profiler recordings run in turn: completing 342 to 300 ms,
    reopening 376 to 331 ms. Other builds were running on the Mac
    throughout, so the gaps between frames could not be compared.
  - A change to Today's rows costs about twice what it costs on All Tasks.
    Main thread in the 0.7 s after each step, Time Profiler (2026-12-13,
    120 Hz, a 1440 point window, all runs with the window on screen):
    completing 298 ms on Today against 172 on All Tasks, reopening 306
    against 171, adding 263 against 130. Today's extra is in SwiftUI's
    layout pass (126, 129 and 97 ms against 51, 54 and 36) and, where rows
    move, in the window's drag region (43 and 50 ms against 13 and 14). In
    the frame probe the median longest stretch on Today was 74 ms completing
    (worst 111), 92 reopening (worst 179) and 73 adding (worst 92), against
    19 to 27 ms on All Tasks (worst 85). Each candidate was measured: the
    views' own bodies take 6 to 8 ms a step (370 to 410 bodies, counted on a
    build without the completion bounce); parsing dates 2 to 6 ms; the rail
    beside the column 16 to 54 ms (a window too narrow for it); the Defer
    menu each of Today's rows carries, built only on hover, nothing. Most of
    the rest is per frame: while rows move, the window is updated, laid
    out, committed and its drag region rebuilt on each frame, which kept the
    main thread busy for 108 ms of a 120 ms span in one reopening, so the
    frames of the row's animation run late one after another. The cost
    grows with how much Today shows, the lead, the
    schedule, the habits and Done included, and no single view accounts for
    most of it.
  - Parsing a `yyyy-MM-dd` or `HH:mm` string with `DateFormatter` loads
    ICU's date symbols on each call, and an update of Today parses several (`lorvexClockTimeLabel(_:)`,
    `CalendarAgendaClock.init(day:events:)`, made by the work cue, the
    agenda sort and the timeline in turn). Parsing the fixed formats by hand
    would save those 2 to 6 ms a step; not done, for the size of the gain.
  - The refresh after each write still runs its reads and adopts them. It
    takes about 1.5 ms of the main thread; its reads run off it.
  - Mac Review, task detail, Memory and sync reports now track fields
    separately (#174). In a mounted sample window, 32 successive note
    edits previously led to 32 evaluations of the task inspector body.
    The daily review workspace gave the same result. Both counts fell
    to zero during input after isolating autosave. See the editor check
    in `apps/apple/docs/design/DESIGN_SYSTEM.md` for scope and reproduction.

  The views are measured in the iPhone simulator (2026-11-23, optimized
  build, 60 Hz, the sample day with the stress content;
  `script/ios_sim_responsiveness.sh --optimized`). Launch takes a median
  1.84 s over five runs. Scrolling Calendar day, a habit's detail and the
  weekly review drops no frame and never holds the main thread longer than
  a frame; Today drops 15 frames in its scroll (worst 118 ms), Habits 11,
  Tasks 9, Settings 9 and Calendar month 6. Screen changes are the slow
  part, and there the main thread itself works through stretches longer
  than a frame: opening capture five times drops 21 frames (worst 526 ms)
  with 22 such stretches (worst 599 ms), opening a task 18 frames (worst
  146 ms) with 29 (worst 353 ms), and switching tabs 26 frames (worst
  299 ms) with 26 (worst 358 ms).

  `sample` at 1 ms intervals during each of those three found the app's own
  functions in 0.9 % (capture), 4.2 % (task) and 8.3 % (tabs) of the main
  thread's busy samples. The rest is the system acting on the app's view
  tree: SwiftUI updating its graph and laying out, Core Animation committing
  the changed layers, and for capture also the sheet transition, the
  keyboard coming up for the focused field, and a framework loaded on first
  use. So the cost follows how many views a change touches, not slow app
  code.

  Tab switching was traced further (Instruments' View Body and Time
  Profiler instruments, recorded with `xctrace` against the simulator; the
  SwiftUI template fails there because its Hitches instrument is not
  supported). The first visit to Calendar, Tasks and Review evaluates 959
  to 1,808 view bodies (11 to 19 ms of body time) and about 180 ms of
  main-thread work; every later switch evaluates under 100 bodies (about
  1 ms) yet still costs 80 to 100 ms of main-thread CPU. That is UIKit
  moving the tab's hosting view out of and into the window, SwiftUI
  re-checking the environment and re-resolving text across the tab, and
  Core Animation committing the swapped layers. The same scenario with and
  without the stress content measured the same (25 to 27 long stretches,
  worst 188 to 191 ms), so the cost does not grow with the data; it is the
  fixed price of each tab's structure. Today's fling is the same story: the
  list reuses its cells (59 rows built for the whole scroll), and of the
  main thread's 1,314 ms of CPU, UIKit preparing each cell that scrolls in
  takes 445 ms, of which SwiftUI measuring the row's height is 347 ms.
  Samples with an app function on the stack are 11 %, and no single app
  function passes 12 ms. Next: whether a lighter tab structure
  (fewer always-present views and text in each tab's chrome) lowers it,
  measured against a bare `TabView` baseline, and whether capture's
  keyboard can come up without holding the sheet's first frames.
  For capture, `script/ios_sim_responsiveness.sh --optimized <outdir>
  testCaptureInput` measures the first character accepted into the draft.
  On an iPhone 17 Pro simulator running iOS 26.5, the first opening took
  826 ms. Four subsequent openings took 670–686 ms. Editing began 8–10 ms
  before the character reached the draft on those four, and the keyboard
  finished appearing at 1.10–1.12 s. Replacing the form with a scroll view
  or expanding the sheet to full height saved at most a few tens of
  milliseconds on repeated openings. System default focus alone missed all
  five inputs.

  On build 181 (2026-11-29), two optimized simulator runs timed the native
  sheet and the responder separately. Across eight repeat openings the title
  requested focus at a median 65 ms, the sheet was observed in its window at
  136 ms, its transition ended at 646 ms and the first character entered the
  draft at 679 ms. Just 7–11 ms elapsed between editing beginning and the
  draft receiving input. The two first openings took 851 and 853 ms.
  The capture probe now records when the sheet enters the window and when
  its animated presentation ends.

  In a diagnostic build, requesting first responder directly on the attached
  title editor let the first character through at a median 150 ms over eight
  repeat openings while the native sheet kept animating. The two first
  openings took 340 and 344 ms. Turning off the presentation animation in a
  separate control gave a 156 ms repeat median. The direct-focus experiment
  located the editor by its screen position, and its worst frames across
  the two runs were 249 and 469 ms (222 and 239 ms with normal focus).

  A second experiment gave the title its own multiline editor and requested
  focus 120 ms after attachment. Each comparison used an optimized build on
  an iPhone 17 Pro simulator, two launches per variant and four repeat
  openings per launch. Times below are medians of those eight repeats.

  | Runtime | Editor | First character | Keyboard shown | Longest frame gap per opening |
  | --- | --- | ---: | ---: | ---: |
  | 26.5 | Original SwiftUI | 672 ms | 1,103 ms | 139 ms |
  | 26.5 | Dedicated title | 209 ms | 757 ms | 153 ms |
  | 27.0 | Original SwiftUI | 152 ms | 737 ms | 237 ms |
  | 27.0 | Dedicated title with native Return | 277 ms | 870 ms | 134 ms |

  The shipping implementation uses the native multiline title editor before
  iOS 27. It requests focus on the next main-actor turn after layout, without
  the prototype’s 120 ms delay. On the optimized iOS 26.5 simulator the first
  character went from 939 to 366 ms on first presentation and from 685 to
  159 ms across four repeat openings (median). The repeat median for the
  keyboard to appear went from 1,116 to 703 ms. iOS 27 keeps the SwiftUI
  field, which already accepts input during the sheet transition. These
  timings are simulator measurements. Dictation and VoiceOver on iOS 26
  hardware still need a separate check.

  On iOS 26.5 the navigation controller could place the first saved task
  underneath the navigation bar. The receipt and task detail now reserve
  space for the bar on affected systems. The keyboard UI test enters two
  tasks with Return, saves them together and opens each from the receipt.
  It checks that the first row and both detail headings clear the bar.
  This path passed on fresh iPhone 17 Pro simulators running iOS 26.5 and
  27.0 on 2026-12-03, including the first-use keyboard introduction.

- Platform adaptation sprint (owner, 2026-11-16): iPhone Duo and useful
  capabilities in macOS 27 and iOS 27. The app supports macOS 15 on Apple
  silicon and iOS 18. Guard newer APIs for their respective platform. The system integration
  changes were evaluated on 2026-11-22 against the 27.2 SDK, Apple's
  [SwiftUI](https://developer.apple.com/documentation/updates/swiftui) and
  [App Intents](https://developer.apple.com/documentation/updates/appintents)
  update lists, and the
  [macOS 27 release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes).
  The work, in priority order:
  1. Siri for tasks and events. iOS 27 and macOS 27 add the `.reminders` and
     `.calendar`
     [app schema domains](https://developer.apple.com/documentation/appintents/app-schema-domains).
     Siri matches an intent that conforms to one from ordinary speech ("mark
     this as completed", "set the due date to tomorrow") with no phrase to
     define. Tasks and lists conform to the reminders domain since
     [build 173](docs/releases/1.0.0-173.md). Remaining, in order: mark task
     rows and detail views with `appEntityIdentifier` so "this task" resolves
     to what is on screen, which needs the iOS interface module to depend on
     the intents module; index tasks as `IndexedEntity` so Siri finds them
     through Spotlight's semantic search (the Mac indexes tasks for Spotlight
     already, iOS has no index); and give calendar events the `.calendar`
     domain's entity with its create, update and delete intents. Limits as of
     2026-11-22
     ([Apple's requirements](https://support.apple.com/en-us/127893)): Siri
     AI is in beta, supports six languages without Chinese, and does not
     work for an Apple Account in mainland China or on iPhone and iPad in
     the EU. Siri calling an intent outside a schema is a
     [developer preview](https://developer.apple.com/documentation/appintents/siri-ai-developer-preview)
     limited to internal TestFlight testers, so the other intents wait for
     its release.
  2. iPhone Duo. Start from Apple's
     [preparation guide](https://developer.apple.com/iphone-duo/prepare/) and
     [design guidance](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo).
     A build made with the 27.1 SDK or later already runs edge to edge on
     both displays with toolbars and tab bars on the vertical axis, so every
     current build does. Done so far: Today's columns
     ([build 153](docs/releases/1.0.0-153.md)), the mobile Week agenda
     ([build 154](docs/releases/1.0.0-154.md)), journal search on the outer
     display ([build 170](docs/releases/1.0.0-170.md)), and a pass over
     sixteen screens on the outer display
     ([build 174](docs/releases/1.0.0-174.md)): Today, Tasks, the three
     calendar grids, Habits, both reviews, a task's detail and editor,
     capture, Settings, Lists, Memory and an event's detail, in light, with
     the calendar and Review also in dark and in landscape. Remaining:
     - The largest text sizes on the outer display. One round was taken while
       the simulator was still loading and is not evidence.
     - Resizing and Split View, which `devicectl device appResize` drives
       without a person: that navigation, selection, scroll position and an
       unsaved draft survive a size change.
     - By hand, because nothing but Device Hub's hinge control folds the
       simulator (`apps/apple/docs/development/VERIFICATION.md`, "iPhone
       Duo"): the inner display, the half-open posture with its reserved
       regions, and the same continuity when the device is opened and closed.
     - `GeometryProxy.reservedRegions`, `onHingeChange`,
       `toolbarVerticalBehavior` and a toolbar item's `axisBehavior` are in
       the 27.2 SDK and not adopted. Nothing seen on the outer display needs
       them; the inner display and the half-open posture decide.
     - On a lane too narrow for a second title line beside a time, an event
       block shows a cut title over its time ("Custom…", "11:00 AM"). The
       block's place on the grid already gives the time, so the whole title
       on two lines may serve better there.
  3. Small adoptions: `TabsPickerStyle` on the segmented pickers that switch
     a page's content, which VoiceOver then reads as tabs; toolbar
     `visibilityPriority` and `ToolbarOverflowMenu`, so a narrow window and
     Duo's vertical bar drop the less important items first.
- Hand a task to the assistant (released in build 141). The two sample
  replies in the preview data are English in every language.
  Task details now accept an optional instruction. Keep the row menu quick.
  Revisit that split if someone hands a task over from a row by mistake
  before they can specify the scope.
- Undo an assistant's change. The tool shipped (`undo_ai_change`, 2026-10-13):
  an assistant takes back its own task update, deferral, or one-off event
  update from the `ai_changelog` snapshots. Undoing a deferral restores its
  previous schedule, defer count and reason. It checks the paused status and
  shifted reminders against later edits. On Mac, Assistant Task Edits in
  Settings or on a task handles individual task updates and deferrals.
  Still open: in-app review of one-off event updates,
  rows of a batch (each batch row records the batch, not
  one task's snapshot), repeating events and series edits (their occurrence
  bookkeeping is not a field restore), and habits and lists. A record whose
  snapshot exceeds the 4000-byte log cap (long notes) cannot be undone from
  the log alone.
- Locale follow-ups: weekday and Siri list joins, a few English strings
  outside the catalogs, and the week's first day.
- Calendar:
  - Calendar availability uses this device’s cache. MCP timeline and schedule
    results now show which instants were observed. Fetching a date on demand
    from an assistant without opening Calendar remains a separate task.
  - EventKit requires an end for timed events. The Mac export uses 30 minutes
    for an open end and preserves explicit end times, including point events.
    Verify how external calendar accounts round-trip events that Lorvex
    stores without an end.
- Mac:
  - Task rows keep the system focus ring. It can resemble the outline of a
    focused text field in the selection highlight (owner's screenshot,
    2026-11-10). Review the outline in an active Mac window before replacing
    it, including with Full Keyboard Access enabled.
- Polish: Settings > Diagnostics and the activity log show English changelog
  summaries; German Memory sheet titles truncated at 375 pt (rechecked
  2026-10-12 at 402 pt: "Neuer Gedächtniseintrag" wraps to two lines in the
  title bar's three-step fit, so only a 375 pt device could still show it;
  none is installed here); the Urdu Today medium widget shows one row; in
  German at the largest accessibility text size on iPhone the Habits large
  title truncates ("Gewohnheit…").
- Quick Add readers beyond English and Chinese. A probe on 2026-12-10 gave
  each of ja, ko, fr, de, es, it, pt, and ru one sentence of each of three
  kinds that were misread in English and Chinese: a repeat's end ("until
  Dec 31"), a clock written as a bound ("by 3pm"), and a length counted
  from now ("in 30 minutes"). All three are fixed in English and Chinese,
  and the last also in ja, ko, and fr. Still open:
  - End dates on repeats have coverage in en, zh, ja, ko, fr, de, es, it,
    pt and ru. Check the remaining languages with a pair of examples that
    share the same day phrase. A single task may be due that day, while a
    repeat should stop then. Verify the first occurrence as well as the end.
  - A length counted from now was not probed in ar, bn, el, fa, he, hi, id,
    ms, mr, nl, pl, ro, ta, te, th, tr, uk, ur, or vi. German, Spanish,
    Italian, Portuguese, and Russian already keep it in the title.
  - Spanish reads "antes de las 3pm" as a start time at 15:00 and leaves
    "antes de las" in the title, where the form without "pm" ("antes de las
    3") stays whole.

## Areas not yet examined

Whole dimensions of the product that no audit, test or capture round has
looked at, listed on 2026-11-22 after two defects reached the owner before
they reached this list. Each names what is known and the first step. Take
them by effect on a person's day, and add to the list whenever a new one is
noticed.

- Signals from real use. The app keeps a diagnostics log on each device
  (sync refusals, failed actions, MetricKit crashes and metrics), and
  `get_recent_logs` reads it on the Mac. An iPhone's log reached a developer
  only as screenshots until build 174 added Share to the list. TestFlight's
  crash submissions were read for the first time on 2026-11-22
  (`apps/apple/script/testflight_crashes.py`): five, the newest from
  2026-10-18 on build 135, and none for a build since. Not read so far:
  TestFlight's screenshot feedback, and which builds run side by side on one
  person's devices (on 2026-11-22 the owner's Mac ran 171 beside a phone on
  173). First steps: read App Store Connect's crash and feedback records in
  each release cycle, and read the Mac's log at the start of a work session.
- The assistant's experience. The main interface is an assistant working
  through MCP, and its quality is checked by watching one work.
  `apps/apple/script/mcp_assistant_session.py` seeds a store with one
  person's week, and an assistant with no other access carries out seven
  whole requests against copies of it: plan the day, sort the inbox, out
  sick tomorrow, how the week looks, add three things, do what was handed
  over, record what got done. Each reply is read against the store's final
  state and the call log. Two runs on 2026-11-23, one Claude Sonnet
  assistant per request, before and after the changes the first run
  prompted: every request was carried out in both. The first took 69 calls
  and 241,014 bytes of tool results, the second 89 calls and 199,861 bytes,
  with one failed call. Each total is a single sample and the assistants
  chose different steps, so only the size of the same call compares
  directly: `get_overview` with `shape` `full` went from 17,725 to 9,376
  bytes, `get_upcoming_tasks` for seven days from 10,416 to 5,603, and
  `get_session_context` from 241 to 154. Run the set again after a change to
  the tools an assistant reads first. What the runs left open:
  - Identifier arguments are `id` on 30 tools and `task_id` on 17. The one
    failed call was `get_task` given `task_id`.
  - Bulk writes have gaps. Sorting an inbox into several lists now takes one
    `batch_update_tasks` call. Status changes use separate lifecycle tools. No
    call sets a checklist on an existing task: five
    `add_task_checklist_item` calls returned 7,031 bytes. `create_task`
    takes neither reminders nor a repeat, so each costs a second call.
  - A write returns every changed task in full: 3,298 bytes for one field
    changed on four tasks.
  - Calendar reads. A `get_calendar_timeline` row keeps `time_context` and
    its recurrence identifiers under a narrow `fields` list (2,999 bytes
    for six days of titles and times). No call answers when a person is
    free between two dates; three assistants worked the gaps out from the
    events.
  - Days off. A day off is an all-day calendar event and a line in the
    routines memory. No read marks a day as one and the defer tools accept
    it, so an assistant finds it only by reading the calendar of each day
    it plans.
  - `propose_daily_schedule` reads the calendar and the working hours, not
    the routines kept in memory: it placed a task across the person's
    lunch and put the preparation for a meeting after the meeting.
  - Task rows name their list by id, so reading them takes a `get_lists`
    call (1,761 bytes).
  - Handed-over tasks. Two assistants did the handed-over task while
    answering another request and one left it and asked. The server
    instructions do not say when to pick one up.
  - Server-written text inside the user-data markers: error messages and
    memory keys come back wrapped in `⟦user⟧…⟦/user⟧`.
  - The tool list is 122 tools; the `tools/list` result is 165,447 bytes of
    compact JSON (development host, 2026-11-23). Claude Code loads
    it on demand, and a client that loads all of it pays that size in every
    conversation. Whether to offer a smaller default set is open.

  Clients hand the model different parts of a result: a headless Claude
  Code 2.1.330 run gave its model the serialized `structuredContent` and
  none of the text blocks, and several other clients are reported to forward
  text only, so every result carries its data in both.
- Connecting an assistant. Setup is a path into the app bundle, typed into a
  client's configuration. When the helper moved into `LorvexMCPHost.app`, an
  entry with the earlier path stopped working with no message from either
  side (seen on the owner's Mac, 2026-11-22). The Claude Code plugin finds
  the helper itself; other clients do not. To weigh: a bundle a desktop
  client installs in one step, and a line in Settings saying when an
  assistant last connected, so a broken entry shows.
- An automated accessibility audit. XCTest's `performAccessibilityAudit`
  runs on seventeen iPhone screens through
  `apps/apple/script/ios_sim_accessibility_audit.sh`; how to read its
  findings is in `apps/apple/docs/development/VERIFICATION.md`. The first
  run (2026-11-23, iPhone 17 Pro, the sample day, English) reported 313
  findings in light and 211 in dark. Two were defects, both fixed: a white
  label on the system green (2.2:1 on the task and habit Complete buttons)
  and the weekly journal's filter menu, 18 pt high. No screen had a missing
  label or a wrong trait, and at a large accessibility text size no text is
  cut off on any of the seventeen. Not audited: iPad, the Watch, the Mac
  (`mac_ax_report.py` reads its labels, but nothing measures its contrast or
  control sizes), other languages, and screens the sample day's routes do
  not reach (batch selection, onboarding, the editors other than the task
  editor). Left as they are, to weigh for every surface at once: words drawn
  in the system orange and green (a date due today, "Done this week", the
  batch bar's Complete and Defer) are about 2.2:1 on white at the default
  contrast setting (the green measured on a capture, the orange computed
  from the system color) and darken only under Increase Contrast.
- Selective backup recovery for other item types and edited fields.
  Recover Tasks in Settings already copies individual missing tasks from
  a device's own backups. On the Mac, assistants can compare every
  category with `compare_with_daily_backup` and recreate missing items
  or update changed fields.
- Disk writes and launch time on a real store. MetricKit on the owner's Mac,
  whose database is 2.5 MB, reported 28.5 MB written on 2026-11-22 and
  10.2 MB on 2026-11-14, against 1.2 to 4.1 MB on three other days, and one
  launch of 3.3 s against 0.7 to 1.2 s. The causes are not established; the
  rewrite-whole sync caches under "CloudKit traffic and scale" below are the
  first suspects. First step: attribute the writes on a day of normal use.
  The day ending 2026-12-09 recorded a launch of 52.9 s while the app used
  1 s of processor time. The log keeps the mean of MetricKit's launch
  histogram and neither the number of launches nor the buckets, so one
  launch in a wide bucket and a real slow launch read the same. First step
  for that: record the count and the slowest bucket beside the mean.
- Hosted CI. `Apple CI` passes on the hosted `xcode-27` runner (first passing
  run 2026-11-23, 79 min 42 s) and is dispatched by hand on each release
  commit, because a run that long says little about a push made 80 minutes
  earlier. Two things are open. No run has started between 00:00 and 08:00
  UTC, when the runner's day is one ahead of the day in America/Los_Angeles
  that many fixtures set. And 57 of the 80 minutes are the verification gate
  on three cores from a cold checkout: caching the SwiftPM build would make an
  automatic trigger worth having again. First step: dispatch one run in that
  window.
- The tests on a Mac whose language is not English. A contributor's first
  full run on a Chinese-language Mac failed in tests that assert English
  text, and passed once the test runner's language was set to English
  (`AppleLanguages` and `AppleLocale` in the `swiftpm-testing-helper`,
  `xctest`, and `com.apple.dt.xctest.tool` preference domains). Not
  reproduced on the development Mac, which runs in English, so which tests
  fail is not known. First step: run `script/verify_swift.sh` with those
  domains set to another language and list the failures, then choose between
  a script that pins the runner's language and assertions that read their
  expected text from the catalog.

## Sync and data

Found by read-only audits (2026-11-09) and by the convergence simulation.
Each is traced to the code; none is reproduced on devices.

- Day-valued task fields are plain `Date`s. A due, planned or available-from
  day is a UTC midnight (`PlannedDayBridge`), and nothing in the type stops a
  caller from passing a local instant instead; about fifty tests and the
  iPhone edit sheet's default day did so until 2026-11-23, and each was
  wrong only in some time zones. A day type of its own (year, month, day)
  would make the mistake a compile error. The change touches every surface's
  model and draft types, so it is a planned refactor, not a fix.
- Devices on different system versions can hold different canonical timezone
  lists, so a name one device writes may be refused by an older one. Inbound
  sync keeps the strict rule and does not rewrite a peer's value. A device on
  a fixed offset can use its system zone locally until a shared zone is chosen.
- CloudKit live sync on devices: the container `iCloud.com.lorvex.apple` is
  provisioned and its schema is deployed to Production. The `.live` mode runs
  `CloudSyncController`, an actor wrapping `CKSyncEngine` over one `Lorvex`
  zone (`docs/decisions/cksyncengine-transport.md`). Still owed: two-device
  proof on TestFlight builds, including the iOS sync pass that runs inside a
  background task before the database suspends, and silent-push wakes.
- Incoming changes with no trustworthy identity (transport decode errors
  or rejected wire fields) are counted for the current pass only. Investigate
  recovery if such a record is seen in practice. Never derive a durable
  identity from rejected fields. For validated versions see
  [inbound rejection and recovery](docs/design/SYNC_APPLY_SEMANTICS.md#rejected-versions).
- A generated occurrence's link to the occurrence before it
  (`spawned_from`). The link is valid only while the earlier occurrence
  records the task as its next one in the same series. Build 174 holds that
  rule when a task is cancelled with its series, when a repeat is turned off
  after a completion was undone, and on the receiving device. Open, each
  reproduced by a test run on 2026-11-22 or traced to the code:
  - A cancelled occurrence can still carry a link the earlier occurrence
    no longer records. This occurs after undoing a completion, shortening
    the repeat so that completing again generates nothing, and in older
    databases after undoing a completion and removing the repeat. The
    backup keeps both tasks and omits that link when the parent's lifecycle
    version supersedes the generation and its child is cancelled. A
    valid revoked link stays in the archive. The live rows keep their links
    because related sync records can arrive separately.
  - A task that kept its link, lost its series and later got a repeat of its
    own (a link beside another series, no occurrence key) is refused by
    other devices and not repaired. The owner's Mac held none on 2026-11-22.
    Repairing it ends the earlier occurrence's record, which a device on a
    build before 174 answers by cancelling the task when that record arrives
    first.
  - Payload schema v5 records an explicit release on the earlier occurrence.
    This survives coalescing with later edits, including turning off the
    earlier occurrence's own repeat. Upgraded peers preserve the released
    generation's task, reminders and dependencies in either delivery order.
    Older peers still infer release from the previous parent snapshot. They
    can cancel the task if the parent record includes a separate edit or they
    skipped the completion snapshot.
  - Two devices editing at once: one completes the earlier occurrence again
    while the other changes the later task's schedule outside the series.
    They can converge with the earlier occurrence still naming that independent
    task. For a proven newer detachment, backups retain the portable tasks
    and omit the exact task graph. Releasing the stale authorization in sync
    needs a distinguishable decision: sending an inferred end can make a
    lagging peer cancel the task and remove its reminders or dependencies.
  - Turning the repeat off on an occurrence withdraws the occurrences
    generated after it. Through build 174 that included completed ones: a
    daily task completed twice, with the repeat then turned off on the first
    occurrence, was left with the second (completed) and the third (open)
    both cancelled, the second without its completion time. Siri's delete,
    which ends the series, did the same to a completed occurrence of a task
    that had been reopened. The device now refuses a write that would
    withdraw a completed occurrence and says to turn the repeat off on the
    latest one; a list cancelled with its series fails as a whole on such a
    task, as it does for the other refusals. When a device ends a repeat
    before seeing a completion on another device, the withdrawal keeps the
    child's authored lifecycle clock. An actual completion then survives
    regardless of record order, and its branch is independent of the ended
    repeat. The receiving device also detaches an already completed child
    when reconciling an earlier occurrence. Both paths are verified with
    two databases and delayed delivery. Older clients can still send
    cancellations stamped as lifecycle edits. Explicit reopen-and-cancel
    conflicts continue to use the authored lifecycle order.
- The iPhone database and suspension. The store refuses work while the app
  is in the background so the system never suspends the process holding a
  file lock (crash `0xdead10cc`). One such crash was recorded on the owner's
  phone in the week of 2026-11-15; which path held the lock is not known.
  Lazy opens and install identity resolution now check the suspended state
  and count toward lock drain. A contested file lock can exit its wait when
  the host suspends. Tests exercise cold open, first write and interrupted
  quarantine against isolated stores. Remaining paths to verify on devices:
  suspending is decided by
  `UIApplication.applicationState` and resuming by the scene phase, two
  signals that could disagree; work that takes longer than one second to
  unwind outlives the wait; and the widget and Focus filter extensions
  have separate process lifecycles. No test covers the scene-phase resume
  or the app-delegate suspend at launch.
- CloudKit traffic and scale (reviewed against Apple's CKSyncEngine guidance;
  none loses data): every local write and every push runs a full
  fetch-then-send pass (`runCloudSyncCycle`), where Apple's pattern is to
  register the change and let the engine send; the system-fields cache
  (`FileCloudSyncRecordSystemFieldsStore`) is one JSON file rewritten whole,
  at most once per two seconds of changes and at the end of each explicit
  pass (a separate SQLite file in the cache directory would write only what
  changed). A queued write the server already holds is confirmed when it is
  fetched, but a full re-upload still sends each record whose fetch has not
  arrived yet.
- A task's tag and dependency caps (`maxTaskTags`, `maxTaskDependencies`) are
  held by the local writers only. Sync applies edges one by one and unions
  concurrent additions, so two devices that each added tags can merge a task
  above the cap; that task's tags (or dependencies) can then be changed only
  by one update that leaves at most the cap.
- Lists and habits merge as whole rows: `ApplyList.applyListUpsert` and
  `ApplyHabit` take the whole row of the newer version, so when two devices
  change different fields of one list or habit while apart, one change is
  lost. A reorder does not widen this: it writes only the rows that have to
  move, one for a single drag (`ReorderPositions`). Tasks and calendar events
  merge field by field. Giving lists and habits the same registers would end
  it.
- A set-aside database is not salvaged. When the open path quarantines a
  corrupt file (`LorvexStore.open`, `recoverManagedByQuarantine`), nothing
  readable is copied into the new database and the unsent outbox rows stay
  in the set-aside file. A local marker lets the next open finish an interrupted
  quarantine and record the notice in the fresh database until the user sees
  it. On iPhone and iPad, Settings › Database Recovery can save an archive
  and the matching WAL/SHM files still present on the device. An automatic
  salvage pass is open.
- A long restore on an iPhone can still be cut short. The import holds the
  store while the system allows background time, about half a minute after
  the app is left; past that later records can fail. Portable task restore
  resumes unfinished dependency, lifecycle and history work when the same
  backup record is imported again. A failed detail remains eligible for retry
  while the task has no intervening edits. Verify resumption after an actual
  iPhone suspension in addition to the on-disk reopening test.
- Scale, none measured on a large store: the first upload queues the whole
  database in one transaction inside `startEngine()`
  (`Outbox.enqueueAllLiveForFullResync`), during which another process's
  write waits at most five seconds, and an iOS suspension midway starts it
  over. Sent outbox rows keep their payload for seven days
  (`outboxRetentionDays`), so the database holds two copies of everything
  for a week after a first upload, and rows queue while sync was never on
  although the first start queues everything again. The retention sweep
  (`runPostApplyGC`, more than ten statements and `PRAGMA optimize` in a
  write transaction) runs inside every fetched batch and after every
  refresh. The engine state is rewritten as base64 text in
  `sync_checkpoints` on every state update and lists every pending record.
  Uploads now bound each payload read to the current record cap (normally
  200, with a 64-row floor for sparse scopes), down from 1,000. A sparse
  batch can still traverse many pages. From `apps/apple/core`,
  `LORVEX_BENCH=1 swift test --filter testPendingOutboxPage` compares both
  page sizes on the same on-disk fixture. Each process has one connection
  (`DatabaseQueue`), so the refresh's parallel reads run one at a time and
  wait behind an inbound apply; `DatabasePool` would let them run beside it.
  `PRAGMA quick_check` runs on every open.
- Sync convergence limits found by `SyncConvergenceSimulationTests`: a task
  hard-delete racing a concurrent edit when child edges arrive first; a tag
  delete cascading a newer live edge before a resurrecting upsert; alias
  deletes reordered before their redirects; no `habit_completion` fold. A
  soak (`LORVEX_SYNC_SIM_SEEDS=300 LORVEX_SYNC_SIM_FIRST_SEED=2000`, 120
  steps, the log transport) still diverges on about 7 seeds in 300, after a
  tag's delete stopped cascading its edges away before its redirect's fold,
  in the same batch (`orderedForApply`) and while the redirect waits for its
  winner (`gateLwwAndFk`). The rest are other classes: a `task_tag` edge
  held by one replica only where one replica authored the alias and the edge
  under the same clock value (seed 2000), a lost `task_checklist_item` (seed
  1037: a child authored after its task's hard delete is discarded as
  `fk_unresolved` before the task upsert that resurrects the task arrives;
  keeping such children parked leaves entries that never resolve when the
  task stays deleted, so 104 of 300 seeds then end with pending entries, and
  the change was backed out), and a `habit_completion` tombstone with a
  different death version (a note, not a divergence). A parent's hard delete
  cascades its children on the replicas that apply it, while a replica whose
  own newer upsert wins keeps them, and the resurrecting upsert then reaches
  the others without them. A delete that loses to a newer local habit or
  task re-emits that parent's surviving children at fresh versions
  (`reassertChildrenAfterLostDelete`): checklist items no longer diverge in
  the soak, and 150 seeds from 1000 fell from 10 to 3. A habit completion
  still diverges in seed 1030's shape: with record-slot coalescing the
  parent's newer upsert replaces the delete in the log, so the replica that
  authored the upsert never sees the delete to lose to it and re-emits
  nothing, while the others cascaded the child and then apply the
  resurrecting upsert (fixing it needs the upsert to carry or request its
  children). A child that reaches a replica before the upsert that
  resurrects its parent is still discarded (keeping it parked leaves entries
  that never resolve when the parent stays deleted). The `chaos` transport,
  which reorders even one device's own emissions and so is harsher than
  CloudKit, diverges on 37 of 200 seeds from 3000, 31 of them on `task_tag`
  edges (a deleted alias source's edges cascading before its redirect
  arrives), and leaves no pending entries. A soak of 100 seeds from 5000 on
  the log transport (2026-10-13) diverged on 4, all in the child-edge
  classes above. The runs are not bit-for-bit repeatable (ids and clocks
  come from the wall clock), so a seed names a shape, not an exact run.

## Notifications, calendar mirroring, widgets, and the Watch link

Found by read-only audits (2026-11-09) and a read-through of the Watch app
(2026-11-11). Each is traced to the code; none is reproduced on devices.

- Reminder re-plans within each app store run in order. A trigger that arrives
  during a pass queues a new read after that pass. Changing whether notes
  appear in notifications re-plans the pending reminders after saving the
  preference. Across app windows and widget processes, a workspace revision
  check skips an outdated plan before touching notifications. If a write
  lands during the system calls, the stale pass cannot replace the delivery
  receipts and retries the plan from current data (N5). A pass that is
  interrupted or exhausts its retry budget needs the next app or widget
  refresh. Verify system delivery during suspension on a physical device.
- Reminder replacement preserves exact pending requests when an add fails.
  A newly scheduled or edited request can still be missing until the next
  re-plan (N6). The combined snooze budget and the authorization preflight in
  `apps/apple/docs/reference/apple-official/APPLE_NOTIFICATION_REMINDER_AUDIT.md`
  remain open (N8, N10).
- What Lorvex wrote into Apple Calendar is updated only by Mac actions
  (`AppStoreCalendarWriteBack`): an event deleted or moved on the iPhone or
  by the assistant keeps its old copy in Apple Calendar, which Lorvex itself
  hides. The Mac looks near the previous event day before its general search,
  updating or removing old mirrors in place. Scoped edits and deletes also
  carry the original dates of the detached copies they invalidate. Timed
  mirrors keep the event's stored time zone, and a missing occurrence cannot
  select a neighboring day's event. If a mirror was moved in Apple Calendar
  to a time outside all search windows, the Mac can still miss it.
- The Watch complications show Today as unavailable from midnight until the
  phone app publishes a snapshot for the new day (the Watch app asks the
  phone for one when opened): the iPhone widgets rebuild their own file when
  they reload, but that write never reaches the Watch.
- A widget's Complete or check-in runs in the widget extension. It re-plans
  the reminders itself (`WidgetReminderReplan` over `ReminderReplan`), a
  repeat's next occurrence included, but the extension cannot read the badge
  setting (the app's own defaults) or reach the Watch (no WatchConnectivity
  in an extension): the badge does not change until the phone app next runs,
  and neither the write nor a Focus filter change reaches the Watch until
  the phone app publishes. The re-plan now leaves unchanged pending requests
  in place and clears obsolete requests from both kinds before adding either.
  A simulated add failure verifies the preserved requests and their delivery
  receipts. Interrupting this pass on an iPhone with notifications already
  armed still needs a device check.
- An invalid or missing Watch acknowledgement leaves the original command
  queued with backoff. If a paired phone reports a sequence gap, a retained
  local rejection from an older Watch build can be replayed under its original
  identity. A dismissed legacy rejection has no command left to replay.
  Persistent failures to verify the wire data, such as an incompatible
  protocol version, still wait for the phone to understand it. An action the
  phone can verify but cannot decode receives a terminal
  `unreadable_action` receipt and the queue moves on.
- A Watch paired with an older phone build still uses receipt time to decide
  whether to reapply an offline check-in. New replicas carry terminal command
  sequences in an optional field. The Watch keeps visible progress through
  delayed snapshots and acknowledgements in either order. Verify this on a
  paired Watch and iPhone with background delivery.

## Verification still owed

- The Mac text editor (`LorvexPlainTextEditor`: task notes, the review
  fields, memory, event notes, sticky notes) with a real input method. Its
  tests call the text view's input methods directly in a window that is
  never the key window, so no input method takes part, and they ran on
  macOS 27 only. Check with the system Pinyin input method, and once on
  macOS 15 or 26: pinyin left uncommitted in the review note is still there
  after the autosave that follows a pause; pinyin left uncommitted in a
  task's notes when another task is selected, by a click and by the
  keyboard, does not appear in the second task's notes; Command-Z after
  selecting another task changes nothing in it; and an empty notes field
  hides "Add notes" while pinyin shows. Also check what the input method does
  when the same record is edited elsewhere during a composition (a sync or an
  assistant's edit): the editor shows the new text and discards the
  composition, and an input method that commits after that point must not
  put its text into the replaced one.
- The widget's reminder re-plan after Complete and check-in is verified by
  tests with stand-in schedulers and four mutation checks, not yet on a
  device. It assumes the extension's notification center is the app's; if it
  were not, the pass would read the permission as unanswered and do nothing.
- watchOS and widget design audits on hardware: the Watch read-through of
  2026-11-11 used the simulator, and its captures show layout only.
- Coverage not yet captured: the largest accessibility text sizes in
  languages other than English, Chinese, German, and Russian, iPad routes
  other than Today, the event detail, Habits, Memory, and Review, the
  Habits, Progress, and Lock Screen widgets in languages other than German
  and Arabic, Mac widgets and watch complications in other languages, and
  the MCP fuzz families for checklist text, trash and restore, batch tools,
  and recurring `until` and `count` edits.
- Whether the system decides an intent's lock-screen access from the built
  metadata or from the running app is not measured. Until
  [build 173](docs/releases/1.0.0-173.md) the metadata recorded every
  Shortcuts action as allowed on a locked device; it now records each
  action's declared policy. Check on a locked iPhone that Siri asks for an
  unlock before **Read Task** and **Export Data**, and adds a task through
  **Capture Task** without one.
- Needs a device or a person: real drags and resizes (including the Tasks
  table row drag, a task dragged from Mac Today's list onto its time grid,
  and a task dragged onto a list in the Mac sidebar, where a build made with
  the 27 SDK lets the list row itself perform the drop), undo, context menus, Full Keyboard Access, the Quick Capture
  hotkey, Open at Login, the Control Center capture control, real-finger
  calendar swipes, watch checks on hardware, iPad hardware keyboard
  shortcuts, permanent delete on an iPhone, and a repeating task completed
  from a widget on an iPhone whose app is suspended, which should arm the
  next occurrence's reminder at once.

## Waiting on the owner

- Decisions: a Share extension and the App Store "Differentiate Without Color
  Alone" claim.
- The App Store listing, on hold until the owner resumes it. The listing
  (`apps/apple/docs/APP_STORE_METADATA.md`) carries its name, subtitle,
  description, and keywords in App Store Connect for every shipped language
  except Urdu, Hebrew, German, Dutch, Romanian, Indonesian, Malay,
  Vietnamese, Turkish, Thai, Greek, Bengali, Marathi, Telugu, and Tamil,
  whose listing copy is not written yet. Persian has no listing: App Store
  Connect offers no Persian localization. Screenshots exist for English and
  Simplified Chinese; the other locales show the English ones until their
  own are captured and uploaded. The sample datasets translate into every
  shipped language (`LorvexSampleText`), so those captures show sample
  content in their language.
- Up to five more languages, allowed by the owner on 2026-10-12 and not
  scheduled (translate them with Claude Haiku 5.5). Candidates, chosen for
  App Store reach among languages not yet shipped: Swedish, Danish,
  Norwegian Bokmål, Finnish (each `one`/`other`), and Czech
  (`one`/`few`/`many`/`other`); Hungarian and Catalan follow if a fifth slot
  is not Czech. Adding a language is more than its strings (2,700 catalog
  entries and 17 InfoPlist keys per language, measured with
  `localization_transfer.py export`): its `PLURAL_CATEGORIES` entry in
  `script/verify_localization_catalog.py`, its entry in the app's language
  list (`AppLanguageTests`), its quick-add vocabulary in
  `LorvexCaptureVocabulary.swift` with a `CaptureParser<Language>Tests` file
  and a pass of the fuzz probe, the widget and text-direction test tables,
  the App Store listing copy, and a capture review at the largest text size.
  The vocabulary and parser work is the part that needs a fluent reader.

## Standing rules

- Maintenance and its dates (TestFlight build expiry, certificates,
  toolchain, dependencies): `apps/apple/docs/release.md`, "Standing
  maintenance".
- The shipped set of thirty languages is complete
  (`apps/apple/docs/LOCALIZATION.md`, "Language coverage"), and the language
  count is capped at about thirty. Every new string carries every shipped
  language: `apps/apple/script/localization_transfer.py` exports what a
  language lacks and imports translations, and the catalog verifier and
  `LocalizationTests` reject a partial language.
- `schema/schema.sql` is the app's schema authority. Schema changes go
  through the numbered migration ladder and the sync-payload manifests
  (`schema/migrations/README.md`, `schema/sync_payload/`).

## Decided, not open

Recorded so they are not reopened without new information.

- A task repeating on the 29th or 30th skips the months that lack that day,
  as RFC 5545 says (`CalendarRecurrence.injectBymonthday`); only an anchor
  that is its month's last day becomes `BYMONTHDAY=-1` and follows month
  ends. Clamping the 29th and 30th would need a multi-day `BYMONTHDAY` with
  `BYSETPOS` that the repeat summary cannot word plainly, so it stays as is
  unless a simpler stored shape is found.
- Habit names in the widget tiles lose two to six characters on the small
  and medium widgets. The tile keeps every name at one size and tightens
  before truncating, two-line names do not fit two rows of tiles, and the
  habit's symbol and color name it too.
- No language model inside the app, on the device or in Apple's cloud
  (Foundation Models, Core AI, `SpotlightSearchTool`). Lorvex has no in-app
  AI runtime (`apps/apple/CLAUDE.md`, "Tech Stack"); an assistant reaches it
  through MCP or through App Intents.
- Not adopted from the 27 SDKs, because the app has no use for them:
  reordering and swipe actions outside `List` (the rows that reorder or swipe
  are already in a `List`), the URL-based document protocols (no documents),
  `AsyncImage` caching (no remote images), and AppKit's pull-to-refresh
  controller (no manual refresh, rule 12 of `apps/apple/CLAUDE.md`).
- The MCP helper stays in Swift; it does not move to the Rust SDK (`rmcp`),
  although that SDK is ahead (tier 1 against Swift's tier 3 on
  modelcontextprotocol.io, protocol 2026-07-28, 47 releases in a year
  against 3). The SDK is the thin part of the helper: 1.5 MB of its 13.4 MB
  of code, with the protocol wiring in two files of 199 lines, while the
  122 tools and the core they call are Swift. A Rust helper therefore needs
  either a C interface into the Swift core, which root `CLAUDE.md` hard
  rule 1 forbids and which would put a second async runtime and a second
  toolchain into every build, or a second implementation of the core, which
  is what the project removed (the Rust tree held a 57,500-line MCP server
  on `rmcp` and 335,429 lines of Rust in all; see
  `docs/decisions/pure-swift-core-port.md`). What the Rust SDK would bring,
  a newer protocol and no data-URL guessing, the helper's own Swift protocol
  layer brings (`docs/decisions/mcp-protocol-layer.md`).
  App Store review does not forbid a Rust helper. Reopen this only if
  Lorvex needs something only that SDK provides, such as a remote HTTP
  server with OAuth.
- No capture button on the Home Screen widgets. Capture is already one tap
  away in Control Center, on the Lock Screen, on the Action button, and in
  the app icon's quick action; a ＋ on a glance would repeat it (rule 12 of
  `apps/apple/CLAUDE.md`) and add chrome to a surface that stays neutral
  until something needs attention.
