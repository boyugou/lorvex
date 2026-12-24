# Engineering traps and data-flow facts

Rules for writing Swift, SwiftUI, AppKit, and UIKit code in this app that are
not visible from the code alone. Each entry states the rule and the reason it
exists. Where a hygiene rule, source pin, or test enforces it, the entry names
that check. Paths are relative to `apps/apple`.

Contents: [Crashes and isolation](#crashes-and-isolation) ·
[Async work and state](#async-work-and-state) ·
[Layout](#layout) · [Lists, sheets, and dialogs](#lists-sheets-and-dialogs) ·
[Gestures and hit targets](#gestures-and-hit-targets) ·
[Text, type, and locale](#text-type-and-locale) · [Widgets](#widgets) ·
[App Intents](#app-intents) · [System search](#system-search) ·
[MCP host](#mcp-host) · [Data and time](#data-and-time) · [Data-flow facts](#data-flow-facts)

## Crashes and isolation

- **Never build a binding with the failable `Binding(_:)` initializer.**
  `Binding($optional)` force-unwraps on every read, and a closing sheet reads
  once more after the value is nil, which traps. Use `Binding(unwrapping:)`
  (`Sources/LorvexMobile/MobileOptionalBinding.swift`) or `.sheet(item:)`.
  `verify_source_hygiene.py` rejects `Binding($`.
- **Never put a `ForEach` inside a `ViewThatFits` candidate.** SwiftUI evaluates
  candidates it does not choose on a background render thread, where a
  main-actor `ForEach` closure fails Swift 6's isolation check
  (`_dispatch_assert_queue_fail`). Use static `if` branches; leaf candidates are
  fine. Hygiene rule `view_that_fits_no_foreach` enforces it. A `ViewThatFits`
  whose first branch is flexible also flips branches at nearby widths.
- **Mark pure helpers on a View struct `nonisolated static`.** A View's statics
  and initializers are main-actor isolated. A Swift Testing test that calls one
  off the main actor kills the whole test runner with signal 5, reported only
  as `swiftpm-testing-helper ... unexpected signal code 5` while other tests
  look green. The same applies to `Equatable` on a main-actor View: write
  `nonisolated static func ==`.
- **Keep alignment questions away from a multi-line text view on iOS 18.** While
  something animates, SwiftUI lays out on a thread of its own
  (`com.apple.SwiftUI.AsyncRenderer`). A stack then asks its children for their
  text baselines, and an iOS 18 text view answers by resizing its text container
  and back, which marks it for a layout that the same thread runs. UIKit throws,
  and the app is gone. A `ZStack` of a `TextEditor` and its placeholder did this
  at the first typed character, on hosted iOS 18.5 simulators in nine of ten
  runs; iOS 26.5 is not affected. Put the text view into
  `MobileTextViewShield`, a `Layout` that answers for it. Turning animations off
  on the text view, or wrapping an own `UITextView`, does not help. The report
  shows `_UITextLayoutCanvasView layoutSubviews` under
  `CA::Transaction::flush_as_runloop_observer`; the question itself is only seen
  by recording who calls `setNeedsLayout` on that view.
- **Observe notifications with async sequences.**
  `.onReceive(NotificationCenter.publisher(...))` can crash when the
  notification is posted off the main thread. Use
  `.task { for await _ in NotificationCenter.default.notifications(named:) }`.
- **Declare every custom drag type in the Info.plists.** A `Transferable` type
  backed by `UTType(exportedAs:)` that exists only in Swift lets SwiftUI accept
  the drag but never calls the drop closure. Add a `UTExportedTypeDeclarations`
  entry conforming to `public.data` both to the Mac plist written by
  `script/build_and_run.sh` and to `Config/LorvexMobileApp-Info.plist`, and add
  the Swift file to `DRAG_TYPE_SWIFT_PATHS` in `script/verify_app_metadata.py`,
  which checks the declarations.
- **Pin the time zone of every calendar notification trigger.** A
  `UNCalendarNotificationTrigger` built from date components without a time
  zone fires at that wall-clock time in whatever zone the device is in. Every
  one-shot reminder goes through `UNCalendarNotificationTrigger.oneShot(at:)`
  (`Sources/LorvexCore/Support/ReminderNotificationTrigger.swift`).
- **Treat CR LF as one character.** Swift reads `"\r\n"` as a single
  `Character` that equals neither `"\n"` nor `"\r"`, so `== "\n"`,
  `contains("\n")`, and `split(separator: "\n")` miss Windows line ends. Use
  `Character.isNewline` or iterate unicode scalars; `LorvexListText` parses
  free-text lists.
- **Run recursive walks over swift-markdown output on the deep stack.**
  Deeply nested markdown overflows the default 8 MB thread stack.
  `MarkdownNote.init` builds inside `MarkdownDeepStack.run`, a 256 MB pthread,
  and a source over 100,000 scalars renders as one verbatim code block. Strip
  markdown for excerpts with the linear `LorvexMarkdownMarks.removed(from:)`,
  never `AttributedString(markdown:)`, which recurses.
- `NSApp` is an implicitly unwrapped optional and is nil in some test and tool
  contexts; write `NSApp?.keyWindow`.
- The `--ui-preview` binary is a bare SwiftPM executable without a bundle, so
  `UNUserNotificationCenter.current()` aborts there. Read notification status
  through the store's injected status provider.
- `CKContainer(identifier:)` traps in a build without the iCloud entitlement,
  so the XcodeGen Debug simulator host includes the development CloudKit
  entitlements. Use the injected controller for unentitled unit-test hosts.
- When SwiftUI traps (SIGTRAP), read the newest `.ips` report in
  `~/Library/Logs/DiagnosticReports/` before guessing:
  `LorvexApple-*.ips` comes from a debug build or tour, and
  `swiftpm-testing-helper-*.ips` from the test runner. Line 1 is a JSON header;
  the rest is JSON with `exception`, `termination`, and the triggered thread's
  frames.

## Async work and state

- **Release a busy flag before the post-mutation fan-out.** After a write, the
  app publishes to Spotlight, reminders, the badge, the widget snapshot, and
  runs a CloudKit cycle. Those steps await the network or the OS, so a busy
  flag or presented sheet held across them freezes controls and drops taps.
  End the flag after the write and the reads that show its result, then run
  the fan-out (`publishAfterTaskCreate()` on macOS; a detached
  `publishMobileSyncSurfaces()` or `habitSurfacesFlight` on iOS).
- **A save reports its own write.** An action whose caller acts on whether
  it saved (a sheet closes, Undo is offered) returns whether its write
  committed. The write runs in `performCanonicalMutation`; the reloads after
  it run in `reconcileAfterCommittedMutation`, which logs a failure instead of
  presenting it, and the database-change signal reloads again. The same holds
  for an action that returns nothing: a read that fails after its write is
  logged, and what follows the read (Undo registration, a toast, the
  selection, the editor's sync) still runs, so a stored change neither raises
  an alert nor loses its Undo (`afterSelectedTaskMutation`,
  `reloadTaskWorkspaceAfterCommittedMutation`). A refresh that is not part of
  the person's action, such as the reload after a sync, keeps presenting. A committed
  write reported as failed because a reload threw brings Save back for a
  change already stored, and a second press writes it again: a second
  check-in, or a "This and Following Events" edit of a series the first press
  already split. Never infer the outcome from the store's error state either:
  an error presented meanwhile by other work, or one not yet read, says
  nothing about this action.
- **Never block a cooperative-pool thread on something only async work can
  end.** Swift's cooperative thread pool has one thread per core (three on a
  hosted CI runner) and does not add a thread when one blocks. A blocking read
  of a child process's pipe, a semaphore or `NSCondition` wait, or a pause in
  a test seam, run inside a `Task`, holds its thread until something else
  ends it; when that something is a task too (a timeout that kills the child,
  the test body that signals), a few such waits at once leave it no thread and
  the whole process stops. Run blocking reads on a GCD queue and await the
  result (`MCPHelperProbe.readToEnd`). A test that pauses synchronous code
  starts that task with `Task(executorPreference: SerialQueueTaskExecutor())`
  (in each test target), so the pause blocks a queue's thread instead. To find
  such a wait, run a suite with `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`, which
  gives the pool one thread, and `sample` the process when it goes quiet.
- **Never await a single flight from inside its own work.** A refresh that
  awaits a sync cycle that awaits the same refresh flight deadlocks every later
  refresh and sync. Inside a flight, call the local reload directly
  (`performLocalRefresh()`); a sync cycle that needs fresh UI calls
  `refreshLocalSurfaces()`.
- **Decide "no unsaved edits" in the same synchronous step that adopts an
  async read.** Checking before the `await` lets a keystroke typed during the
  load be overwritten. Tag each read with the day or record it targets and drop
  it if the editor moved on. An autosave that stores a normalized form must not
  copy the saved text back into a live editor, and must compare "unsaved" under
  the same normalization (`DailyReviewEntry.isStored(...)`), or Quit stays
  blocked. Test these races with the gates on `StubCoreService`
  (`upsertDailyReviewGate`, `loadDailyReviewGate`, `updateTaskGate`); a
  `Task.yield()` passes alone and fails in the full run.
- **Bracket background database work on iOS.** The system ends a process with
  `0xdead10cc` when it suspends it while it holds a lock on a file in the App
  Group container, and the database is such a file. So a process that is
  suspended, or launched in the background, takes no database lock:
  `DatabaseSuspension` keeps a process-wide flag besides the per-connection one
  so a suspended process refuses lazy opens, install identity resolution and
  cutover leases before they acquire locks. Those operations count toward the
  suspension wait, and a contended `flock` exits its retry loop on suspension.
  After registering the new connection for suspension notifications, the
  opener checks availability again before applying the schema. The store
  reports `SQLITE_ABORT` so callers can retry on resume.
  The cold-launch refresh in the root view skips itself
  while suspended; the scene turning active resumes and refreshes. App Intents
  and notification actions that run in a backgrounded process wrap their work in
  `DatabaseSuspension.withBackgroundAccess(_:)` and report success only after
  the bracket ends. Every piece of such work, and the Watch receiver's commands
  and replica refreshes, counts as a `BackgroundDatabaseWork` user, which holds
  a UIKit background task while any user runs: work with no system window of
  its own would otherwise be suspended mid-transaction when the window it was
  woken in closes, and the task's expiration suspends the database first. At
  backgrounding, `BackgroundSyncFlush.flushThenSuspend(store:)`
  writes autosave drafts and runs a CloudKit pass; a new self-saving draft must
  be added to that flush. The first confirmed case (build 115, 2026-10-12) was a
  background launch whose root view refreshed and published the widget snapshot
  inside a write transaction when the process was suspended; read a report with
  `script/testflight_crashes.py`.
- **A refresh after a background write takes the store back.** A reminder's
  Complete or Defer button, or a Shortcuts action, opens the store only for its
  own write, so the refresh its signal starts would read a closed store. The
  store's observers call `refreshAdoptingBackgroundWrite()`, which brackets the
  refresh with `DatabaseSuspension.backgroundAccess`; a plain `refresh()` while
  suspended returns without reading, clearing, or raising an error. A silent
  push in the background ends with `reloadInboundSurfacesIfNeeded(after:)`,
  which is what re-plans reminders, the badge, and the widgets. The app starts
  the store's observers at launch, since a background launch builds no root
  view.
- **Suspending waits for the work in flight.** `suspend()` only interrupts a
  running statement; the operation still holds its SQLite lock and the storage
  `flock` until its thread has unwound. A host that ends its background task
  right after suspending can be suspended inside that gap, so it calls
  `DatabaseSuspension.suspend(waitingForOperations:)`, and every managed
  operation counts itself in before it reads the suspended flag
  (`operationWillBegin()` in `withStoreCutoverLease`).
- **Never touch the process-wide suspension state in a test.** Tests run in
  parallel in one process, and a real `suspend()` flags every connection the
  others hold open, which fails their writes with `SQLITE_ABORT` and can hang the
  run. Bind a state of your own (`DatabaseSuspension.$stateOverride`) to test
  `suspend()` and `resume()`, and `$suspendedOverride` to see a suspended store.
- **Keep view identity stable across reloads.** A reload that clears a cache a
  view's identity depends on rebuilds the view and drops its `@State`,
  including presented sheets. The symptom is several `onAppear` calls within a
  second; count them before blaming timing.
- **Key a view-owned `.task` on something that changes with the data.**
  `.task(id: key)` re-runs only when `key` changes. Keys in use:
  `AppStore.taskDataGeneration`, `MobileStore.taskWorkspaceRevision` and
  `habitDetailRevision`, `DayReviewReadKey` and `WeekReviewReadKey`
  (`Sources/LorvexCore/Models/ReviewReadKeys.swift`), and
  `AppStore.listPreviewKey`. Test a new key by making an assistant-style core
  edit, refreshing, and expecting the snapshot unchanged but the key different;
  a constant-key control must fail.
- An `@Observable` property assigned a value equal under `Equatable` does not
  notify observers.

## Layout

- **`.frame(maxHeight: N)` takes all of N** when offered it, and centers a
  shorter child. Alone it never shrinks below the ideal height; add
  `minHeight: 0`. Cap a scrolling region's height with `MobileScrollCapLayout`,
  which takes its content's height up to the cap.
- **An `HStack` offers each of two flexible children half the row**, so a
  label beside a long button wraps although room exists. Use
  `ViewThatFits { HStack { label; button.fixedSize(horizontal: true, vertical: false) }; VStack { … } }`
  or `.layoutPriority(1)`. A `.fixedSize()` chip holding user text overflows
  `LorvexFlowLayout`.
- **Never align marks with a fixed `alignmentGuide` offset.** An offset such as
  `center + 4` leaves marks several points low at large text sizes. Align to a
  hidden `Image(systemName: "circle")` in the row's font with
  `.frame(height: 0)` plus an overlay (`LorvexReviewAheadRow.markColumn`), or to
  one `@ScaledMetric(relativeTo:)` constant (`LorvexWeekReviewPage.moodDot`).
- **Measure width only with a `GeometryReader` that sizes its content to the
  proxy.** `Color.clear` in a `ZStack` reports the content's ideal width during
  transitions. A layout that depends on width must be stateless (a custom
  `Layout`); storing a measured width in state makes a pushed screen flip every
  frame ("Geometry action is cycling between duplicate values").
- **A row of `.fixedSize()` pieces never narrows, and the panel around it
  widens to fit.** The habit inspector's state label beside its Skip chip and
  menu fit in English and asked for more than the inspector's 300 pt in Russian
  and German, so the whole scroll content grew and the close button and the
  right edge of every panel went out of view. Give such a row a second layout
  in `ViewThatFits` (the state on a line of its own, wrapping if it must, with
  the chips below) and test it by rendering at a width narrower than the row
  (`ImageRenderer` with a proposed width, as `HabitDetailActionsLayoutTests`
  does). Check a new row in Russian or German at the smallest window with the
  tour (`-AppleLanguages (ru)`, `-uiPreviewWindowSize 1000x600`).
- **A `Table` column takes about 17 pt of cell padding beyond its width**, and
  the table squeezes columns toward their minimums but never below them, then
  scrolls sideways and cuts the last column at its edge. Keep the sum of the
  minimums plus 17 pt a column under the narrowest width the table gets, and
  let the column that truncates (the title) give up the room. Changing a
  column's ideal width does nothing while the table sits at its minimums.
- `.contentMargins` reaches a `List` but never a `ScrollView`.
- `NSHostingController.sizingOptions = [.preferredContentSize]` can recurse
  into a stack overflow; size a panel from `NSHostingView.fittingSize`. Read
  that size before setting `sizingOptions = []`: afterwards macOS 15 answers
  zero by zero and the window never appears.
- **A Mac toolbar action needs `ToolbarFlexibleSpace` before it to reach the
  trailing edge.** The workspaces show no window title, so an action otherwise
  starts beside the sidebar button. `ToolbarSpacer` alone covers macOS 26 and
  later only.
- `.offset` moves drawing but not menu, popover, or dialog anchors. Place an
  anchored view with `.alignmentGuide(.leading)` and `.alignmentGuide(.top)` in
  a top-leading `ZStack`.
- **Equatable rows and pages.** A stored `@Environment` or other
  `DynamicProperty` breaks the synthesized equality of `MobileTaskRow` and
  `MobileTaskRowContent`; read it in a child view. A page skipped by
  `.equatable()` never sees its parent's `@State`, so state a dialog inside a
  pager page reads must be part of the page's `Inputs`. Closures in inputs stop
  SwiftUI from skipping the view.
- Never nest a `NavigationStack` or `NavigationSplitView` inside a pushed view:
  the outer push silently does nothing. Attach `navigationDestination(item:)`
  to the enclosing stack.
- **`.navigationSplitViewColumnWidth` must be the column's outermost
  modifier.** Wrap it in another modifier, such as `.onGeometryChange`, and
  the split view ignores it and gives the column its default width. Measure
  inside it.
- **The main window's width is read from the window, not from the split view
  in it.** As the inspector starts to open and as it finishes closing, the
  split view asks for more width than the window has (the workspace's pane at
  its full width with the inspector beside it), and for a frame or two SwiftUI
  lays the `NavigationSplitView` out that wide: 1461 to 1924 points were
  measured in a 1440 point window whose own frame never changed. A geometry
  reading of the split view carried those widths into everything computed
  from the window's width, among them the task inspector's ideal width, which
  moved between 492 and 500 points during one opening.
  `WindowMinWidthEnforcer` reports the `NSWindow`'s content width to
  `MainWindowLayout` instead.
- **Measure an overlay inspector relative to the workspace.** On macOS
  27 the first pane of the native split can span the whole window, including
  the sidebar and the inspector. In a 1440 pt window with a 180 pt sidebar
  the workspace measured 1260 pt closed and 768 pt beside a 492 pt inspector.
  Counting the sidebar made every settled frame look oversized. The layout
  then held the next click until its one-second fallback and Today briefly
  squeezed its column to 321 pt on close. `InspectorSplitObserver` uses its
  own content width plus the overlay width. A conventional split keeps its
  divider. `InspectorSplitObserverTests.fullWindowOverlay` replays both ends
  of two cycles without advancing a clock.
  A background debug preview with sample data alternated open and close
  every 900 ms. SwiftUI reported detail appearance 69, 409 and 746 ms after
  selection. The fourth open had no appearance callback before the next
  close. After the fix the four callbacks took 79, 51, 52 and 40 ms.
  These timings exclude mouse handling and display presentation.
- **A workspace that is costly to lay out is laid out once for the
  inspector's slide, not once for each of its frames.** AppKit resizes the
  workspace's pane on every frame of the slide, and a page whose text wraps
  or whose rows choose among layouts by width does that work again each time.
  `MainWindowLayout.inspectorSlideWidths(inspectorOpen:showsTask:)` gives
  the width the pane has once the slide is over, from the update that opens
  or closes the inspector; Today lays its column out for that width
  (`TodayPageFrame`) and has its pane's width again when the layout reports
  the slide over. The move to that width must not be animated, or the column
  is laid out on every frame of the animation instead: an animation keyed to
  a value that changes in the same update reaches the column through its
  container, and a `.transaction` on the container that clears the animation
  while the page has a frame keeps it out. Where Today's rail stays beside
  the inspector, the rail's width follows the pane's on each frame instead,
  and the `Layout` that places the column and the rail works it out from its
  own bounds (`TodayPageLayout.railWidth(inRow:share:)`): a width that
  changes on each frame, passed in as a view's input, builds that view's
  body again on each frame. The page's body is then built once for the
  slide; the rail's own content, whose grid reads its width, is laid out
  again on the frames where its width changes, which are those where the
  pane is narrower than the full column and the widest rail.
- **The inspector's width at the end of its slide is read from the split
  view, not worked out.** The widths come from the AppKit split view that
  holds the workspace's pane and the inspector (`InspectorSplitObserver`).
  On macOS 27.2, while the inspector slides in, its column's frame grows
  frame by frame (0, 83, 228, 284, 320 points in one opening), and the view
  the column holds, the split view item's view, has its final width from the
  first of those frames. That is the width to lay a workspace out for, and
  the frame in which the column has reached it is the end of the slide.
  Until a frame shows that width, an opening uses an expected one: the ideal
  width the column is given then, at which six of six measured openings
  stood, two of them after the divider had been moved and the inspector
  closed. Changing the column's ideal width while it
  stands open does not move it; changing its range brings it inside the new
  range. Closing, the column slides out and the pane fills the split view
  on the last frame. An opening that gives a workspace no widths reads the
  view's width in the same way, for its own end alone: the width the
  column was expected to open at does not hold where the window grows for
  the inspector.
  Other versions of macOS are not measured. `MainWindowLayout` therefore
  takes the view's width only once a frame has shown the view wider than its
  column. Where a frame shows the view as wide as a column that has only
  started to slide in, that opening keeps the expected width, and no later
  opening in the window has widths: a workspace follows its pane through
  them. Where the split view shows no such view at all, every opening keeps
  the expected width, and a slide no frame ends is over after
  `MainWindowLayout.inspectorSlideAllowance`.
- **Use both endpoints when a panel takes another panel's place.** A
  conventional split loses its width prediction when the sidebar moves.
  A full-window overlay can use the window and sidebar widths directly.
  In a 1080 pt window, Today gets 760 pt beside a 320 pt inspector and
  848 pt beside the returning 232 pt sidebar. Keep the overlay measurement
  when both panels are hidden. Counting a divider there can move the
  Calendar plan rail below the week grid at the 940 pt breakpoint.
  Calendar restores the rail while the outgoing event is still selected.
  Otherwise the grid briefly takes the extra 320 pt. Run
  `LORVEX_MEASURE_CALENDAR_RAIL=1 script/verify_swift.sh --filter CalendarPlanRailTimingTests`
  to check the actual month cells in both window types.
- **The inspector is told to show or hide only while it is at rest.** On
  macOS 27.2, `.inspector(isPresented:)` told to close while its column
  still slides in leaves that column on screen, part of the way in and
  empty, with the binding reading false; told to open while the column
  slides out, it finishes closing and sets the binding to false. So the
  binding does not read the selection. It reads
  `MainWindowLayout.presentsInspector(wanted:)`, which follows the selection
  while the inspector is at rest and holds where the slide is heading
  until the slide is over: the column is at its whole width, or closed, in
  a frame the split view reports or in a reading the layout takes of it, or
  `MainWindowLayout.inspectorSlideAllowance` has passed. A view that needs
  to know whether the inspector is on screen reads the same, not
  `AppStore.isMainInspectorOpen`, which says what the selection asks for.
  A close the person makes (`AppStore.closeInspector(on:)`) is the one
  time the two differ at rest: the inspector is held closed while its
  subject stays selected, so it slides out still showing the subject, and
  the selection clears when the slide is over. The inspector's content is
  the same view throughout, so nothing in it loads again; it takes no
  clicks, and a field being edited in it stops being edited as the close
  is asked for. Only a change of the selection's value gives the close up:
  the draft save that blur starts writes the same task back, and must not
  reopen the inspector.
- **A slide's end is told on any frame the split view has room for.** Where
  the inspector takes the sidebar's place the split view is as wide as the
  window, which is wider than the area right of the sidebar that a
  workspace's widths are worked out in. Passing those frames over left
  every opening on such a screen to end by the allowance, and a closing
  asked for in that second waited for it. `MainWindowLayout` ends a slide
  on a frame no wider than the room the split view has: the window's
  width, less the sidebar's while the sidebar shows. With the layout told
  that its screen is 1147 points wide, an opening ended about 0.3 s after
  its first frame, and a closing asked for 0.5 s after the opening began
  started about 0.05 s later.
- **A frame that changes the inspector's view and leaves the pane alone is
  not reported.** An event selected while a task inspector slides in brings
  the column inside the event's range, and the view in it narrows to the
  column after the pane has stopped. No layout pass of
  `InspectorSplitObserver` follows and no resize notification, and that
  opening ended only by the allowance, 1.04 s after it began. While the
  inspector slides, `MainWindowLayout` reads the split view itself every
  `MainWindowLayout.inspectorCheckInterval` (`readWorkspaceSplit`) and
  takes what it reads as a frame; the same opening then ended within
  0.31 s of its first frame in two runs.
- **SwiftUI sets the inspector's binding to false when a closing it was
  told to make comes to its end.** By then the selection may ask for the
  inspector again, and clearing it there loses that. The binding
  (`MainWindowLayout.inspectorPresentation(wanted:dismiss:)`) takes a
  dismissal only while `MainWindowLayout.inspectorStandsOpen`.
- **The split view drops a request to hide the inspector that comes just as
  the column reaches its width.** On macOS 27.2 a request made in the update
  after the frame that shows the column all the way in was dropped in all
  twelve tries, and one made 40 ms or more later was taken. Nothing the
  split view publishes changes in between: not its collapse flags, its
  frames, its constraints, or its resize notifications. SwiftUI passes the
  binding's value on again whenever the view that presents the inspector is
  updated. So `MainWindowLayout` does not wait for a moment it cannot see:
  at each `inspectorCheckInterval` of a slide it reads the split view, and
  while the split view has not begun to follow it counts
  `inspectorAskCount` up. Making the binding reads the count, which updates
  `ContentView`. A closing has begun once the split view counts the
  inspector as hidden or shows its column narrower than it was. One more
  request was enough each time.
- **An inspector with no view in it loses its column widths.**
  `.inspectorColumnWidth` reaches the split view through a view. With the
  selection cleared the inspector's content was empty, the column took the
  split view's own minimum of 270 points, and every closing began with the
  column snapping to that width. `ContentView` keeps a clear view in the
  inspector while it has nothing to show, and
  `MainWindowLayout.inspectorShowsTask(selected:)` keeps the widths of what
  the inspector last showed until it has closed.
- **A closing begins with the column at the ideal width it is given.** On
  macOS 27.2 the split view brings the inspector's column to its ideal
  width in the first frame of a closing, whatever width it stood at: a
  task shown in a column 320 points wide, because an event was selected
  first, widened to its ideal 441 points and slid out from there, and a
  column that an event had narrowed to 380 points dropped to 320. While the
  split view does not show the inspector,
  `MainWindowLayout.inspectorColumnIdealWidth(presented:showsTask:)` is
  the width the column last stood open at, so a closing begins where the
  column stands: at 320 and 380 points in those two cases, and at 380 and
  500 points after the divider was moved there. The next opening has its
  subject's ideal width again.
- **Today's schedule moves between the column and the rail only while the
  inspector is at rest.** A window that grew for the inspector fits the rail
  once the inspector closes. The page keeps its placement through the
  closing slide, where it is laid out once without animation, and takes the
  new one when the slide is over, as an animated change of its own. The
  placement it keeps is recorded, as the page is laid out, in a reference
  the view holds in `@State`. A `@State` value written from `onChange` takes
  effect in a later update: a layout in the same main-actor turn, such as an
  opening right after the window narrowed, still reads the value before it.
- **The split view's width is one point less than the width right of the
  sidebar, and between its pane and an open inspector stands a one point
  divider.** Take both from the split view. Its width is valid on any frame
  that fits the area right of the sidebar, at rest or not, so a width kept
  from before a slide goes stale when the window is resized during it.
- **A window too narrow for the inspector grows a frame or two after the
  inspector starts to open.** `WindowMinWidthEnforcer` widens it one turn of
  the run loop later, and until then the sidebar is squeezed to its narrowest
  and the split view is laid out wider than the area it has (1275 points in
  an area of 1140 in one opening). The pane's widths during such an opening
  follow no single slide, so `MainWindowLayout` gives none for it, as it
  gives none on a screen where the inspector takes the sidebar's place, and
  a workspace follows its pane. A window grows once and stays that wide.
- **A scroll asked for while a window opens is dropped.** macOS sizes a scroll
  view more than once as its window opens (a first pass can report a container
  a few dozen points tall), and `ScrollPosition.scrollTo` or
  `ScrollViewReader.scrollTo` called on appear, or inside the layout pass that
  reports a size, does nothing. Ask from `onScrollGeometryChange`, one turn of
  the main actor later, and repeat until the reported offset is the target. A
  size reported while the window opens may not be the one that holds, so ask
  again when the size changes under a view the person has not scrolled
  (`CalendarTimeAxisTracker`).
- **A scroll asked for from `onChange` can land after the frame it is for.**
  `ScrollViewReader.scrollTo` called from the `onChange` of the value whose
  update replaced a list's rows sometimes takes effect a frame after those
  rows are drawn, so the new rows appear at the old offset and then jump. A
  list whose rows must start at the top when they are replaced gets a new
  identity with them, which gives it a new scroll view at the top in the same
  frame (`TasksView` per list scope); the probe's `lists` scenario checks the
  offset after each switch.
- **A workspace can be open in two windows that share one store.** The main
  window and a workspace's own window (⌥⌘1–⌥⌘5) draw from the same
  `AppStore`. A value a window derives from its own size and writes to the
  store when it changes, such as where Today places its schedule, is
  overwritten by the other window; write it again when the window becomes key
  (`TodayView`).
- **Keep the main window's search and principal toolbar owners outside the
  changing workspace branches.** AppKit can keep outgoing toolbar items alive
  during navigation. Updating geometry shared with a retiring workspace can
  register its native identifier twice. `WorkspaceModeToolbar` owns the mode
  items once at the window root, while `WorkspaceToolbarOwner` publishes live
  workspace bindings and retires old geometry models. Toolbar bookkeeping is
  coalesced on the main queue; never force a nested window layout from it.
- **Keep toolbar state that must outlast a visit in `WorkspaceToolbarContext`.**
  Every change of workspace is a new pane (next entry), so
  `WorkspaceToolbarBoundary`'s view and the workspace's
  `WorkspaceToolbarLayout` are built anew on every visit, and what they hold
  is lost. SwiftUI also takes the search item out and puts it back between the
  old boundary leaving the window and the new one joining it, so neither sees
  it arrive. The context lasts as long as the window: it starts a new layout
  where that workspace's toolbar last settled with the inspector closed (the
  state every visit starts in, since leaving a workspace clears what its
  inspector shows) and makes it the active one as the workspace appears
  (`prepare`, `retire`), and its `WorkspaceSearchWidthKeeper` caps the search
  field as AppKit adds it back or the window turns to another workspace.
  Without them, every visit draws the toolbar at default positions and then
  moves it into place. A new boundary also schedules its reads before it joins
  the window, and they can run back to back once the workspace is built,
  before AppKit lays out what they changed; it reads once more after a change
  that resizes an item (`scheduleRereadAfterResize`).
- **Do not put the main window's workspaces in one container.**
  `WorkspaceView` is the content of the inspector's split view, and the split
  view replaces its content pane (the split view item, its view controller and
  its hosting view) whenever that content's identity changes. The bare
  `switch` gives every workspace an identity, so every change of workspace is
  a new pane. A container around the `switch` (a `ZStack`, with or without an
  identity transition) keeps one pane and saves 15 to 35 ms of main-thread
  work a change, but SwiftUI then drops a change of workspace that lands in
  the same update as a change of column visibility and of window width: the
  pane and the toolbar go on showing the workspace before, with no error,
  while the store and the sidebar name the new one. A change of workspace
  with only one of the other two is fine, and so are all three when the
  change of workspace comes a millisecond later. `WorkspaceToolbarGeometryTests`
  makes all three at once between two of its pages and failed in about half
  its runs with a container, never without, so run it several times
  (`LORVEX_TEST_WORKSPACE_TOOLBAR=1`) before trusting a change to what the
  pane holds; one pass shows nothing.
- **Do not give each workspace a hosting view of its own.** Keeping a
  visited workspace alive in its own `NSHostingView`, out of the window while
  another shows, does not make returning to it cheap: the page is laid out
  again and most of it is evaluated again. The first stretch of main-thread
  work on a return was 43 percent shorter than building the page for Today,
  12 to 22 percent shorter for four other workspaces and no shorter for
  Memory (`ROADMAP.md` has the figures). The
  nested view is also outside the scene. It has no undo manager and no
  working `openWindow` action, it learns its safe area a layout pass late,
  its `@AppStorage` reads the standard defaults, and copying the whole
  environment into it dims views that should not be dimmed. And several
  hosting views that read one `@Observable`
  store can leave a root view on old state: a write then sometimes runs a
  root's `body` from inside the property's `willSet`
  (`ObservationCenter.invalidate`, `GraphHost.asyncTransaction`,
  `GraphHost.flushTransactions`), before the value is stored. That body reads
  the old value, the observation it registers no longer sees the write, and
  the view shows the old state until something else it reads changes. It
  was seen on `ContentView` and on the window's toolbar when the window was
  resized and the workspace changed in one main-queue turn, in every round
  of some process runs and in none of others, and never with all workspaces
  in the window's own view graph.
- **A sidebar pick is drawn before the workspace it opens.** Building a
  workspace's views takes 100 to 170 ms, and a selection that navigated the
  store directly would be committed with them, so a click would show
  nothing for that long. The sidebar's rows go through `SidebarPick`: it
  shows the row as selected at once and calls the store's navigation in the
  run loop turn after that frame is committed
  (`MainRunLoop.afterNextCommit`). A list opens once its first rows are
  read (`openTaskListScopeAfterReading`, at most 150 ms), so its header and
  rows appear in one frame instead of the header over a loading row; the
  row stays shown as selected meanwhile. The repeats of a held key wait
  instead until they stop, so the rows an arrow key passes are not built. Do not
  move the delay to the other side, with the store navigating at once and
  the content following a frame later: navigating also clears the search
  text and the inspector's selection, and for some destinations the list
  scope and the Review mode, and the workspace still on screen would draw
  all of that for a frame. `SidebarPickTests` selects a row in the real
  list, and `verify_source_hygiene.py` keeps the sidebar's views from
  calling the store's navigation themselves.
- **An `NSViewRepresentable` that needs its window must wait for
  `viewDidMoveToWindow`.** SwiftUI can build the view before the window holds
  it, so `view.window` read once after `makeNSView` is sometimes nil, and
  `updateNSView` does not run again while the inputs stay the same
  (`WindowMinWidthEnforcer`).
- **A scroll bar the system shows at all times paints an opaque track.** With
  "Show scroll bars: Always", or a mouse without a scroll ball, AppKit draws
  the legacy scroller: a near-white track the full height of the scroll view,
  over whatever tint the page has. SwiftUI's `ScrollView` offers no style for
  it. Skipping the track alone is not enough: AppKit's knob is blended for the
  track and turns dark gray on the page. `LorvexScroller` draws no track and its
  own knob in `tertiaryLabelColor`; use `LorvexScrollView` for every scroll
  view the Mac shows, and `LorvexScrollerAnchor` behind a `List` row. Check with
  `LORVEX_TOUR_EXTRA_ARGS="-AppleShowScrollBars Always -lorvexSeedStressData"`,
  since a scroll bar shows only when the content overflows. In a test,
  `cacheDisplay` records nothing of a stock `NSScroller`, which AppKit draws in
  layers; only a subclass that overrides a drawing method draws into it.

## Lists, sheets, and dialogs

- **A `ForEach` in a plain `VStack` builds every row, on screen or not.** With
  4,000 tasks finished in one day, opening Today held the main thread for more
  than five seconds, and so did opening the inspector beside it, because each
  layout measured every row again. A height cap around the stack does not help.
  Put rows whose number has no limit in a `LazyVStack`, also when an outer
  stack is lazy: the outer one treats the section as one row.
  `LongListLayoutTests` compares how many views a long and a longer list build.
- **A hierarchical style inside a tinted control draws in the accent color.**
  `.foregroundStyle(.secondary)` or `.tertiary` inside a `Button`, `Menu`
  label, or List-row button resolves against the tint, producing faint blue at
  about 2:1 contrast; inside a widget `Link` it becomes an accent shade. Use
  `Color.secondary` for glyph-only controls and `.foregroundStyle(.primary)` on
  the button for multi-level labels. Never use `.tertiary` for information.
- A plain `List` row `Button` paints its title and icon separately; only
  `.foregroundStyle` on the button paints both (`mobileDestructiveRowStyle`,
  `mobileAccentRowStyle`). A `List` tints `Label` icons with the accent.
- **A `confirmationDialog` is a popover anchored at the view that carries it**
  and has no Cancel button; the user dismisses it by tapping outside. Attach it
  to the control that raises it (`mobileDeleteConfirmation(...)`).
- **A destructive-role swipe button closes its row's dialog before it shows.**
  Swipe buttons that raise a confirmation carry no role and use
  `.mobileDestructiveSwipeStyle()`. Swipe buttons take the accent tint over
  their role; `mobileNeutralSwipeStyle()` (`.tint(nil)`) gives gray.
- A `.sheet` attached to a `Section` can need two taps; attach tap-driven
  presentations to the tapped view.
- **A sheet keeps drawing from live state while it slides away.** Once a
  sheet starts closing, SwiftUI no longer runs the presenter's content
  closure, so values passed in and an `if let` around the content stay as
  they were. The sheet's own views still redraw from any store state they
  read, on iOS and macOS alike. A close leaves everything the sheet shows
  as it was:
  - The Mac list, habit and event sheets own their form: the presenter
    makes a `ListDraft`, `HabitDraft` or `CalendarEventDraft` object when the
    sheet is requested and presents the sheet with it (`sheet(item:)`), and
    the store's save takes the draft. Nothing but the sheet writes to it
    (apart from the lookup that fills an event edit's calendar picker), so it
    stays as it was while the sheet closes, and two windows with a sheet open
    never edit one form. The draft also carries its save state, so a second save of
    it does nothing. The habit inspector's Repeat editor makes its own
    `HabitDraft` the same way. A new Mac sheet follows this pattern.
  - A sheet whose draft lives in the store (the iPhone and iPad sheets) is
    set up by every way that opens it (`beginCreate…Draft`,
    `prepare…Draft`), and a store action does not empty that draft after a
    save. A draft that must be cleared afterwards is cleared in the
    presenter's `onDismiss`, as the memory composer does.
  - The capture sheet keeps its draft for the next capture, so it shows a
    frozen copy, `closingCaptureDraft`, until `onDismiss`.
  - A sheet that saved keeps its spinner and its disabled button until it is
    gone (a `saved` state in the view, or a submission that stays saving).
    Emptying the draft used to be what disabled the button, so without this
    a second tap during the slide saves again.
  - A list the sheet loads for itself does not reload for the change its
    own commit made (the Today task picker, the plan-tomorrow forecast).
  A presented confirmation dialog keeps the title, message and buttons it
  opened with until it is gone, so its title can read state its buttons clear.
- **A page cannot show an alert over its own sheet.** On iOS the page closes
  the sheet to present the alert, and what was written there is gone (seen on
  iOS 26.5 with a refused New Event). On the Mac the window's alert waits until
  the sheet is closed. So the topmost sheet shows the store's error: iPhone and
  iPad sheets do through `mobileSheetTitle(_:)`, and one without that title
  mounts `mobileSheetErrorAlert()`; a Mac sheet that stays open after a failed
  save mounts `lorvexSheetErrorAlert(_:)`.
- **A Mac sheet is centered, so one that changes height moves its top edge.**
  The command palette keeps its sheet at one size and draws a smaller panel
  inside it. `.presentationBackground(.clear)` does not clear the sheet:
  AppKit adds a material card behind the content view after the first layout,
  and it can be hidden once `NSWindow.willBeginSheetNotification` is posted
  (`CommandPaletteSheetWindow`).
- **`onHover` fires for a row that slides under a pointer at rest.** In a list
  whose rows change while the person types, move the highlight only when the
  pointer's own location changes (`CommandPaletteModel.pointer(at:over:)`).
- A root `.tint` reaches only views inside it. Put `.tint(.accentColor)` last
  in the root body, or sheets draw a black Cancel.
- iPad sheets are floating cards sized by their detents, and
  `horizontalSizeClass` reads `.compact` inside them. The presenter passes
  `showsAsCard`; detents come from `MobileEditorSheetDetents.detents(...)`.
- An inline sheet title has about 135 pt between the toolbar's glass buttons;
  use `mobileSheetTitle(_:)`, which steps the text down to fit.
- A popover anchored on a view that changes parent is dismissed. Keep one
  `ForEach` inside one custom `Layout` instead of moving rows between
  containers.
- iOS 26 inset-grouped Lists clip a section's first and last rows to a 26 pt
  corner. Open and close such a section with a zero-height `Color.clear` row
  plus `.environment(\.defaultMinListRowHeight, 0)`.
- Row separators start at the leftmost `Text`. A `List` ignores
  `defaultScrollAnchor`. A `VStack` of sub-rows is one List row; use `Group`
  for separate rows.
- The iPhone Habits screen has two row builders: `regularList` (iPad and batch
  mode) and `MobileStoreHabitsSection` (iPhone). An action added to one is
  missing from the other; pin both in tests.
- Selecting a `Tab` marked `.hidden(true)` aborts in UIKit. `MobileTab` holds
  only the tabs that are drawn, and a test guards it.

## Gestures and hit targets

- **A SwiftUI drag-type gesture that can begin on a view takes every touch**,
  even through `simultaneousGesture`, and blocks a UIKit-backed
  `TabView(.page)` pager. The Day and Week grids read scrolling from
  `.onScrollPhaseChange` and lift events with a UIKit long press
  (`MobileCalendarEventLift`); a source pin forbids `DragGesture`,
  `LongPressGesture`, and `simultaneousGesture` there.
- A `.contextMenu` with items delays sibling recognizers by about 0.4 s, so a
  liftable calendar block carries an empty menu builder.
- `TabView(.page)` creates the destination page at swipe time and relays out
  everything if its id list changes. Keep page ids fixed, give content only to
  pages within `MobileLivePages.keptEachSide` of the current one, make pages
  and cells `Equatable`, and never draw repeated chrome with `Canvas`.
- Small Buttons take touches up to about 40 pt outside their frame. Where
  several targets sit close together (iPad month cells), use one
  `.onTapGesture(coordinateSpace: .local)` and resolve the target from the
  location (`MobileCalendarMonthDayCell.chipIndex(atY:...)`).
- A plain-style Button row responds only on drawn content; add
  `.contentShape(Rectangle())`. A List cell clips touches outside its bounds;
  grow a small row with `minHeight: 44`. To reach a 44 pt target without moving
  the layout, pad the label and apply a matching negative padding outside the
  button.
- `.accessibilityIdentifier` on a container replaces its children's
  identifiers; add `.accessibilityElement(children: .contain)` first.
  `.accessibilityLabel` after `.accessibilityElement(children: .combine)`
  replaces the merged text; put extra facts in `.accessibilityValue`.
- A Mac view with only `.onTapGesture` has no Tab stop. Add
  `lorvexKeyboardActivation(_:)` (hygiene rule `paired`); VoiceOver still needs
  an `accessibilityAction`.
- **A page does not follow a field that grows.** On iOS 26 a list or a form
  scrolls to a `TextEditor` or a `TextField(axis: .vertical)` when it gets the
  keyboard, and not again, so the lines after that are written behind the
  keyboard. `MobileCaretFollower` follows every text view of the iPhone and iPad
  app, so a new field needs nothing of its own; `GrowingFieldTests` writes in
  three of them. Take the room from the scroll view's `adjustedContentInset`,
  which has the keyboard in it. The window's `keyboardLayoutGuide` stayed at
  zero when nothing was laid out against it.
- **A custom keyboard ring must not add another `.focused` binding.** Task
  rows already bind through `workspaceTaskRowFocusTarget`; read `isFocused`
  from a child overlay placed before `.focusable(true)` instead. Disabling the
  system ring also disables descendant focus effects. An inner
  `.focusEffectDisabled(false)` cannot override an outer `true`; restore
  `.environment(\.isFocusEffectEnabled, true)` on independent child controls.
- Every animation goes through `Sources/LorvexCore/Support/LorvexReduceMotion.swift`
  (`lorvexAnimated`, `.reduceMotionAnimation`, `.reduceMotionFade`,
  `.reduceMotionBounce`, `.reduceMotionPop`); SwiftUI does not gate
  `withAnimation` or `.animation` on Reduce Motion. Its timing is a
  `LorvexDesign.Motion` token, chosen by the table in
  `docs/design/DESIGN_SYSTEM.md` section 9 (`verify_design_tokens.py`
  rejects a literal curve). A pop-and-return scale must be skipped under
  Reduce Motion, not only un-animated. `.reduceMotionAnimation(_:value:)`
  on a view also animates where its container puts it and how large, when
  those change in the same update as the value; a view that is to fade
  where it is put uses `.reduceMotionFade(opacity:)`, whose animation is for
  the opacity alone and leaves the view's place to whatever else animates
  that update. Any new fold header applies
  `.lorvexFoldState(isExpanded:)` so VoiceOver reads whether it is open.
- Mac window shortcuts are Option-Command 1 to 5; Shift-Command 3, 4, and 5
  belong to the system screenshot tools. Check the menus for a conflict before
  binding a shortcut.

## Text, type, and locale

- **A macOS `TextField(axis: .vertical)` drops its last line** when the font's
  cell height is slightly above SwiftUI's rounded frame. `.title2` does this;
  `.title`, `.title3`, `.headline`, `.callout`, `.subheadline`, and fixed 17 pt
  semibold do not. `LorvexDesign.Typography.detailTitle` is fixed 17 pt
  semibold, and `TitleFieldFitTests` checks frame height against
  `cell.cellSize(forBounds:)`; rerun it after changing a multi-line field's
  font.
- A `lineLimit(n)` text that truncates mid-word with room below needs
  `.fixedSize(horizontal: false, vertical: true)`.
- A single-line macOS `TextField` keeps pasted line breaks.
  `View.lorvexSingleLine($text)` with `LorvexCaptureParser.singleLine(_:)`
  rewrites the text from `.onChange`; a transforming `Binding` setter does not
  re-sync an active field. AppKit's select-all on focus overrides a caret
  position set in the same turn; set it again from
  `.onChange(of: fieldFocused)`. The core folds a title's or name's line breaks
  to a space itself (`UnicodeHygiene.sanitizeSingleLineText`, on every local
  write of a task title, list name, habit name, and event title), so a field
  without that modifier still stores one line.
- **A wrapped `NSTextView` is not a mirror of its binding.** While an input
  method composes (Chinese, Japanese, Korean, a dead key), the text view holds
  marked text the binding does not: AppKit posts no `textDidChange` for an
  edit made while text is marked, and none for undo or redo under TextKit 2.
  An `updateNSView` that assigns `string` whenever it differs from the binding
  therefore erases the composition, or puts undone text back, on any refresh,
  such as the one an autosave causes. Compare the binding with the value the
  editor last wrote or showed instead, and assign only when the binding moved
  (`LorvexPlainTextEditor`, `PlainTextEditorCompositionTests`). SwiftUI's own
  `TextField` keeps marked text through a refresh and needs none of this.
- **A text view that outlives its document carries the document with it.** A
  `Binding<String>` says what the text is, not whose it is. Where one view
  shows whichever record is selected, as the task inspector does, an editor
  kept across the change still holds the last record's marked text and undo
  steps, and each can end up saved in the next record: the composition when it
  commits, and an undo step when Command-Z replays a range of the old text
  inside the new one. Two records with the same text are the worst case,
  because nothing in the value changes. Three rules close it, and
  `TaskNotesCompositionTests` holds them:
  - Name the document. `LorvexPlainTextEditor` takes a `documentID` and builds
    a new text view when it changes. The ID names the draft the person began,
    not a value a save can change: a memory entry gets its key when it is
    first saved, and an ID made from the key rebuilt the editor under the
    person's hands (`memoryDraftGeneration`, `MemoryComposerEditorTests`).
  - Give the text view its own undo manager (`undoManager(for:)`), and empty
    it whenever the text is replaced from outside. The window's undo manager
    is shared with every other undoable action in the window.
  - Guard the write as well as the read. The selection changes before SwiftUI
    updates the views, so for a moment the editor on screen still holds a
    binding made for the previous record. A binding that reads "the draft, if
    it is this record's" must also refuse a write when the draft is another
    record's (`taskNotesBinding(for:)`, the review form's `journalBinding`,
    the memory composer's `contentBinding(generation:)`). The editor leaves a
    refused write's text where it was and offers it again with the next
    change or when focus leaves.
- XXXL is a standard text size, not an accessibility size. Rows with a time
  column switch layout on `DynamicTypeSize.stacksTimeColumn` (xxLarge and up,
  `LorvexTextSizeLayout.swift`). A `@ScaledMetric` base must hold at the
  smallest size, and a subtree with a capped size needs its `@ScaledMetric` in
  a child struct. Accessibility-size task metadata is one interpolated `Text`
  with no-break spaces (`Text + Text` is deprecated). Helpers:
  `lorvexUnbreakable`, `lorvexDotJoined`, `lorvexClockRangeLabel`,
  `lineLimitUnlessAccessibilitySize`.
- Japanese line breaking splits Latin text between a letter and a digit, so
  user content goes through `Text(userContent:)` or
  `userContentTypesetting(_:)`.
- `Int()` and `Double()` read ASCII digits only; use `LorvexNumberInput`. In
  regular expressions `\d` matches digits of every script, and ICU reads `[:`
  as the start of a POSIX class name (write `[：:]`).
- The `.abbreviated` relative date style returns a bare signed number in
  French, Russian, and Romanian; `LorvexDateFormatters.relativePhrase` falls
  back to `.short`.
- `localizedStandardContains` misses ł, ø, æ, đ, ı, and Arabic hamza forms; use
  `String.containsSearchTerm(_:)`.
- AppKit mirrors layout only while `AppleTextDirection` is on, and that follows
  the system language list, so
  `LorvexAppleTextDirection.alignWithRunningLanguage()` runs first in app
  init. SwiftUI mirrors `rotationEffect` angles but not shapes: every ring arc
  is a `LorvexProgressArc` (the hygiene gate rejects `.trim(from:`), badges are
  placed with padding instead of `.offset`, and a fraction is one `Text`.

## Widgets

- WidgetKit draws only SwiftUI. On macOS `.buttonStyle(.borderless)` renders as
  a yellow placeholder; use `.plain` (hygiene rule).
- macOS widget text styles are small (title2 17 pt, body 13, subheadline 11,
  footnote and caption 10), so widgets use the `WidgetType` roles.
- Scripts with tall line metrics (Tamil, Telugu, Thai, Hindi, Urdu, Persian,
  Arabic, Bengali, Marathi, Vietnamese) make `ViewThatFits` reject rows that
  fit in Latin. `WidgetTypesetting` applies English typesetting for an
  allow-list of widget text.
- Widget timelines bake localized strings in when they are built; a language
  change shows after the next reload.

## App Intents

- **Declare an intent's `authenticationPolicy` in the intent's own body, as a
  `static let` with a literal value.** The build's App Intents metadata step
  reads only what a type declares itself. A value a protocol extension supplies
  is true at run time, so a test that reads `Intent.authenticationPolicy`
  passes, and it is absent from `Metadata.appintents`, which then records the
  intent as `.alwaysAllowed`, runnable on a locked device. The same holds for
  `isDiscoverable`. `verify_system_entrypoints.py` checks every intent's
  declaration against the tier protocol it names, and
  `extract_app_intents_metadata.py` fails the Mac build on an action without a
  declared policy.
- **Read the built metadata when a static intent property matters.** In a
  built app, `Frameworks/LorvexSystemIntents.framework/Metadata.appintents/extract.actionsdata`
  (iOS) or `Contents/Resources/Metadata.appintents/extract.actionsdata` (Mac)
  is JSON: each action has `authenticationPolicy` (0 always allowed, 1 requires
  authentication, 2 requires local device authentication),
  `isAuthPolExplicit`, `isDiscoverable`, and `visibilityMetadata`.
- **`swift build` does not validate an intent or entity that adopts an app
  schema.** The `@AppIntent(schema:)` and `@AppEntity(schema:)` macros accept
  a type that leaves schema fields out. The Xcode build's metadata step
  rejects it: every parameter and property of the schema must be declared,
  with nil or empty for what the app has no place for, and every entity an
  action takes must be one Siri can look up, which a default
  `EntityStringQuery` satisfies. Run `script/ios_sim_build.sh` after touching
  a schema type. The schemas' exact fields, result types and the
  confirmation wording the system shows are in the toolchain's
  `usr/lib/AppIntentSchemas.framework/Resources/AppIntentSchemas.sqlite`;
  copy the file before opening it, since SQLite cannot open it in place.

## System search

- **The search of a simulator that has just started may not answer for
  minutes.** In three rounds on GitHub's machines (iOS 26.5, December 2026) the first
  `CSSearchQuery` was answered after 182, 695 and 755 seconds, and until then
  the search page showed nothing either, not even items the test runner had
  written itself. Once the service answered, items were found whichever way
  they had been written: in the default or a named index, with or without a
  protection class or a batch. So a task that is missing there says nothing about the app
  unless an item from elsewhere is found.
  `SystemSearchTests.requireAnsweringSystemSearch` looks for one first and
  skips the test without it.
- **A deletion can take minutes, and the system may carry it out after a later
  write.** `SpotlightIndexer` therefore writes a whole domain to another group
  than the last one and then deletes the other groups, and nothing waits for
  that deletion except an erase, which must not leave titles behind.

## MCP host

- **Never decode JSON into `MCP.Value` with `JSONDecoder`; decode
  `LiteralValue`.** `MCP.Value`'s decoder turns a string whose whole value is
  a data URL (`data:,hello`) into `.data`, which encodes back as a base64 data
  URL, so a task titled that way changes on its way through. `LiteralValue`
  (in `MCPWire.swift`) decodes the same kinds in the same order and keeps
  strings as written; the protocol layer, the idempotency replay and the
  backup comparison use it. Building a `Value` in code is safe.
- **Each client picks its own protocol.** Claude Code 2.1.331 probes with
  `server/discover` and then speaks MCP 2026-07-28 to Lorvex for every
  request; Codex 0.170.0 sends `initialize` (2025-06-18) with object-valued
  experimental capabilities, which the SDK's `Client.Capabilities` cannot
  decode, so `MCPServer` never decodes them. A change to `MCPServer` is
  checked against both: `MCPServerProtocolTests`, and
  `script/mcp_stdio_smoke.py`, which speaks 2026-07-28 over Unix sockets (as
  Claude Code and Claude Desktop connect) and `initialize` over pipes (as
  Codex connects). The record of the real clients' runs is in
  `../../../../docs/decisions/mcp-protocol-layer.md`.
- **A client's connection check is not proof that its chats can connect.**
  Codex's tool catalog listed Lorvex's tools while its chats failed this
  handshake, so the check evidently did not declare what a chat declares. The
  setup prompt (`MCPClientSetup`) ends by calling `get_overview` from inside
  the chat for this reason.

## Data and time

- **Foundation's `Calendar.RecurrenceRule` and a task's rule disagree in two
  places.** Foundation decides which days of an every-other-week rule share a
  week from its calendar's `firstWeekday`; a task rule uses `WKST`, Monday
  when absent. Foundation's default `matchingPolicy` moves a day that does not
  exist (the 31st in a 30-day month, 29 February) to the next day; a task rule
  skips it. A conversion carries the week start and enumerates with
  `.strict`, as `SiriTaskMapping` does. Its end-of-day arithmetic uses the
  calendar, since a day is 23 or 25 hours long when the clocks change.
- Stored and wire day keys never use the user's calendar.
  `LorvexDateFormatters.ymd`, `ymdUTC`, and `hourMinute` pin the Gregorian
  calendar and `en_US_POSIX`; hand-built date keys use a Gregorian calendar.
  Display follows the locale's calendar (`displayCalendar(timeZone:)`).
- Task due facts use the product day. Today, the menu bar, and widgets use
  `LorvexTaskSections.isOverdue`; rows pass `lorvexProductTimeZone` into their
  date helpers. A task editor's date picker may bridge a day into device time,
  but Add Time reads the planner's clock (`LorvexTaskFieldChoices.newTime`),
  not the clock of the device displaying that day.
- Calendar grid dates are device-calendar coordinates for civil day labels,
  not instants in the product zone. Keep that geometry separate from
  `LorvexProductDayClock`: the loaded logical day owns Today highlights and
  overdue markers, and its zone supplies wall minutes for the now line and
  initial scroll. Include the clock value in cached mobile page inputs so a
  zone change with unchanged events still redraws. Minute ticks stay inside
  the line/dot overlays and must not move a user's scroll position.
- **A test over the seeded store never takes the day or the clock from the
  device.** `makeSeededInMemoryCore()` keeps `America/Los_Angeles` as its
  time zone, and the machine running the suite may be in any other zone and
  on another date; hosted CI runs in UTC. Take today from
  `seedToday(addingDays:)` or the core's `logicalDay`. Build what a form's
  control hands back with `seedInstant(on:hour:minute:)` or the draft's own
  calendar, and what a grid drop hands back with `gridDate(on:hour:minute:)`.
  An empty store (`SwiftLorvexCoreService.inMemory()`) counts days in the
  device's zone, so the device's today is right there; an event given an
  explicit zone still shows on that store's own days, so set the store's
  `timezone` preference when a test counts occurrences by day.
- **A task's day field takes the UTC midnight of its day.** `dueDate`,
  `plannedDate`, and `availableFrom` are `Date` values that name a calendar
  day: build them with `LorvexDateFormatters.ymdUTC` or
  `PlannedDayBridge.storageDate(forLogicalDay:)`. A midnight or noon built in
  the device's calendar names the day before on every machine east of UTC,
  and reads correctly on one west of it, where this repository is developed.
- **Check date code under other zones.** `TZ=<zone> script/verify_swift.sh`
  runs the suite as a machine in that zone. `Asia/Shanghai` covers east of
  UTC, `Pacific/Kiritimati` puts the device a day ahead of the seeded store
  for most of the day, and `Pacific/Honolulu` a day behind in the first two
  hours after midnight in Los Angeles. `Asia/Kolkata` and `US/Pacific` are
  names a device reports that Apple's canonical list leaves out.
- **`TimeZone.current.identifier` is not always a canonical identifier.**
  `TimeZone.knownTimeZoneIdentifiers` keeps `Asia/Calcutta` and has no
  `Asia/Kolkata`, and a device has been seen reporting `US/Pacific` for
  Los Angeles. The synced `timezone` preference stores canonical identifiers
  only, so pass a name through `Timezone.normalizeProductTimezoneName`, which
  turns another name of a canonical zone into that zone's identifier
  (`TimezoneAliases`) and refuses abbreviations and fixed offsets. Read the
  device's zone as `WorkflowTimezone.deviceTimezoneName` in the core and
  `LorvexTimeZoneChoice.deviceIdentifier` in the apps, and never compare the
  system's identifier with a stored one as strings. Sync apply keeps the
  strict rule (`Timezone.canonicalProductTimezoneName`): a peer writes
  canonical identifiers only, and rewriting its value would leave two devices
  holding different bytes under one version. When there is no shared zone,
  a fixed system offset such as `Etc/GMT+12` anchors the local day. Implicit
  setup leaves the preference unset in that case. Run `DeviceTimezoneSetupTests`
  with `TZ=Etc/GMT+12` and `TZ=GMT+0530` to check the host, task and widget paths.
- A time-zone picker closes only after the saved zone reaches the Today
  snapshot. The Mac's ordinary `refresh()` returns early when coalesced;
  `setLogicalTimeZone` uses `refreshAndWaitForLatest()` so the picker cannot
  report completion while an old-zone read is still in flight.
- EventKit's timed, zoned endpoints are instants. Formatting them to `HH:mm`
  loses the repeated-hour reading before the timeline can project it. Keep
  `occurrence_instants` through mapping, series assembly, ingest redaction and
  cache upserts. Exact provider timing normalizes to validated UTC fields;
  the item's timezone still identifies its original calendar. Never convert a
  recurring rule's source anchor to UTC or infer uncached provider occurrences
  from its rule. Window reconciliation must retain observations from other
  weeks, remove missing in-window observations, and keep the source event id.
  Pass the captured fetch instant window through the provider protocol: a zone
  change while EventKit is reading must not change the range being reconciled.
- EventKit reports an all-day event's end as 23:59:59 on its last day; set
  `isAllDay` before the dates. `CalendarTimelineEvent.occurs(on:)` is the only
  day-membership rule: an event ending exactly at midnight belongs to the
  previous day.
- `deferTask(reason:)` accepts only `not_today`, `blocked`, `low_energy`,
  `needs_breakdown`, and `needs_info`.
- SQLite `DROP COLUMN` on a table's last column scans back to the nearest comma
  even inside an SQL comment; rebuild the table instead.
- The `LorvexMCPHost` helper processes that MCP clients keep alive survive app
  updates, so schema and SQL-function changes must work with an older helper on
  the same database. Register SQL functions on connections, never inside a
  schema object an older helper would have to evaluate.
- A query that joins a table to a long `IN (?, ?, …)` list can have SQLite
  drive from the wrong table and probe once per listed id: the blocked-task
  lookup took 440 ms for 3,000 listed tasks that had no dependencies at all.
  Put the long list on the table it filters and test the other table with
  `EXISTS`, then read `EXPLAIN QUERY PLAN` on a store with thousands of rows
  (`BlockedTaskIDsScaleTests`). Do not parse thousands of day keys with a
  `DateFormatter` either: `LorvexDateFormatters.utcMidnight(ofDayKey:)` is the
  direct parse.
- A debug build reads about seven times slower than a release build in the
  database layer (unoptimized GRDB row decoding), so profile and report
  latency from a release build of the core, not from the test run.
- **The Thread Performance Checker's report on `Pool.get` at launch is not a
  wait.** It says that a user-initiated read waits for a utility thread. Timed
  in the simulator (2026-12-22), the app has at most five reads open while it
  launches, below the pool's limit, and the longest waits, a few milliseconds,
  are new connections opening. The checker also reports a semaphore that was
  used up earlier and is free again. Time the read before acting on a report.

## Data-flow facts

- **Every local write comes back as a second pass over what it changed.** The
  app process sets `DatabaseChangeSignal.postsInProcessOnWrite` at launch, so
  each committed core write posts one coalesced (50 ms) notification without an
  origin. It names the tables the writes changed (`ChangedTables`), and
  `AppStore` and `MobileStore` read again the surfaces that show them
  (`LocalChangeScope`), or every surface when a table can reach any of them, a
  table is unknown, or another process wrote. That pass also republishes the
  reminders, the widget and the badge, so an action in a store that hears its
  own writes does not. The pass is part of the convergence design in
  `docs/architecture/MULTI_STORE_COHERENCE.md`; do not remove it. A new table
  needs an entry in `LocalChangeScope`: its test reads the schema. Unit tests
  run with the flag off.
- **A Today snapshot returned by a write carries the sequence from before the
  write.** The write funnel runs the operation, which reads the snapshot it
  returns, and then advances `local_change_seq` in the same transaction
  (`runWriteAttempt`). The refresh that follows reads the same day with the
  next sequence. On the Mac, `AppStoreTodayStorage.adopt(_:)` does not adopt a
  snapshot that differs from the one it holds only in `localChangeSequence`:
  adopting it redraws every view that reads Today after each write anywhere in
  the database, and a second time after a change to the day itself. So
  `AppStore.today.localChangeSequence` is the sequence of the snapshot that
  last changed what Today shows; read the database's current sequence from
  the core.
- **A view that reads one field of a stored snapshot is redrawn for every
  change to the snapshot.** Observation is per stored property, not per field
  of the value in it. What many views read, and what changes more rarely than
  the rest of its snapshot, is stored apart: the product day and time zone
  (`AppStoreTodayStorage.logicalDay` and `timezone`, read at every scene root
  and by every Today row), and what a task row shows of its list
  (`AppStoreListsStorage.taskRowLists`, while the catalogs' counts change with
  every task). Put `let _ = Self._printChanges()` in a view's body to see what
  redraws it, and count the lines for one change before and after.
- **A process can outlive the schema it opened.** The ladder is checked at
  open, and the MCP helper stays open across an app update, so every write
  transaction re-reads the ladder (`assertSchemaIsNotNewerThanThisBuild` in the
  cutover guard) and refuses with `SchemaDowngrade` once a newer build has
  migrated the database. A new write funnel goes through
  `assertCommittingDatabaseIdentity`, which makes both checks.
- **A quarantine can resume after a process exits.** The open path records a
  local marker before moving the unreadable database. An opener that finds the
  archived file completes any outstanding WAL/SHM moves before opening a
  replacement, under the exclusive cutover lock for managed storage. The
  notice still points to the original archive if the replacement was half
  created. The marker is removed after the notice commits to `device_state`.
  The stores check for it after refresh and acknowledge the exact notice that
  was displayed.
- **The Mac inspector edits a draft against its baseline.** The draft
  (`taskDetail*` in `AppStoreTaskDetailStorage`) is compared only with
  `taskDetailDraftSource`, the record it was filled from, never with the live
  task. A save writes only fields that differ from the baseline
  (`taskDetailUpdateDraft(id:)`, `TaskDetailEditedFields`). Every
  selected-task mutation ends in `afterSelectedTaskMutation()` or
  `finishBatchMutation(on:)`; read dirtiness before the record changes. iOS
  edits use a sheet whose `MobileTaskEditDraft` patches against its opening
  baseline. The list, habit, and event edit sheets do the same: the function
  that fills a draft records a baseline, and Save sends nil or `.unset` for
  every field that still equals it. Compare with the baseline, never with the
  live record, which a refresh may have replaced while the sheet was open.
- **A reorder writes the rows that have to move.** A list or a habit syncs as
  one record, so a rewritten row replaces whatever another device changed in
  it. `ReorderPositions.assign` keeps every position it can and places a moved
  row between its neighbors; positions are spaced, not dense, and a row created
  in a hand-ordered set goes after the last (`positionForNewRow`).
- **The store saves a draft the selection leaves.** The draft autosaves only
  after typing pauses, and a change of `selectedTaskID` replaces it at once:
  cleared for nil, refilled by whoever opens the next task. A view's `onChange`
  runs after that, and a view that left the screen runs nothing, so the
  `selectedTaskID` observer hands unsaved edits to
  `saveTaskDraftLeftBehind(for:)` before anything replaces them. Code that
  refills the draft of the task still selected (`syncSelectedTaskDraft(force:
  true)`) checks dirtiness first with `taskDetailReloadSnapshot()` and
  `dirtyTaskIDToPreserve(after:)`; never unbind the draft
  (`taskDetailDraftTaskID = nil`) and refill it without that check. In a test,
  drive the path the UI takes (`selectTaskFromList`, `dismissOpenInspector`),
  then `await store.waitForLeftBehindDraftWrites()`.
- **A Mac field that saves on blur reports its text to the store.** ⌘Q asks
  `applicationShouldTerminate` before any field loses focus, and Quit can only
  write what the store holds, so view `@State` typed into a commit-on-blur field
  is lost. The habit inspector's name and encouragement report each keystroke
  (`noteHabitFieldDraft`) and save through `commitHabitField`, whose writes Quit
  waits for (`flushHabitFieldDraftForTermination`); a new field of that kind
  joins `hasPendingAutosaveDraftForTermination` the same way.
- **Review pages follow the logical day.** State that holds "the day this page
  shows" either follows the logical day or names a deliberate past day, and
  state that follows today flushes dirty drafts before the day moves
  (`carryReviewToNewLogicalDay(from:to:)` on iPhone,
  `flushDailyReviewDraftBeforeLogicalDayChange(to:)` on the Mac). In tests,
  roll the day by switching the product `timezone` preference between
  `Pacific/Pago_Pago` and `Pacific/Kiritimati` and refreshing.
- **MCP clock fields need their own timezone, not the event's stored zone.**
  The internal model retains the source `timezone`; the wire adapter uses the
  projection zone for displayed clocks and exposes provenance in `time_context`.
  UTC endpoints only accompany selected clock fields, never date/title-only
  projections. Canonical `sourceTiming` retains intended civil values through a
  recurrence gap; reverse-projecting a snapped instant loses that intent.
  Whole-series writes need a stored master, not a later occurrence's date.
  Provider links must reuse the shared exact-instant decoder and privacy gate.
  Timeline sorting precomputes all temporal keys: mixing an instant comparator
  with a civil-clock fallback can create a cycle during a repeated hour.
- **Calendar timeline clocks are projected, mutation results are stored clocks.**
  `CalendarTimelineEvent.timezone` is the event's source zone; `projection`
  carries the display zone and exact instants, including which repeated DST
  hour an event occupies. Forms use `CalendarEventTiming` in that display frame
  and `sourceFields(for:)` for editor writes: `storing(for:)` alone loses an
  unchanged recurrence's spring-gap clock after it was snapped for display.
  Scoped dates and day spans compare in the
  source frame, preserving the series anchor. A grid's `Date` coordinates are
  civil labels and must be interpreted in the display zone before conversion.
  Never insert a raw create/update result into a projected timeline, even as
  a fallback after a failed read or when the event is outside the window.
  Reload the last requested window under its supersede token, including a
  page turn still in flight; events and tasks commit together. Keep inclusive
  day keys rather than reconstructing a single-day range as a two-day one.
  Date/time controls use
  the draft calendar's zone, which stays pinned while the editor is open.
  Repeat controls instead use the draft's `recurrenceTiming`: timed edits
  keep the source zone in the edit baseline, new drafts use their pinned zone,
  and all-day/floating values stay civil. A new event's draft, from the
  toolbar or the grid, has no edit baseline.
  Repeat summaries convert a projected instant back to its source day before
  inferring an implicit weekday. Pass that day as UTC midnight to the shared
  recurrence formatter; a device-midnight anchor can shift the weekday again.
  Name a differing source zone beside the summary rather than presenting a
  source Monday next to a displayed Tuesday without explanation.
  Shared/copied events carry both that note and the display clock's zone, plus
  the year. Use projected instants for offsets; never borrow today's offset
  or invent a device zone for a floating/all-day event. Across an offset change,
  format both endpoints separately: `DateIntervalFormatter` can collapse the
  two readings of 01:30 even with an offset in its template. Endpoint dates,
  not occupied grid days, decide whether a shared midnight end names a new day.
  Do not run projected flat fields through source timing validation: 01:45
  GMT-4 to 01:15 GMT-5 is a valid half-hour. `CalendarTimelineItem.timing`
  stays in the source frame; its flat accessors read the separate projection.
  Use `CalendarWallClockSegment` for day-clipped occupancy and grid pieces,
  retaining the preceding offset at a transition's exclusive end. A planner
  unions those pieces on its civil clock; labels and elapsed durations keep
  the actual instants. Never feed a split piece into whole-event drag/resize.
  Chronological agenda order and past-state checks also need the instants:
  comparing repeated-hour minute numbers alone can hide a meeting too soon.
  Picker no-ops must retain both instants, and minute edits in the repeated
  hour keep the endpoint's existing offset when it remains valid. Try both
  readings before treating an earlier clock as tomorrow. A start move of a
  positive event with nonpositive wall duration keeps elapsed duration; the
  ordinary wall-duration move rule would otherwise make that event invalid.
  A missing end remains missing: `CalendarEventTiming.end` is only a proposed
  picker value while `hasEndTime` is false. Do not persist that proposal during
  a detail edit or grid move; an explicit resize may create an end, and undo
  must clear it again. Scoped editor patches compare the draft baseline so
  untouched clocks and concurrently edited metadata survive a save.
- **A recurrence's frequency is not its whole pattern.** Month-end, multiple
  month days, ordinal weekdays, month filters, positions, and week starts must
  survive display and interval-only edits. The calendar picker presents these
  as Custom, hiding basic controls that cannot represent them. An explicit
  switch from Custom to Monthly replaces even an already-monthly pattern;
  rebinding its existing frequency does not. Calendar decoding requires known
  fields so an unrecognized modifier cannot disappear during an interval edit.
  Summaries name every supported date filter, keep Gregorian month semantics,
  and range-check signed ordinals before negation (including `Int.min`).
- **Habit day scope.** `LorvexHabitSchedule.isListed(on:)` is what is still
  open that day (Today, menu bar, widgets, watch); `isReviewed(on:)` is what
  counted that day (day reviews and `DayReview.habitSummarySQL`).
  `LorvexHabit.periodMetDays` is valid only for the day passed to
  `loadHabits(date:)`. Management pages, Siri entities, and MCP list every
  habit.
- **Habit skips are an entity.** Skip Today is an excused day stored as the
  synced composite edge `habit_skip` (table `habit_skips`), because fields of
  `habit` cannot evolve and `habit_completions` requires `value > 0`. A
  check-in on a skipped day wins.
- **Repeating tasks.** A generated occurrence carries
  `recurrence_instance_key = "<group id>:<occurrence date>"`, enforced by a
  schema CHECK and a unique index. The recurrence engine
  (`core/Sources/LorvexStore/CalendarRecurrence*.swift`) is checked against
  python-dateutil; it deliberately clamps an implicit day of month, and a
  YEARLY rule with BYMONTHDAY but no BYMONTH repeats only in the start month.
- **Search folds at query time.** FTS5 with `remove_diacritics 2` misses
  letters such as ł, đ, ß, æ, ı, ё, Greek tonos, and Arabic variants, and treats
  Thai, Lao, Burmese, and Khmer runs as one token. The SQL function
  `lorvex_fold` (`core/Sources/LorvexDomain/SearchFold.swift`) is registered on
  every connection and used only at query time.
  `TaskRepo.Search.searchTasksWithFallback` tries, in order: trigram or LIKE
  for unspaced scripts, LIKE for queries without letters or digits, FTS5, the
  folded scan when FTS5 found nothing, and a LIKE retry for a short trailing
  token.
- **Capture always parses.** Every capture surface goes through
  `AppStore.captureLine(_:)` or `createInlineTask(.inbox)` on the Mac and
  `captureTaskDraft` on iOS, never `core.createTask(title:)` with raw text. The
  "Capture Lorvex Task" App Intent and watch dictation stay unparsed on
  purpose. The first parse compiles every language's patterns (0.1 to 0.4 s),
  so both stores call `LorvexCaptureParser.warmUp()` in the background.
- **Intents take native values.** Date and time parameters are native values
  converted by `IntentDateText`; no intent takes a raw id.
  `LorvexIntentHandoffStore` holds one pending request, consumed by
  `MobileStore.applyPendingIntentHandoff()`.
- **MCP responses are fenced by key name.** A new user-text field needs a
  marker in `storedMarkers` of `MCPResponseFencingSweepTests`; a new tool needs
  a `readCalls` entry or a successful call in the sweep's dataset.
- **An MCP result reaches the model through one of two fields.** Some clients
  hand the model only `structuredContent`, others only the text in `content`.
  `ToolRegistry.delivering(_:for:)` is the one exit that fills both: it puts
  the note about undeclared arguments in the payload's `warnings` and ends
  `content` with the payload as JSON. Anything the model must read goes in
  the structured payload, never in a text block alone.
- **The watch is a replica.** The phone sends the watch replica through
  `updateApplicationContext` plus a pull message; a change to the wire format
  needs `WatchReplicaRoundTripTests`, because watch captures bypass the wire.
