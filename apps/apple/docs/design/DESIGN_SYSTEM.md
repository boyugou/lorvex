# Lorvex Apple — Design System

The visual contract every Apple surface composes from: one semantic color
system, one surface ladder, one type scale per platform, and a small set of
shared components. `script/verify_design_tokens.py` enforces the rules below
on every gate, so a view either uses a token or names a documented exception.

The product premise shapes the language: the assistant does the organizing, the
human captures, orients, executes, and reflects. Screens therefore stay calm
(few elements, generous spacing) but never bare (every element is a crafted
component, not a default control). Native first: system materials, SF
typography, system controls and gestures, then a considered layer of color,
tiles, cards, and motion on top.

### Checking a design

For changed components, check the current Apple Human Interface Guidelines
and the SDK available on our oldest supported OS. Apple's pages offer a
Markdown link, for example [Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables.md)
and [Color](https://developer.apple.com/design/human-interface-guidelines/color.md).
Prefer semantic colors over copied RGB values. Verify the actual interaction
and compare rendered extremes such as longer translations and large text.

### Consulting a returned task while writing

December 30, 2026. A modal editor obscures the very words a person
may need for their next question. Give a returned task a short excerpt
from each available source below the draft. Let each open separately,
with the actions still within reach. Keep the earlier request apart
from assistant notes, which can predate the return. Neither pre-fills
the next instruction. Use the same reviewed snapshot at commit.

On a phone, try both actions in one row without decorative symbols
before stacking. Keep full labels and distinct targets at large sizes.
Check the returned task, German and accessibility sizes in
`StartedTaskChecklistTests` and both Mac appearances in `followUpSheet`.
See [Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets.md)
and [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons.md).

### What is current on Today

An assistant can write a plan before the day starts. Keep the note in its
own voice, identify its source and show its saved time in the workspace
zone. Include the date if the note came from another day. Let a person
fold the note independently of suggestions. A different note must open
again. Without a note, no briefing controls should occupy the header.

The work that can start now has a different source, the current schedule.
On Mac, a routine can lead the rest of the list only in its two-hour
window and with steps for that day. Keep the last check-in within reach
for undo. A folded morning routine belongs below afternoon work.

Checked December 30, 2026 against [Disclosure controls](https://developer.apple.com/design/human-interface-guidelines/disclosure-controls.md)
and [Generative AI](https://developer.apple.com/design/human-interface-guidelines/generative-ai.md).
Use `TodayScheduleButtonTests` to check that folding leaves the next
suggestion openable on a phone.

### Reading a day without the side rail

December 30, 2026. In a narrow Mac window, scan one column to compare
the end of a task with the next meeting. Reserve the same width for
the current time. Put the start above the quieter end, with the task
or event name alongside. Keep the marker for completing work, the flag
for a deadline and the second text line for context. A point event
gets one time. Preserve “Until” and UTC offsets when a plain pair would
give a misleading interval. Search results keep their inline time.

Checked [Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables.md)
and [Typography](https://developer.apple.com/design/human-interface-guidelines/typography.md).
Compare the same scheduled day in Chinese and English at 1024 pt, and
use the overnight sample in `ZZScratchRenderTests` for boundary cases.

### Opening a task note where you tap

December 24, 2026. On iPhone and iPad, tapping an earlier line in a
saved note used to put the caret at the end. Keep the reading width,
type size and text origin when editing begins. Let the native text view
find the insertion point once, before the keyboard follows the caret.
A second tap, typing or a keyboard change must leave selection to the
editor. Keep web links active when reading and the VoiceOver Edit action
available without a touch location. One Notes heading names the section.

Checked [Text views](https://developer.apple.com/design/human-interface-guidelines/text-views.md)
and [Entering data](https://developer.apple.com/design/human-interface-guidelines/entering-data.md).

### Reading checklist progress without leaving a list

December 24, 2026. A task can have every step checked and still need a
decision. Keep the completion circle for the task itself. Use a small
checklist symbol and a quiet fraction after the deadline, ahead of tags.
On Today, let the next step carry the count while the person works on it.
At accessibility sizes the count goes below the step so its text can wrap.
After the last step, move the count back to the row and leave Undo available.

Checked [Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables.md)
and [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility.md).
Compared Today and a narrow Mac list with the inspector open, and checked
that returning from the editor updates the search result on iPhone.

### Reading an iPad page from its top edge

- December 24, 2026. From the first accessibility audit on iPad (18 screens,
  portrait). Today opened with 80 points of nothing under the bar: an empty
  text kept the title away, and an iPad gives anything in the bar's center a
  row of its own. Remove the title there instead.
- A pinned header takes its ground only when rows are under it. The
  Schedule label carried its material at rest and drew an edge across the
  morning wash. The two panes of a split share one ground, so the bar shows
  no white line between them.
- Space kept for a hidden control belongs inside a row. The calendar's
  hidden Today button left a hole at the trailing edge; it stands before the
  mode picker now.
- Fade the marks of a day in another month and keep its words at
  `Palette.quietText`. A line at 55 percent left its time at 1.8:1. The time
  on an event's own fill uses `Palette.taskMetadata`.

Checked [Layout](https://developer.apple.com/design/human-interface-guidelines/layout.md)
and [Color](https://developer.apple.com/design/human-interface-guidelines/color.md).

### Pasting into Capture on iPhone and iPad

Show the choice only when the input has at least two nonblank lines.
Keep the insertion point in the original text. Changing the choice updates
the task count and the scope of Notes without rewriting either field.
Show a short excerpt of the lines that become notes so the user can check
where the title ends. Let the choices stack when they cannot fit side by side.
See Apple's [Segmented controls](https://developer.apple.com/design/human-interface-guidelines/segmented-controls.md)
and [Text views](https://developer.apple.com/design/human-interface-guidelines/text-views.md)
guidance (checked December 24, 2026).

### Checking in from a day review

On iPhone and iPad the journal date can scroll away. Repeat a past date at
the habits, keep the checked count beside the heading, and include the date
when reading an individual habit aloud. Give large accessibility text one
full-width row per habit so its name can wrap. Verify the same habit on
adjacent dates, including a read-only visit from Week and a return to Today.
Only a day open for editing accepts a check-in. See Apple's
[Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility.md)
and [Typography](https://developer.apple.com/design/human-interface-guidelines/typography.md)
guidance (checked December 24, 2026).

### Reading the schedule and weekly journal

December 24, 2026. On iPad the next meeting looked finished. In the iPhone
schedule and iPad pane, keep an upcoming meeting as readable as a task.
Let its calendar bar distinguish it from a checkbox. Emphasize the meeting
that Today identifies as current and give it the same spoken state. A
passed event can recede without losing its time.

In the iPhone and iPad preview, give each task a disclosure arrow and
make the whole row open it. The assistant's reply should be readable
without giving up the draft. Put a proposed time below the task title,
separate from the editable, saved time. Omit it when both times agree
or a subsequent edit makes the proposal inapplicable.

Keep the journal date and ratings together where they fit. Move the ratings
below a long date, then stack them individually if needed. Keep the user's
writing below this heading. Use the same secondary text color for small
readings on the weekly chart, journal captions, schedule and memory notes.

Checked [Typography](https://developer.apple.com/design/human-interface-guidelines/typography.md)
and [Color](https://developer.apple.com/design/human-interface-guidelines/color.md).

### Searching beyond a matching task

A search for “book” in open tasks finds the venue and misses the finished
dentist appointment. December 24, 2026. Keep the wider search beside the
scope and count when there are matches. Keep it in the empty state when
there are none. Carry over the words only on an explicit request. Leave
selection and filter controls in place while either is active. The mobile
action wraps below a long list name. On Mac the label yields first and
the button keeps its tooltip and spoken name.

Checked [Search fields](https://developer.apple.com/design/human-interface-guidelines/search-fields.md)
and [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons.md).

### Reading adjacent dates across a month boundary

December 30, 2026. On a two-day iPad page, “December 2026” above “31”
and “1” left the second month implicit. Name both months in the date
button, including its abbreviated form. Give each wide column a single
weekday and date line aligned with its appointments. Shorten the weekday
first when space runs out. Retain the full spoken date, week strip for
jumping, and day-by-day paging. The seven-day comparison keeps its
narrow, tappable date columns.

Check December 31 through January 1 and a same-month page. See
[Layout](https://developer.apple.com/design/human-interface-guidelines/layout.md)
and MobileCalendarAgendaTests.

### Keeping a date when switching calendar views

- December 24, 2026. Selecting October 12, 2031 in Month and switching
  to Day opened June 2027. The old pager had stopped at 180 days. Use
  the same ten-year reach on either side of today in all three modes.
  Keep the rendered window small even when the destination is years away.
- A date title always opens the system picker. Keep month folding separate
  at the trailing edge, like the week layout switch. Let people check the
  full date before leaving the grid. The chosen weekday, its marker, and
  the date used for New Event must agree. Check CalendarWeekTests for
  cancellation, year boundaries, text sizes and the complete round trip.

Checked [Pickers](https://developer.apple.com/design/human-interface-guidelines/pickers.md)
and [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons.md).

### Estimating work separately from booking time

- December 24, 2026. On Mac and iPhone, the two-hour ring looked full
  for every longer estimate. The steps could take 45 minutes to 30 or
  60 but never to 25. Make the number editable and keep the presets in
  reading order. Compare a task with a 45-minute block before and after
  entering 25 in TaskPlanningTests. Show the reservation independently
  and name the estimate in a row when the times differ. Read the same
  distinction aloud. Keep **When** in charge of the reservation.

Checked [Steppers](https://developer.apple.com/design/human-interface-guidelines/steppers.md)
and [Text fields](https://developer.apple.com/design/human-interface-guidelines/text-fields.md).

### Showing the scope of an erase

- December 24, 2026. Both recordings of the local erase in run 51569549739
  showed a spinner over the final letters of the action. In Settings, use
  the leading icon column for progress and let the status wrap. Name the
  destination throughout the wait. On-device and iCloud erasure have
  different consequences. See [Progress indicators](https://developer.apple.com/design/human-interface-guidelines/progress-indicators.md).

### Reading an appointment already underway

- December 24, 2026. Open the Mac Week tour with stress data at 1200 × 800.
  The morning flight used to be an empty rectangle when its start scrolled
  out of view. Keep the label and any completion circle together at the
  top of the visible interval. Stop at the end of the block. The block,
  its grips and the underlying times stay on the grid.
  See [Scroll views](https://developer.apple.com/design/human-interface-guidelines/scroll-views.md).

### Finding assistant replies

- A reply belongs to an existing task. A suggestion asks for a new
  decision. Use a speech bubble for the cross-list reply entry and keep
  the sparkle on suggestions. Leave the row marker and task order alone.
- On Mac the All Tasks header has room for the entry. Repeating the task
  title below Quick Add pushed the same task down the list. On iPhone the
  toolbar hid the label, leaving an ambiguous icon. Use the title in the
  Tasks overview, where the lists below do not show task titles.
- One reply opens its task. Several offer a choice by task and list.
  Show no entry when there is nothing to read. Keep the result in the task
  since Assistant Context may predate the latest handoff.

### Reading assistant context on Mac

- December 24, 2026. The only action beside the assistant’s text in
  `tasks-inspector-assistant` was Clear. Put Copy there, with room for
  the confirmation to keep the title still. Group Clear Context with
  the assistant commands in More. A return can leave earlier context
  unchanged, so label the person’s original request separately and
  preserve the read state when copying or clearing text.
  See [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons.md)
  and [Menus](https://developer.apple.com/design/human-interface-guidelines/menus.md).

### Reading a counted daily habit

- December 24, 2026. On the Mac a day with one of two check-ins looked
  untouched. Share the weekly fraction on the board. In narrow cards the
  weekday is the only date label, so keep it and vary the length of the
  line below. Leave a visible gap until the goal is met. Hover and VoiceOver
  provide the exact count. See “Partial days” in HabitMomentumCardLayoutTests.
  Checked [Charts](https://developer.apple.com/design/human-interface-guidelines/charts.md).

### Reading a weekly habit at a glance

- December 24, 2026. In the Mac Habits board a week with two days toward
  three looked empty. Keep the check for a met goal, show the fraction for
  a partial week and leave zero quiet. Compare the Swim laps row in
  `habits-history` with stress data. The compact card uses the same count.
- The iPhone and iPad showed eight unlabeled capsules. Use the same Monday
  headings as the Mac, a ring around the current period and a spoken date
  range with the count. Let the widest localized label decide how many
  columns fit. At accessibility sizes read the periods as individual lines.
  See “Weekly history” and “Monthly history at large type” in HabitDayTests.

Checked [Charts](https://developer.apple.com/design/human-interface-guidelines/charts.md)
and [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility.md).

### Choosing a task reminder on iPhone and iPad

- December 24, 2026. In the task detail, Other Time repeated the morning
  preset and a small plus saved the adjacent value. Give that row a chevron
  and put Add with the calendar and clock. Compare the “Reminder choices”
  and “Custom reminder” attachments in StartedTaskChecklistTests.
- December 24, 2026. The first pass tinted every name like a link. Keep the
  icons accented and let a long time wrap under its name. A denied permission
  leaves saved times intact. Put the device notice and Settings link with
  those times (the “Saved reminders” attachment on a fresh simulator).

Checked [Pickers](https://developer.apple.com/design/human-interface-guidelines/pickers.md),
[Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets.md)
and [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons.md).

### Adjusting a suggestion before accepting

Show the proposed day and clock range together. Keep the deadline, the first
occurrence of a series and any absolute reminders independent. On Mac the two
clock fields fit on one line. On a phone or tablet show the range first, then
expand it in place for Start and End. Adding a time opens those fields directly.
Moving Start keeps the duration. Clearing the day also clears the clock range
and leaves the day picker available. Only accepting creates a task.

Checked December 15, 2026 against Apple's [Pickers](https://developer.apple.com/design/human-interface-guidelines/pickers.md)
and [Disclosure controls](https://developer.apple.com/design/human-interface-guidelines/disclosure-controls.md).

### Reviewing suggestions on iPhone and iPad

- Keep the proposed title and the assistant's reason together. Let the
  reason wrap fully. Use ordinary task labels, date editors and list
  destinations. Keep the decision below its consequences. Show a series
  with its first date and a changed deadline with the old date.
- One sheet owns the current revision and any unsaved edits. In a narrow
  window, the toolbar menu changes suggestions. In a wide window, keep
  the collection beside the editor. Return both panes to system margins
  before allocating their widths. Inheriting the presenting screen's
  reading margins can leave a narrow pane only one character wide.
- At accessibility sizes, use one column and stack the actions. Keep a
  comparison or a new revision available until the person decides.

Checked December 12, 2026 against Apple's [Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets),
[Split views](https://developer.apple.com/design/human-interface-guidelines/split-views)
and [Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables).

### Mac workspace controls

- A time scale is one choice. Calendar and Review share a single focus
  stop, directional arrow keys and a segmented accessibility representation.
  Reserve the emphasized text width for each option even when it is idle.
  A menu such as View Options keeps its title and disclosure indicator.
- Start is the primary verb on an available task. Defer and More stay
  quieter. Keep unavailable actions out of the primary style. Let long
  translations use another line before they crowd out the menu.
- An empty writing area has a quiet edge. A focused field takes the accent
  edge without changing its inset. A plus marks new entries, a checkbox
  marks saved steps, and Return appears for a usable draft. Preserve native
  editing, command focus, and the insertion point across these states.

December 12, 2026. The first comparison put Calendar, Review and View
Options side by side. The same choice looked different across workspaces,
and saved steps looked like additional inputs. The second pass compared
the idle and typing states in both appearances, measured mode widths
and exercised the 300 pt inspector with longer labels. Keep the whole
window in the check as well as the isolated controls. The surrounding
material changes the perceived contrast.

Checked Apple's [Segmented controls](https://developer.apple.com/design/human-interface-guidelines/segmented-controls.md),
[Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars.md),
[Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons.md)
and [Text fields](https://developer.apple.com/design/human-interface-guidelines/text-fields.md)
on December 12, 2026.

### Comparing a suggested task with saved work

- December 12, 2026, first pass. A one-off task and a weekly suggestion
  could look identical on their first day. The first render put actions
  above the comparison on complex drafts and below on simple drafts.
- Second pass. Group the decision below the saved task in both cases.
  State when the existing task does not repeat, and show its time block
  when available. Keep ordinary suggestions compact. The inline comparison
  has no modal alert or overwrite action. Preserve review for reminders,
  repetitions and other details.

Checked Apple's [Feedback](https://developer.apple.com/design/human-interface-guidelines/feedback.md)
and [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons.md)
guidance on December 12, 2026.

### Mac assistant connections

- December 12, 2026, first pass. The picker in Advanced changed the
  setup prompt without affecting any running connection. It could look
  like an active permission switch.
- Second pass. Offer a single prompt. Explain the ability to read,
  change and delete data next to Copy. Leave tool approvals in the
  client. Keep recent activity per assistant above manual setup.

### Editing a suggestion as it changes

- December 12, 2026, first pass. A removed checklist entry showed up
  as a removed checklist, even when the new suggestion had already
  replaced the item. A person could think a new step would disappear.
- Second pass. Show only changes that still apply to the current draft.
  Name the individual steps that would disappear. Keep the revised
  context above the choice and lead both paths back to the editor.
  Ask before discarding pending edits on close.

Checked Apple's [Privacy](https://developer.apple.com/design/human-interface-guidelines/privacy.md),
[Feedback](https://developer.apple.com/design/human-interface-guidelines/feedback.md)
and [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons.md)
guidance on December 12, 2026.

### Mac task entry

The task field lives outside the scrolling rows. Today keeps the date
and current work first, with the field at the bottom of the task column.
Lists and Tasks keep the field below the title in both list and table views.
Recognized details expand toward the rows, keeping the insertion point
and Add button steady. Long previews scroll independently. Return and Add
submit the same draft, and ⌘N focuses the active window's field.

Checked December 12, 2026 against Apple's [Text fields](https://developer.apple.com/design/human-interface-guidelines/text-fields)
and [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons) guidance.

### Mac task table

- December 12, 2026, first pass. A 440 pt Tasks pane showed 396 pt of a
  716 pt table. Status and priority pushed the title and due day offscreen.
  Lead with the title and deadline and fold the remaining columns into the
  row. Local sample captures in `.build/table/sm-before-440.png` and
  `.build/table/sm-round1-440.png`.
- December 12, 2026, second pass. On widening, short fields took space
  from the title and a hidden sort column could clear the order. Cap the
  shorter columns, combine list and plan when space allows, and keep the
  sort order separate from the visible arrow. Local samples in
  `.build/table/sm-round1-940.png` and `.build/table/sm-check-940.png`.
  A table first opened narrow can retain about 20 pt of extra row height
  after widening. Swapping the title column's identity to clear that space
  triggered AppKit delegate reentry warnings, so the table keeps its column
  identity and selection.
  Checked against Apple's [Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables)
  guidance and exercised the native table at multiple widths.

### App icon

Use the original serif L on the light tile across the app and website.
The approved master is `Resources/AppIcon/master_1024.png`. Preserve the
original artwork, its colors and its proportions. The owner has closed icon
design exploration. Use the original artwork for any new distribution surface.

## 1. Color

Color is semantic. A view never names a system hue (`.orange`, `Color.red`,
`Color(red:green:blue:)`); it names what the color means, through
`LorvexDesign.Palette` (`Sources/LorvexCore/Support/LorvexDesignSystem.swift`).
Each hue carries at most one meaning per surface family, so a red date and a
red flag never argue about what red means.

| Hue | Meaning | Tokens |
|---|---|---|
| accent (the system accent) | selection, the lead task's row, primary actions, links, a reply the assistant handed back | `accent`, `selectionFill` |
| red | overdue, high priority, errors, destructive actions, the calendar now-line | `overdue`, `priorityHigh`, `error`, `destructive`, `nowIndicator` |
| orange | due today or soon, warnings | `dueSoon`, `warning` |
| green | completed, success, a habit finished today | `done`, `success`, `doneFill` |
| secondary gray | neutral counts, cancelled, someday, blocked, normal and low priority, section leaders | `neutral`, `cancelled`, `someday`, `blocked`, `priorityNormal`, `priorityLow` |
| pink | mood in reviews | `mood` |
| yellow | energy in reviews | `energy` |

Rules that follow from the table:

- A row is neutral until something on it needs attention. A task at the
  default priority draws the neutral ring (`priorityNormal`), and low priority
  the same ring, quieter (`priorityLow`); only high priority is red. Normal
  priority is what nearly every task has, so a hue on it would color every row
  and say nothing.
- A list's own color stays on its icon. On a task row the list's name is
  secondary text beside the tinted icon, so the only colored words on a row
  are the ones that state a date's condition, and the hand-off marker of a
  task the assistant handed back.
- A task handed to the assistant says so on its facts line with the sparkles
  glyph and a marker (`LorvexTaskDelegationMarker`): "With assistant" in the
  secondary style while the assistant holds it, since nothing waits on the
  person, and "Assistant replied" in the accent once it handed the task back,
  the one hand-off state that asks for attention. A task's detail shows the
  same marker as a chip. Neither shows on a task that is done, cancelled,
  parked, or in the Trash.
- Counts and section leaders are neutral. A "3 planned" chip, a "Deferred"
  header, or a "Snoozed" header never borrows a status hue.
- Warnings appear in Settings, diagnostics, editors, and banners, never on a
  task row. The one row use of `dueSoon` is the due date itself: orange when
  the deadline is today or tomorrow, red (`overdue`, with its own glyph) once
  the day has passed, secondary otherwise — the same rule as the inspector's
  Due row.
- A text label on a fill the app chose reaches 4.5:1 against that fill, 3:1
  when the text is large (18 pt, or 14 pt bold). The fill follows the label
  its button style draws. A bordered prominent button draws a white label in
  both appearances, and white on the system green measures 2.2:1 in light
  and 2.0:1 in dark, so a filled button that completes something (a habit's
  Complete Today) takes `Palette.doneFill`, a deeper green of the same hue:
  white on it measures 4.7:1 in both appearances, and the fill stands 3.6:1
  off a dark card. A task has no such button on any screen: its circle
  completes it. `done` stays the color of glyphs, rings, and progress marks. Swipe actions keep the platform's vivid fills,
  as the system's own lists draw them.
- The accent is the platform accent (`Color.accentColor`). There is no second
  brand blue; `Palette.accent` is an alias so call sites read semantically. On
  watchOS, where `Color.accentColor` renders as a light grey without an asset
  catalog, `Palette.accent` is the system blue that iOS shows by default.
- Entity identity colors are the only non-semantic colors: a list's, habit's,
  or calendar's own tint, chosen by the user as a hex value
  (`Color(lorvexHex:)`), and the fixed destination tints of the smart lists and
  workspaces (`Palette.Destination`). Identity colors appear on icon tiles and
  calendar event blocks, never on status text or on a task placed on a
  calendar. An event whose calendar has no color (one made in Lorvex) is
  neutral gray on every surface (`Palette.eventTint`), so the accent stays the
  color of the user's own plan. A habit without a chosen color takes
  a fallback hue from `Palette.identityHues` by a stable hash of its id
  (`LorvexHabitPalette.baseColor(for:)`), so it shows the same color on every
  device; the fallback hues exclude green so an unfinished habit never reads
  as done.

- The empty part of a tinted progress display (a momentum ring's track, a
  milestone bar's rail) never uses a fixed alpha. It reads
  `Palette.trackOpacity(for:)` with the current `colorScheme`, because one
  alpha that reads as a pastel on a light card all but vanishes on a dark one.

- A habit's check-in ring is a control, so its track is the neutral
  `.tertiary` style on every platform, not a faded version of the habit's hue:
  a faded pale hue sits near 1.3:1 against its row, too faint to read as
  something to tap. The arc carries the habit's hue, and a completed ring
  turns green with a check.

- A habit's rings and its Complete and Reset controls are judged against one of
  two bases (`LorvexHabitCheckIn.Basis`). A day's list of open habits (Today,
  the day reviews, the menu bar, the widgets, the watch) judges by the day. The
  Habits screens (the Mac's cards and inspector, the iPhone's rows and detail)
  judge by the habit's period (`HabitPeriodProgress`): the day for a daily
  habit or one counted several times a day, the ISO week for a habit kept on
  weekdays or a number of times a week, the month for a monthly one. A habit
  whose period earlier days met and which holds no check-in today reads done
  and offers no check-in there.

- A habit counted two to twelve times a day draws its check-in ring as one arc
  per check-in (`LorvexRingSegments`, with the habit's rule in
  `LorvexHabit.ringSegments`), on every surface, so the count reads without a
  number: two of three arcs filled is two of three done. Any other count is one
  continuous arc, and so is a ring that stands for a week or a month, which
  counts days.

- The Habits board distinguishes checking in today from meeting a weekly
  goal. A partial ring with a check means today is already recorded. Clicking
  it undoes today. The same arc without a check offers a check-in. A full
  ring with no action is a status on Mac. Show today's check-in alongside
  the period count so the two readings survive a custom color or VoiceOver.
  Keep the Mac history strips aligned at the foot of the cards.
  Checked December 16, 2026 with two sample habits at one of three days,
  one logged today and the other yesterday. Mac card previews in light and
  dark, a compact inspector and the iPhone simulator showed both states.
  Local captures are under `.build/ux241/` (before, ink, compact and ink-phone).

- On the Mac habit board, the ring shows the current goal. The history
  strip keeps the habit's identity color when the ring turns green. A bar
  marks a met period, a dashed edge marks a skipped day, and the weekday
  letters use system label styles. The streak and next milestone share a
  line when they fit. The inspector holds the full progress bar.
  Checked December 12, 2026 against Apple's [Color](https://developer.apple.com/design/human-interface-guidelines/color)
  and [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility) guidance.

- On the Mac Habits board, click a day to check in or undo that day's single
  check-in. Counted days add one up to the goal. Today's cell and the ring
  use the same action and progress. Choose Edit from a day's context menu
  or open History in the inspector for corrections and skips. Week and month
  totals stay read-only. The editor separates
  navigation from edits, keeps a single keyboard entry point for the grid,
  and shows counts from the selected date in the product calendar.
  Checked December 12, 2026 against Apple's [Popovers](https://developer.apple.com/design/human-interface-guidelines/popovers)
  and [Pickers](https://developer.apple.com/design/human-interface-guidelines/pickers) guidance.

- A streak reads "12-day streak" where nothing else names it (a card, a row's
  milestone line) and "12 days" under a "Current Streak" or "Best Streak"
  label, which already carries the noun. Both come from the habit's own
  cadence unit: days, weeks, or months.

- The tertiary style (`.tertiary`) is for what a reader can skip without
  losing anything: the "·" between facts, disclosure chevrons, drag handles,
  a cancelled task's circle, and the days outside the month a calendar shows.
  It measures under 2:1 on the page ground, where text reads as disabled.
  Anything that names, counts, times, or explains — a section label, a row's
  time or duration, an empty state's hint, the ends of a scale — is at least
  `.secondary`, and so is a control drawn as a glyph alone (an icon button, a
  hollow rating step), including one a hover reveals.

- Words in a status color (a due day, a warning sentence, a chip's label)
  take `Palette.textTint(_:)` of that color, and the symbol beside them keeps
  the color itself. The system orange and green measure 2.3:1 and 2.2:1 on
  white, which is enough for a symbol and too faint to read; the text ink of
  every status color measures at least 4.5:1 on a white card.

- Placeholder text drawn by hand over an editor (the notes editors') takes
  `Palette.placeholderText`, the platform's own placeholder color, so it
  matches the placeholder of the system field beside it. Under Increase
  Contrast the system darkens that color to about 4.5:1 on a card, where
  `.tertiary` stays near 1.8:1.

- Something the clock has cleared (a finished meeting, a task done earlier
  in the day, a day the week has left behind) steps back without losing
  legibility. Its marks fade to `Palette.pastMarkOpacity` (a day's load
  strip, an event's color bar or glyph, a task's circle), and a primary title
  or day number takes the secondary style. The item never fades as a whole:
  secondary text at that opacity measures under 2:1.

- Inside an iOS `List` section header, content takes the header's own color.
  The header already draws in the secondary style, so a hierarchical
  `.secondary` or `.tertiary` inside it compounds: a count beside the title
  would measure about 2.3:1 and a fold chevron about 1.3:1.

- Review ratings offer five named choices. An expression represents mood
  and a battery represents energy. On Mac, each picture has a caption.
  On iPhone and iPad, the chosen word sits by the question and a border
  marks the selected picture. The word opens a menu with the five names
  and a checkmark beside the answer. Choosing a picture again clears the
  rating. Both questions move above their choices together when either
  scale needs the space or the reader uses large text.

- A button that is a plain row in a `List` or `Form` states its color for the
  whole row, because SwiftUI colors the title from state it never applies to
  the `Label`'s icon. The `destructive` role reddens the title alone, and
  disabling a row drops its title to the default text color while the icon
  stays accent-colored, so either one renders the row in two colors. A
  destructive row (Cancel, Delete, Erase) carries
  `.mobileDestructiveRowStyle()`; a row that can be disabled carries
  `.mobileAccentRowStyle()`. `.tint` does not reach the icon and is not an
  alternative. Swipe actions, context menus, and `Menu` items render both
  halves already and take no extra modifier.

- A destructive button in the bordered style (a detail page's or a batch
  bar's Delete) carries `.mobileDestructiveBorderedStyle()`. The iOS root view
  tints the app with the accent color, and in the bordered style an explicit
  tint outranks the `destructive` role, so the button otherwise draws blue,
  identical to the ordinary action beside it.

- Text inside an editable `TextField` takes an explicit `Color`, not the
  hierarchical `.primary` / `.secondary` shape styles: on macOS both of those
  resolve to the same mid-grey inside a field, so a state expressed through
  them renders as no state at all and the ordinary text sits below full
  contrast.

- An inline-editable row states its status with a control and a text colour,
  never with struck-through text. `.strikethrough` does not reach an editable
  `TextField`'s content, and swapping in a `Text` until the row is clicked
  would cost click-to-edit and Tab traversal.

- A direct-manipulation grip (a block's resize edge, a row's drag handle) is
  drawn for the hovered or selected element only. Its transparent hit area is
  always live, so the cursor and the gesture do not wait on the grip; a grip
  left permanently on every element reads as a stray rule rather than an
  affordance, and a dense surface fills with them.

- A progress bar appears only once there is progress. At zero it is a flat
  tinted capsule that restates the count beside it and reads as a loading
  placeholder; from the first completion on it shows a proportion no count line
  conveys as fast.

- De-emphasis softens a label, never its number. A count greyed alongside its
  label reads as unavailable rather than as secondary, and every count the app
  shows is real data.

- A section header counts its rows only while the section is folded. An open
  section's rows are their own count, so an always-open section's header
  carries none and a folding one drops its count when it opens; VoiceOver
  still hears the count on a folding header either way. A count that is part
  of a sentence ("3 more today") is copy, not a badge, and stays.

- A hue is never the only carrier of a state. Done, cancelled, someday,
  overdue, and sync states carry a glyph or a word beside their color. The one
  state a row tells by tint alone is a task's priority, so while the system's
  Differentiate Without Color setting is on, an open task's circle marks it
  inside the ring (`LorvexTask.Priority.circleGlyph(differentiating:)`: an
  exclamation mark for P1, an arrow pointing down for P3, the plain ring for
  P2). Every task row, detail page, widget row, and watch row draws the circle
  through `LorvexTaskStatusCircle` or the same glyph function. A view reads the
  setting with `@LorvexDifferentiateWithoutColor`, not the environment key
  itself: SwiftUI exposes the key read-only, so the wrapper adds the DEBUG launch
  argument `-lorvexDifferentiateWithoutColor`, the only way a headless capture
  can show these cues (`LORVEX_TOUR_EXTRA_ARGS` on the Mac tour,
  `LORVEX_SIM_EXTRA_ARGS` on the iOS captures).

Severity for system state (Settings status rows, diagnostics, permissions,
sync) uses `neutral`, `success`, `warning`, `error`.

`Palette.Sky` supplies the wash and landscape on Today, the sun on the empty
day arc, and the moon tint on mobile Review. It never carries status.
The landscape follows the product clock and gives up its space to long dates
or large type. Keep it silent to VoiceOver (§8).

## 2. Surfaces

| Token | macOS | iOS / iPadOS |
|---|---|---|
| `Palette.groupedBackground` | window background | `systemGroupedBackground` |
| `Palette.card` | `controlBackgroundColor` | `secondarySystemGroupedBackground` |
| `Palette.insetFill` | secondary at 8% | secondary at 8% |
| `Palette.hoverFill` | secondary at 12% | unused (no pointer hover on touch) |
| `Palette.selectionFill` | accent at 15% | accent at 15% |
| `Palette.sidebarSelectionFill` | `unemphasizedSelectedContentBackgroundColor`, for sidebar rows outside the source list | secondary at 16% (unused) |
| `Palette.separator` | `separatorColor` | `separator` |

Two panel chromes exist and every panel uses one of them:

- `.lorvexCard()` — an elevated card: `card` fill, `Radius.card`, a hairline
  `separator` stroke, no shadow. Cards are flat on both platforms; depth comes
  from surface contrast, which is how macOS 26 and iOS 26 grouped surfaces
  read.
- `.lorvexInsetPanel()` — a nested group inside a card or a workspace column:
  `insetFill` at `Radius.m`, no stroke.

No surface is raised. The current task sits on a flat card. A heavier title
and the Start or Continue button distinguish it from other work. The Mac
reserves selection color for the selected row (§8).

Floating surfaces that are read (toasts, celebrations) use
`lorvexFloatingGlass`, which is `glassEffect` on macOS 26 / iOS 26. The ones
typed into on the Mac (the command palette, Quick Capture) use
`floatingWritingSurface()`: an opaque `card` fill with a hairline and a shadow,
so the text keeps its contrast over any window.

## 3. Shape and spacing

| Token | Value |
|---|---|
| `Radius.s` | 6 — chips, row selection, small controls |
| `Radius.m` | 10 — inset panels, editors |
| `Radius.card` | 12 on macOS; the corner of an inset-grouped list section on iOS and iPadOS (26, or 10 before iOS 26); 16 on watchOS |
| `Spacing.hairline` | 1 — optical alignment, dense calendar edges and tightly grouped marks |
| `Spacing.xxs / xs / sm / s / m / l / xl` | 2 / 4 / 6 / 8 / 14 / 22 / 32 |
| `Spacing.cardPadding` | 16 |
| `mobilePageMargins()` | the sides of an iPhone page drawn in a scroll view: the margins of a list at compact width, so cards stay in place between pages; `Spacing.l` at regular width, `Spacing.xl` in a detail pane |
| `TextColumn.page` | 680 — the widest Today and Review grow on iPad; lists and forms stop at 760 (`mobileReadableWidth`) |
| `TextColumn.clockTime` | 60 on macOS, 72 on iOS and iPadOS — a column holding the widest clock time in `secondaryText`; views scale it with the text |

Use spacing tokens for stack gaps and padding, including the alternatives in adaptive
layouts. Zero represents adjoining elements. Use radius tokens for rounded corners. A literal number is
allowed only for geometry that is not spacing (column widths, hour-row height,
icon sizes), and `CalendarMetrics` owns the calendar grid's numbers.

## 4. Typography

Tokens live in `LorvexDesign.Typography` and are built on Dynamic Type styles.

| Token | macOS | iOS / iPadOS |
|---|---|---|
| `screenTitle` | `.title` semibold | `.largeTitle` bold (system navigation titles where possible) |
| `detailTitle` | 17pt semibold (an inspector's task or habit title) | `.title2` semibold (the item a detail screen is about) |
| `sectionHeader` | `.title3` semibold | `.headline` |
| `primaryText` | 14pt | `.body` |
| `primaryEmphasis` | 14pt medium | `.body` semibold |
| `secondaryText` | `.callout` | `.subheadline` |
| `tertiaryText` | `.subheadline` | `.footnote` |

Mac task rows have two reading paths. The completion mark and
`primaryEmphasis` title lead. Keep when, deadlines and assistant handoffs
below that title in `secondaryText`. Wrap those facts before hiding one.
Estimates and tags use remaining space and drop from the end as whole labels.
Set the list's name against the row's trailing edge. Give it its actual
width up to 128 points. Stack it under the title when the reading
column would shrink below 260 points. Reserve space for
actions even at rest so hover and keyboard focus never change the measure;
they appear just before the name. A batch adds its circle after the name.
Keep focus color for the active editor. A resting writing surface uses an
inset fill with an explicit edge on hover or with increased contrast.

**Timed tasks · December 15, 2026.** On Mac, iPhone and iPad, read a
work day and its clock range as a unit before any separate deadline.
“Today · 9:00–10:00 AM” followed by “Due tomorrow” keeps the range
attached to the right day. Keep explicit wording for a day without a
time and for a shared plan and deadline. Omit an estimate that matches
the scheduled length in lists. Retain a different estimate when space
allows. VoiceOver names the plan, range and estimate in full. Today
can replace the range with a live countdown under its day heading.

A search result should explain why it matched. A tag in optional metadata
can disappear as soon as an inspector opens. When the match depends on
that tag, show it once beneath the title with a tag symbol, keeping its
siblings in the usual metadata. If a second term needs a note or assistant
excerpt, give that excerpt the line. Trim context before cutting into the
matched word. VoiceOver reads the full excerpt and each task tag once.

Other row titles use `primaryText`, metadata uses `secondaryText` or `tertiaryText`,
and card or section titles use `sectionHeader`. Fixed point sizes
(`.system(size:)`) are reserved for glyphs that scale with a container (an icon
tile's symbol, a progress ring's numeral) and for the DEBUG snapshot renderers.

Words stay whole at every text size. A column sized for text grows with it
through `@ScaledMetric`, relative to the style the column holds: the time
column of a timeline row and of an assistant change, the week review's day
column, the calendar's hour gutter, the rating dots, and a task row's circle,
which grows with its title3 glyph through XXXL. Keep the circle column
between 26 and 36 pt and center its glyph on the first line. An icon tile (`MobileIconTile`) grows with
the body text from its design size up to 48pt, so a row's leading tile keeps
in proportion with the row's text; a tile designed at 48pt or larger keeps its
size. Task titles take two lines, or three at XXL and XXXL. Agenda titles
and facts take two lines. At accessibility sizes let both kinds of rows
show the entire text. In a mobile task row, time, deadline and
assistant status wrap as units even below accessibility sizes. Let estimates
and tags drop whole from the end. At accessibility sizes, wrap those too
and allow phrases to break at their normal word boundaries. Elsewhere a label, a
duration, or a date range keeps its words together where the text around it
wraps (`lorvexUnbreakable`), a range breaks only after its dash, and a dot
stays with the fact before it (`lorvexDotJoined`), so no line starts with one.
A facts line (`LorvexFactsLine`) breaks between whole facts; when two lines
cannot hold them, each fact takes a line of its own, and only a fact wider
than the line wraps, between its words. A row that sets a time or a day in a
column beside wrapping text stacks it above the text from `.xxLarge` up
(`DynamicTypeSize.stacksTimeColumn`), where a phone-width row can no longer
hold the column, the text, and a trailing value side by side; a dot then sets
the time off from its duration, which would otherwise read as one run of
numbers. A pair of buttons moves onto two lines when it would not fit on one
(`ViewThatFits`). At accessibility sizes a segmented picker becomes one row
per choice, and Today's strip of habit rings becomes one row per habit, since
its columns would hold a word a line. A grid with fixed geometry stops its
text at `.xxxLarge`: the iPhone day grid, where a block sets its start time
under its title only when both fit, and the habit heatmap, whose month labels
would otherwise outgrow their months' columns. A label and its value that
share a line (a milestone and its rung, a stat and its reading, a review task
and its due date) move onto two lines, or become rows, before either breaks
inside a word. A row of a state and chips in a narrow inspector does the same
for a long translation: the habit inspector's standing ("Not done yet today")
sits beside its Skip chip and its menu while they fit one line, and otherwise on
a line of its own above them (`ViewThatFits`), so a row never asks for more
width than the panel has. In the Mac task table the title comes first and
can use two lines. Count the space for cell padding and scroll bars before
adding each sortable column. Move details below the title as the window
narrows. A hidden column can still determine the sort order.

Text the user or the assistant wrote (a task's title and notes, a checklist
item, a list, habit, or memory, an event, a briefing, a review summary) enters
through `Text(userContent:)`, or through `userContentTypesetting(_:)` when the
text is built another way, such as in the serif voice. SwiftUI typesets by the
interface language's rules, and Japanese line breaking splits Latin text
between a letter and a digit ("Review the Q" / "3 planning doc") and, at
narrow widths, inside a word. So under a Japanese interface written text with
no Chinese, Japanese, or Korean characters is typeset as English. Text with
those characters, and the app's own copy, keep the interface's typesetting.

The Home Screen and desktop widgets set their text in their own scale,
`WidgetType` in `LorvexWidgetViews`. A Mac desktop widget gets about an
iPhone widget's canvas, but macOS text styles run smaller (caption, caption2,
and footnote are all 10 points), so each role names a style per platform, a
step or two apart, and a widget keeps the same proportions on both:

| Role | iOS | macOS |
|---|---|---|
| `label`: the widget's name | `.footnote` semibold | `.callout` semibold |
| `title`: the lead task, what is left of the day | `.headline` | `.title3` semibold |
| `display`: the large widget's lead task | `.title3` semibold | `.title2` semibold |
| `row`: a task row's title | `.subheadline` | `.body` |
| `meta`: a time, state, or estimate | `.footnote` | `.subheadline` |
| `foot`: the foot line and the stale capsule | `.caption` | `.subheadline` |
| `tile`: a habit tile's name | `.caption` medium | `.subheadline` medium |

The large widget's briefing is the assistant's serif voice
(`widgetBriefing`). A task row is as high as its circle's hit target, 30pt at
the default size and growing with the row's text, so the circles stack with no
gap. Where a family cannot hold every row, it shows fewer and its foot line
counts the rest ("4 more today"); on the small family the foot line, and then a
secondary fact such as the work left, gives way before a title loses a line or
the widget's name is cut. The Lock Screen families keep the system's accessory
styles.

## 5. Components

Shared components live in `Sources/LorvexCore/Support` when both platforms use
them and in the platform module otherwise.

| Component | Role |
|---|---|
| `LorvexChip` | the one tinted capsule for status pills, count badges, and signal chips: `tertiaryText`, 12% tint fill, tint foreground |
| `CaptureChip` (macOS) | In Quick Capture, quick-add and the menu bar, reserve the tint and chevron for editable fields. Use the same symbols as task details. The command palette can still use static chips without chevrons. Use `secondaryText`, a minimum height of 22 pt, `Radius.s` and a 10% tint fill. |
| `.lorvexCard()` / `.lorvexInsetPanel()` | the two panel chromes |
| `LorvexListIconView` (macOS) / `MobileIconTile` (mobile) | the colored rounded-square icon tile that leads catalog rows, destination rows, and section leaders |
| `LorvexEmptyStatePanel` (macOS) / `MobileEmptyState` (mobile) | calm empty states: a tinted glyph tile, a title, one line of copy, at most one action — and none when the toolbar ＋ already owns it, in which case the copy points at the ＋ (on mobile the tab bar holds a second ＋ that opens task capture, so a row whose copy names the toolbar ＋ sets `pointsAtToolbarAdd` and the copy's ＋ is drawn in the accent color the toolbar ＋ wears); `MobileEmptyState.search(text:)` is the no-results row for `.searchable` lists; never a bare `ContentUnavailableView` inside a `List` |
| `WorkspaceTaskSectionHeader` (macOS) | section leader with a neutral tint by default |
| `WorkspaceHeaderIdentity` + `WorkspaceHeaderGlyph` (macOS) | a workspace's large title and its caption, led by a glyph centered over the rows' completion circles, in a column wider than any workspace symbol (`WorkspaceHeaderTitleMetrics.glyphColumnWidth`; a list's own wider icon widens it), so each icon-led title starts on the text column of `WorkspaceTaskColumns` |
| `WorkspaceTaskColumns` (macOS) | the edges every page shares, from the pane's leading edge: 22 to a row's fill, a field or a card; 30 to 54 for the mark (completion circle, glyph, disclosure); 68 for text (`textLeading`). Lanes start at the leading edge and are never centered, so nothing moves when the window grows or an inspector opens. Today’s date and the daily and weekly Review pages start at the visible icon edge (34 pt, `dateLeading`). Review labels keep the icon next to the caption. Today’s task and routine controls use `WorkspaceMarkerLabelStyle` to keep their text on the row text column. The Calendar heading follows these columns while the grid uses the full width. `WorkspaceHeaderGlyphTests` compares the drawn edges |
| `LorvexTaskRow` (macOS) / `MobileTaskRow` (mobile) | the single task row: completion circle, title, the facts line, and on the Mac the list's name at the end |
| `LorvexTaskFactsLine` + `LorvexTaskFact` | what a row says about a task under its title, the same on Mac and iPhone: Started, Blocked, the hand-off, a time today (clock), the planned day (calendar), Hidden until (eye), Pushed, the deadline (flag, filled once it has passed), the list on a search result, repeat, then the length and tags. Facts wrap whole and are never cut; the length and tags drop from the end. Only the hand-off's reply, a running time and Started take the accent, and only an approaching or passed deadline its own tint |
| `.lorvexCalendarTaskSurface(...)` | the one shape a task wears on a calendar — a timed block or an all-day pill — on every platform: a plain opaque card with a thin outline, where an event wears its calendar's color and leading rail. Running or selected takes the accent, done fades the outline. Blocks and pills lead with the task's circle in its priority's color; a month draws the circle and title on the bare cell. A dashed line on a calendar means a time that is not saved yet: the draft of a new event and a suggested time |
| `LorvexIconButton` (macOS) | the one icon-only button: a semibold secondary glyph in a 28 pt circular hit area that fills faintly on hover, with its label as tooltip and VoiceOver name; inspector pin and close (`InspectorCloseButton`), pager arrows, and remove buttons in editors |
| `InspectorColumn` + `InspectorPanel` (macOS) | the trailing inspector's content column (top-leading, at most 500 pt wide, shared insets) and its groups. Headers and popovers have no card. In task detail, schedule and deadline stay above one writing area for checklist and notes. Keep the add field in place when the first step is added. Grow notes with their text, keeping the same height on focus |
| `InspectorProperties` (macOS) | a task's or a habit's set fields as rows (icon, field name, value) with a strip of labeled actions for unset fields; a row opens its field's popover editor, or a native menu for short fixed choices. `InspectorFactRow` gives a fact that opens no editor, such as an event's time, the same columns |
| `InspectorGlyphLabelStyle` (macOS) | the label of an inspector panel's title or reading (a habit's Progress, History and By Weekday titles and its Progress readings, the task inspector's Checklist title, and the Notes title of the task and event inspectors): the glyph centered in a column as wide as the widest symbol of its face (`.inspectorPanelTitle` 20 pt, `.inspectorReading` 16 pt), on the title's first baseline, so sibling titles start on one edge whatever their symbols' widths |
| `InspectorActionChip` (macOS) | the face of an action in an inspector's header row: a small semibold symbol and an optional short title in the primary color on a quiet fill, as tall as the row's tallest control (the row sizes itself to its content); the task inspector's Start, Defer and overflow controls, the habit inspector's overflow control, and the event inspector's Join Meeting, Edit and overflow controls wear it, a menu through the button menu style with the plain button style and no indicator; `isActive` draws a toggle's on state in the accent |
| `TaskDetailChoiceRow` (macOS) | a one-click choice in an editor: a title, an optional trailing detail, a hover fill, and an accent title with a checkmark when it is the current value |
| `MobileFieldChip` (mobile) | a one-tap choice in a field editor (the quick days, the length presets): a neutral `.bordered` capsule with primary text, and the system `.borderedProminent` accent fill while it names the field's current value, with the selected trait for VoiceOver; the weekday pills of a habit's cadence wear the same on and off look |
| `LorvexMonthPicker` (macOS) | the month grid of every day field: round 32 pt day cells, the chosen day filled with the accent, today's number accent-colored, neighbouring months dimmed, `LorvexIconButton` arrows |
| `LorvexDayButton` (macOS) | A required day reads as a localized date with a calendar symbol. In a sheet it opens the month picker. Inside a habit history popover, change the content in place. Keep day arrows at the edges, distinguish unavailable days from adjacent months and never write a check-in while navigating. |
| `CreationSheetLayout` + `CreationSheetHeader` (macOS) | the create and edit sheet: a small centered action title, the thing being made as a live preview (icon tile in its color, opening the icon and color picker; the name typed beside it), the remaining fields as a grouped form, then Cancel and the confirm button. An event, which has a color and no icon, leads with `CalendarEventSheetHeader`: a bar in its color beside its title and location. Delete, where a sheet offers it, stands at the footer's leading edge |
| `MobileCreationHeader` (iOS) | the first row of the list and habit sheets, with no card behind it: a 56 pt live preview tile in its color with a pencil badge that opens the color and icon choices in a popover (`MobileIconColorPicker`), the name typed beside it in the detail-title face (wrapping rather than truncating), and a second line for the description or encouragement; the remaining fields are grouped sections below. At accessibility text sizes the tile sits above the text, and the badge stays at its default size. A create sheet puts the cursor in the name as it opens |
| `mobileSheetTitle` (iOS) | the inline title of every sheet with a Cancel button: the system's headline size while it fits between the two bar buttons, the page-label size when only that fits, and two lines of the page-label size otherwise, in a title area two lines tall and capped at the default text size, so a long translation is never cut short with an ellipsis; the navigation title is still set for VoiceOver |

Buttons use the system styles. On macOS the workspace controls are
`.bordered` / `.borderedProminent` (glass on macOS 26); segmented choices use
`Picker` with `.segmented`. Custom button and segmented chromes are not
introduced.

A sheet or composer that makes something new confirms with Create (a habit,
a list, an event, a memory); quick add confirms with Add, since it adds each
typed line as a task. One that changes an existing item confirms with Save,
or with Update in the Mac's memory composer, which creates and edits in one
card. Cancel is plain and the confirm button prominent.

On iPhone and iPad a create or edit sheet titles itself inline, between
its Cancel and its confirm button, so the title does not take a line of
a short sheet's height. A dense form (a task, a habit, an event, a repeat
rule) opens at full height; a form of a few fields (a list, a memory)
opens at a half-height detent that expands. In a regular-width window
(iPad) these sheets show as cards, and the half-height detent is a card
about 360 pt tall while the keyboard is up. Quick add, whose hint under
the notes runs to several lines in a tall script such as Telugu, takes a
card height of its own in place of that detent: 480 pt at the default text
size, growing with Dynamic Type and limited by the room above the keyboard.
The setup wizard keeps its buttons in a safe-area bar, so a row that
scrolls beneath them fades out instead of being cut at their edge.

A field editor (a popover from a property row) holds only its field and follows
four rules. Presets come first and "Custom…" last, so the common answer is one
click. There is no empty state: an editor with nothing set shows the ways to
add one directly. An editor never opens a second popover; a search or a form
it needs is embedded in it. Its background is the opaque window background.

An editor's placeholder asks the question its panel wants answered, and the
panel's subtitle carries the nudge to answer it. A placeholder that repeats the
header tells the writer nothing. The accessibility label keeps the header word,
so VoiceOver still announces the field by its name.

A bulk Review action sits beside the section label and displays the number of
eligible tasks. The first five rows form the collapsed preview. The user can
expand it and open any row's visible menu with a pointer, touch or VoiceOver.

Settings copy that explains a control is a `Section` footer, never a
secondary-text row inside the card. A control that needs its own explanation
gets its own group so the footer sits directly under it, and a group whose
only row already names the setting carries no header. On the Mac the footer's
content sits in `FormFooter`: macOS 15 draws a bare footer in the body font and
label color against the trailing edge. `script/verify_design_tokens.py` rejects
a footer without it.

A settings row that holds a value or a switch is plain text, with no leading
glyph: the control at its trailing edge already says what kind of row it is,
and a column of icons beside toggles reads as decoration. Only a row that
performs an action or leaves the app (Delete iCloud Data, the About links)
leads with a glyph. The macOS settings panes keep their sidebar icons, which
name panes rather than rows.

Every settings control sits at its row's trailing edge, action buttons
included. An action row names what it acts on with its glyph and title, and
its button ("Choose File…", "Delete…", "Copy") ends the row; a button never
takes a row of its own at the leading edge, where it leaves the rest of the
card empty. An action that belongs to the rows above it (Open iCloud Settings
under the account) is a row holding only that button, at the trailing edge. A
row that opens a sheet (Acknowledgments) ends in a chevron, and the whole row
takes the click. A set of choices that needs more than one line (the export
categories) is a grid spanning the card, a column per group with the group's
name on top, rather than a flow from the leading edge. A row's glyph is
centered in a column of one width (`SettingsRowLabelStyle`), so the titles of
a group start on one edge whatever their glyphs' widths.

The macOS Settings window has one toolbar row, which holds the traffic lights
and names the current pane, as System Settings does; the pane's form starts
directly under it, with no header of its own.

A glyph that labels a fact (a task row's due date, estimate, or repeat, a
dependency's start or due day) sits `Spacing.xs` (4 pt) from its text. Glyphs
that fill their box, such as a badge or a calendar, look attached to the
word at 2–3 pt.

A pair of actions that shares a line (a memory's Edit and Delete, a review
section's Move to Tomorrow beside its label) moves onto two lines at
accessibility sizes, each action keeping its full label, through an
`AnyLayout` that swaps the `HStackLayout` for a leading-aligned
`VStackLayout`.

A menu names its choices in words: a priority reads "High", "Normal", or "Low", never
"P1". A group of two or three choices sits inline in its parent menu,
separated by a divider or titled with a `Section`, instead of a nested submenu
that hides two items behind an extra hover.

## 6. Platform conventions

- **macOS.** The sidebar names destinations by what the user does there:
  Today, Calendar, All Tasks, Review, Habits, then the user's lists. The
  shared English names (Tasks, Reviews) stay as command-palette aliases.
  Memory sits in the sidebar footer beside Settings, and on ⌘6. The title bar
  text is hidden; each workspace names itself with a large in-content title
  (subtitle and digest beneath it) while its date navigation, mode pickers,
  and actions ride in the unified window toolbar.
  Workspace toolbar items belong to the area between the sidebar and the
  system inspector. `WorkspaceToolbarBoundary` keeps AppKit's native inspector
  tracking separator after the window-owned search item, leaving the inspector's
  toolbar empty. The separator follows live divider resizing, including wider
  inspectors; never reserve a fixed inspector width. Main-window Calendar
  events use that same inspector; the Unplanned Tasks rail keeps its search and
  scroll position while an event is open. Calendar and Review mode
  controls belong to the stable window toolbar (`WorkspaceModeToolbar`), using
  the live workspace's own bindings and geometry. They retain the native centered
  group and apply a measured, pixel-aligned
  correction to its hosted content, reserving room so clicks and focus follow
  the corrected control. Search expansion
  reserves the mode control and adjacent actions first. Calendar and Review
  use one leading period-navigation item sized by the available window space.
  The step arrows and current-period action lead the date and stay in place
  as the range changes. When the space contracts, the actions use icons with
  full help and VoiceOver labels. Calendar's page
  title is the period itself, so its toolbar has the date button without a date. The native
  search item narrows and then becomes a magnifying-glass button when space is
  tight; Find (⌘F) opens and focuses search within the same width budget, and
  Escape clears/exits search.
  Keep one search owner beside the split view: changing workspaces updates its
  prompt without mounting competing `NSSearchToolbarItem`s. Find from a workspace
  without search opens All Tasks across every list.
  Sidebar is a `List` with `.sidebar` style.
  Content lists draw rows on the window background with `selectionFill` for
  the selected row and `hoverFill` on hover.
  A scroll bar that the system shows at all times (the General setting, or a
  mouse without a scroll ball) draws no track and a quiet knob, so a tinted
  page reads as one surface to the window's edge. Every `ScrollView` of the
  Mac app and of the shared views is a `LorvexScrollView`, and the lists of
  the main and Settings sidebars and of the time zone picker carry the same
  scroll bar (`LorvexScrollerAnchor`); `verify_source_hygiene.py` rejects a
  bare `ScrollView` in `Sources/LorvexApple` and `Sources/LorvexCore`.
  Settings' grouped forms, the Tasks table and the plain-text editors keep
  AppKit's scroll bar.
- **Mac Calendar, Week and Month (2026-12-20).** Read a multi-day all-day
  event once per visible week. A title repeated in seven columns was hard to
  scan and could disappear into a busy day's overflow. Use occurrence IDs
  across devices. Keep recurring instances and timed events separate.
  Reserve a continuous lane where it fits, leaving the last row for +N on
  busy dates. If a lane cannot fit, keep the individual entries available.
  The whole strip opens one event with its full date range in the tooltip
  and accessibility label. Each date remains a separate task drop target.
  Check the stress calendar with the task rail open and closed. Exercise
  overlap and row limits in `CalendarAllDaySpansTests`, clicks and resizing
  in `CalendarAllDayInteractionTests`, and both drop policies in
  `ZZWeekGridDropProbeTests`.
- **iPhone and iPad.** Tab bar: Today, Calendar, Tasks, Review, and a round +
  that opens capture from every tab (iPadOS draws the bar floating at the top
  of the window). Settings is a toolbar gear on Today; Memory and Habits live
  on the Tasks home. A toolbar button opens Schedule as a sheet on iPhone,
  even after scrolling. At regular width (iPad) the page keeps a readable
  column with the schedule standing beside it as a pane. Other screens lay
  the same components out for the width, never a stretched phone. A compact
  calendar block measures its title before falling back to a more indicator.
  It can wrap up to three lines, shortening a single overwide word without
  hiding the rest of the title. In the mobile all-day strip, one continuous
  occurrence spans its visible day columns. Separate occurrences keep their
  own entries. Narrow week columns allow two lines for an all-day title.
  When two or more untimed tasks share a day, use a single 44-point-high
  button with a checklist and the total. Drop the glyph before truncating
  the count. Open the tasks in a resizable sheet with full titles and
  reversible completion. Reserve the overdue treatment for the specific
  task. Day, wide grids and the week agenda retain individual entries.
  See Apple's [Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets)
  and [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)
  guidance, consulted 2026-12-12. Verify with the dense-week test in
  `CalendarWeekTests` and the strip sizing tests in
  `MobileCalendarAllDayStripLayoutTests`.
- **Overlapping times.** In seven-day columns narrower than
  `CalendarMetrics.compactLaneWidth`, give a connected group of overlapping
  entries the width of its day. The count covers the group, including tasks,
  even if only a few entries run at once. Keep the real start and end for
  grouping and the grid's usual drawing height. Separate touching groups.
  Use the stack symbol for overlapping plans and reserve overlapping squares
  for copies of one meeting. Open one resizable list, dismiss it before
  opening a detail, and keep the grid at its scroll position. Check
  `MobileCalendarWeekOverlapTests` and run `WeekOverlapTests` with fresh
  simulator sample data. See Apple's [Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets)
  guidance, consulted 2026-12-12.
- **Month and its agenda.** In a compact, upright layout the trailing
  arrow folds the grid to one week. Keep the selected date, its marks and actions,
  and the agenda's reading position. Start folded at accessibility text sizes.
  Page horizontally on the dates, scroll vertically in the agenda, and reset
  the list to its first entry on a new date. Keep the full grid beside the
  agenda when space allows. Check that the final row scrolls clear of the
  tab bar and opens. See Apple's [Scroll views](https://developer.apple.com/design/human-interface-guidelines/scroll-views)
  and [Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables).
- **Right-to-left languages and numbers.** Every surface lays out mirrored
  under Arabic, so anything that points uses the semantic `forward` /
  `backward` SF Symbols (`chevron.forward`, `arrow.forward.to.line`,
  `arrow.uturn.forward`), which mirror with the layout. A fold header's
  chevron is `LorvexDisclosureChevron`: it points along the reading direction
  while folded and down while open. Paging controls bind their shortcut with
  `lorvexStepShortcut`, so ⌘ plus the arrow key always points the way its
  chevron does, mirrored in a right-to-left layout. A progress ring's arc is
  `LorvexProgressArc`: it starts at twelve o'clock and fills with the reading
  direction, counterclockwise in a right-to-left layout, as the system's
  circular gauges do. A fraction or a count set beside
  other text is one `Text`, never pieces in an `HStack`, which a right-to-left
  layout reverses ("8/3" for three of eight).
  Numbers shown to people render through the locale, which picks the digits
  (Arabic (Saudi Arabia) writes "١٢", Persian "۱۲"): `Text(value, format:
  .number)`, `LabeledContent(_:value:format:)`, or `value.formatted()` where a
  view takes a `String`. `"\(value)"` built into a plain `String` and
  `Text(verbatim:)` always write ASCII digits. Stored forms (day keys, `HH:mm`,
  identifiers, export files) stay ASCII. Typed numbers go through
  `LorvexNumberInput`: a number field starts with `text(for:)` and reads
  with `integer(from:)`, which accepts the digits of every script, since the
  Arabic number pad types Arabic-Indic digits and Chinese and Japanese input
  methods often type full-width ones.
- **watchOS.** The same status colors and tiles at glance scale;
  no new tokens.
- **Widgets.** The same colors and tiles, with the widgets' own type scale
  (§4). A widget opens with its name in the accent ("Today", the list a
  configured Today widget shows, "Habits", "Progress"), except where the lead
  task's ring or the all-clear seal stands at the top-left of the small Today
  widget. A task's circle completes it in place and takes its priority's
  tint. The lead's ring fills while its time runs. Keep the center empty
  until completion. Tapping the title opens that task. Medium Today keeps a row
  for the current or next timed event, or an all-day event when no timed
  event remains. Large Today keeps its agenda order. Both show the agenda
  when it is the only thing left on Today. A widget scoped to a list shows
  that list's tasks. Widget buttons are
  `.plain`: on macOS the borderless style is an AppKit control, which WidgetKit
  cannot draw, so a widget would show its unsupported-view placeholder.

## 7. Enforcement and QA

- `script/verify_design_tokens.py` fails the gate when a view under
  `Sources/LorvexApple`, `Sources/LorvexMobile`, `Sources/LorvexWatch`,
  `Sources/LorvexWidgetViews`, `Sources/LorvexWidgetKitSupport`, or
  `Sources/LorvexCore` (`Models`, `Support`) names a raw system hue in a color
  position, uses `.font(.system(size:` outside the documented exceptions,
  passes a numeric corner radius, names a fixed-direction glyph
  (`chevron.left`, `arrow.right.to.line`) where a mirroring `forward` /
  `backward` form belongs, trims a circle into a progress arc instead of
  using `LorvexProgressArc` (§6), leaves a Mac form's footer outside
  `FormFooter`, or passes a literal animation curve where a
  `LorvexDesign.Motion` token belongs (§9). The exception list is in the
  script and is the complete inventory of intentional literals.
- Visual verification is part of every UI change. iOS runs headlessly in the
  simulator (`-lorvexSeedSampleData -lorvexOpenURL lorvex://tab/<tab>` plus
  `simctl io screenshot`); macOS uses the DEBUG `--ui-preview` mode, which
  renders the real windows over a seeded in-memory core.
- Widgets render headlessly too. `script/widget_gallery_macos.sh <outdir>`
  draws the Mac desktop widgets at their desktop sizes (small 162pt, medium
  342×162pt, large 342pt square, inside 16pt margins), light and dark, from the
  DEBUG widget gallery's sample day, in an offscreen window. The iOS gallery is
  the `widgets`, `widgets-events`, `widgets-large`, `widgets-lock` and `widgets-more` routes of
  `script/ios_sim_screenshots.sh`, which pins the simulator to the default text
  size; a launch argument picks another size to check a widget still fits.
  Both galleries render through SwiftUI, so neither can show WidgetKit's
  unsupported-view placeholder; `script/verify_source_hygiene.py` keeps the
  AppKit-backed button style, and text styles outside `WidgetType`, out of the
  widget views.
- Reading a macOS tour capture: the tour never activates the app, and an
  inactive window draws its toolbar controls and its sidebar selection in grey.
  Those controls are enabled and the selection is tinted in use; grey in a
  capture is the window state, not a disabled control.
- The tour's `@AppStorage` reads the preview's own wiped-on-launch defaults,
  not the developer's, so a capture round never inherits an expanded section or
  a table-mode toggle from an earlier one. The tour opens the Tasks History
  disclosure there, because it is collapsed by default and a tour that points
  at nothing can never reach the completed and cancelled row treatments.
- A tour stop stays on screen until `script/ui_tour_macos.sh` acknowledges
  it. A settle loop that outruns the app's own dwell time otherwise
  photographs the next workspace and saves it under the previous one's name,
  and the script warns when a round produces two byte-identical PNGs — the
  only visible trace of that failure when captures are reviewed one at a time.
- A row whose content shares a column with a scrolling region is laid out from
  that region's width, not the window's. A pinned header above a `ScrollView`
  keeps full width while a visible scroller narrows the content under it, so
  the two drift apart; the week grid suppresses its scroller for this reason.

### 2026-12-11 · Today and Review

On mobile, group the daily note and optional prompts on one writing surface.
Keep ratings outside it. Show the week's activity before the journal entries.
On Mac, the filter takes its label's width so the journal remains the focus.
Local comparison captures under `.build/day-design/` in the checkout root use
sample data. Compare `before`, `first`, and `mac-final` on Mac and `phone-before`,
`phone-first`, `phone-final`, `review-first`, and `review-final` on iPhone.
The second pass increased the action's contrast and tightened the note spacing.

### 2026-12-11 · Tasks on iPhone

Keep New List beside the section heading, within reach even for long lists.
Show each collection in one line when the widest label and count fit. Otherwise
move all four names below their icons. Compare the local sample captures in
`.build/tasks/{before,first,final}`. Russian exposed mixed rows on the first pass.

### 2026-12-11 · Daily journal on Mac

Reserve the writing column before activity loads so the editor stays put.
Use the evening landscape in the space beside the date. Keep the choice
labels visible and show selection with a checkmark as well as color.
See Apple's [Layout](https://developer.apple.com/design/human-interface-guidelines/layout)
and [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)
guidance. Local sample captures in `.build/review/` compare `before` with `v2`
(English) and `v2dark` (Simplified Chinese). At 1112 × 810 in German, the
first pass wrapped just the energy scale. Compare `edge` and `edge2` to see
how measuring the wider scale keeps the two rows aligned.

### 2026-12-11 · Capture on iPhone and iPad

Keep the title first. A recognized list used to remove a row above the
insertion point. Put list and day controls together above Notes, letting
them wrap independently. Show a recognized detail once. The switch for a
literal title restores the manual controls without editing the source text.
The calendar shares the task editor's optional date grid and marks no day
until one is chosen. See Apple's [Text fields](https://developer.apple.com/design/human-interface-guidelines/text-fields)
and [Pickers](https://developer.apple.com/design/human-interface-guidelines/pickers).
Compare the seeded captures in `.build/capture/{before,first,second,ready}`.
The second pass restores the regular title weight to fit more text and
separates the control labels from their icon tints. On an iPhone SE, a
recognized time put the list below the keyboard. Moving the destination
row above Notes keeps it within reach.

### 2026-12-11 · Daily check-in on iPhone and iPad

Two menus made recording both answers take four taps. A single card with
two rows of pictures takes two taps and keeps the menu for anyone who
prefers words. It costs about one task row at normal phone width. Keep
the reading order of the two answers consecutive for VoiceOver. Follow
Apple’s [button guidance](https://developer.apple.com/design/human-interface-guidelines/buttons)
and [accessibility guidance](https://developer.apple.com/design/human-interface-guidelines/accessibility)
with at least 44 points per touch target. Compare the sample journal in
`.build/daybook/before` and `.build/daybook/v1`. The first pass gave both
empty answers a prominent Add action. The second gives them quieter text,
measures the full set of words before arranging the rows and separates
the saved indicator from the editable fields. At midnight a simulator run
lost the insertion point in Wins when the journal switched dates. Keep
the active entry editable on its original day while Today moves on. An
idle journal still follows the day change.

### 2026-12-12 · Acting on a task from its detail

On the 420-point phone the tab bar covered the action labels on a sample
task with five fields and an assistant reply. Opening the reminder composer
also left its choices below the bar. In the first pass, moving the actions
under the title made them visible but the rounded list mask cut off the
first letter and part of the status. Inset the title, let the status wrap
and keep the overdue date distinct from a neutral planned day. The final
layout also places a prerequisite before the fields so the reason Start
is disabled and the next step are together. A separate notes section keeps
a long note from pushing the actions out of reach.

Keep one prominent status action as in Apple's [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons).
Use [list grouping](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables)
to distinguish actions from fields. Compare the same seeded task via
`lorvex://firsttask` and `lorvex://firsttask/compose/reminder` in a simulator.
`StartedTaskChecklistTests` checks hit targets and ordering, including a
blocked task. The dependency mutation test uses a separate in-memory store
so other UI tests can still open the original Someday task.

### 2026-12-12 · Finding a list from Tasks on iPhone and iPad

1. Searching for the empty Reading list returned no results. Put matching
   destinations above individual tasks. An exact name wins over partial
   names and descriptions. Keep the list tile, chevron and capture action.
   A task retains its completion control. Group results by status so a
   completed task can be found without remembering its previous list.
2. In the first pass, a work tag looked like the name of the Work list.
   Prefix tags with # during search and emphasize matching words in titles
   and descriptions. Exclude raw icon and color values. Let the list header
   expand and collapse a long set so tasks stay within reach.

Follow Apple's [Searching](https://developer.apple.com/design/human-interface-guidelines/searching)
and [Search fields](https://developer.apple.com/design/human-interface-guidelines/search-fields)
guidance. Compare local captures under `.build/find/before`, `.build/find/snap1`
and `.build/find/final`. Reproduce with the sample data by typing “read”,
“reading” and “dentist” in the Tasks search field. Test returning from a
result with the native keyboard as well as launching into a seeded query.

### 2026-12-12 · Reviewing a changed deadline on Mac

Put the existing task's title, list and the reason above the comparison.
Show the previous date, a directional arrow and the proposed date in
reading order. The latter gets emphasis. A stable work block stays
underneath, including its time. The action names the one field it edits.

1. The first light render used orange for the entire warning about a plan
   scheduled after the new due date. It was harder to read than the
   secondary text immediately above it.
2. Reserve orange for the filled warning triangle. Use primary ink for
   the conflict and keep the action below the comparison. Include the
   year outside the current year. Leave a neighboring new-task proposal
   compact, with its distinct Add action.

3. A second connection changed the task while the sheet was open. The
   first stale notice sat above the next valid suggestion. Keep the
   expired title with the notice so it cannot be mistaken for a warning
   about the next item. Exercised both the normal and stale actions by
   dispatching clicks inside the test window with an isolated database.

Checked the 540 × 520 pt sheet with a Tuesday cutoff, a Wednesday work
block and a second undated suggestion. Compared English and Simplified
Chinese in light and dark. See Apple's [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons.md)
and [Feedback](https://developer.apple.com/design/human-interface-guidelines/feedback.md)
guidance, consulted 2026-12-12.

### 2026-12-12 · When a pending suggestion changes on Mac

Keep the same place in the review list. Put “Updated” beside the
explanation so a change is clear without creating another unread item.
A replacement gets its own decision. Never copy a person's unsaved
changes to a different proposal on their behalf.

1. In the first render, a notice above the list could refer to the new
   suggestion or to the person's unfinished edit. A heading alone did
   not explain which one had expired.
2. Group the notice with the old title, notes and Close in a single
   inset. Those words can be selected and copied until the sheet closes.
   Keep the revised suggestion on the regular list background with its
   own controls. Disable Done while a decision is being saved.

Checked the 540 × 520 pt sheet in English and Simplified Chinese, light
and dark, with synthetic proposals and an injected unsaved edit. See
Apple's [Feedback](https://developer.apple.com/design/human-interface-guidelines/feedback.md)
guidance, consulted 2026-12-12.

### 2026-12-12 · Inspecting an assistant edit on Mac

From a task, open the most recent edit for that task. From Settings,
let the person choose a task before revealing previous values. Use the
task's current title and the local timestamp. Only one comparison is
open. Reserve a consistent column on each side of the arrow for earlier
and assistant values. Notes wrap in place.

1. The first render gave the historical priority the same weight as a
   later manual correction. Dim the pair that will stay untouched and
   keep the actual current value in primary ink with a lock and words.
2. In the second render a changed date, time block, length and later
   priority fit together in a 570 × 480 pt sheet. Keep Undo below the
   comparison. Replace it with the outcome, leaving locked fields visible.
   A stale review loses its action and the refresh button stays in place.

Checked English and Simplified Chinese in light and dark appearances,
including a cross-day reschedule. Exercised successful and stale restores
with isolated records. See Apple's [Undo and redo](https://developer.apple.com/design/human-interface-guidelines/undo-and-redo.md)
and [Disclosure controls](https://developer.apple.com/design/human-interface-guidelines/disclosure-controls.md)
guidance, consulted 2026-12-12.

### 2026-12-12 · Reviewing assistant drafts on Mac

One quiet entry below today's commitments or below Quick Add in All Tasks
opens the same sheet. Keep it absent in scoped lists, search and an empty
queue. The list is stable while someone compares suggestions. No checkbox
to complete a draft, no notification and no default Return shortcut to add.

1. In the first render, a Wednesday series repeated the date twice, the
   explanation outweighed the title and a separate edit link took an extra
   line. Give the action title the strongest weight. Show the first date
   once when the repeat anchor and planned day coincide. Keep the weekly
   cadence and any reminders visible. A pencil sits beside simple titles.
2. In the expanded render the action appeared twice and the date stepper
   competed with Clear. Turn the title itself into the editor. Reuse the
   task date chip and keep the first occurrence visible while repeating.
   Show the actual checklist before Add. Keep Cancel and Add together
   below the content so the person sees what they are committing to.

Checked in a 540 × 520 pt sheet in both appearances with a future series,
a deadline and an undated task. See Apple's [Disclosure controls](https://developer.apple.com/design/human-interface-guidelines/disclosure-controls.md),
[Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons.md) and
[Generative AI](https://developer.apple.com/design/human-interface-guidelines/generative-ai.md)
guidance, consulted 2026-12-12.

### 2026-12-12 · Opening a date in the weekly journal

1. The weekly chart followed every journal entry. A quiet week hid all
   seven links. Put the dates before the entries and derive their range
   from the visible week even while the count query runs. Use a separate
   labelled dot for a journal entry. A person can write without checking
   off tasks, and can check off tasks without writing.
2. First renders showed the chart key squeezing the title into fragments at
   the largest Dynamic Type size. At accessibility sizes put the seven
   rows and their key behind a disclosure so a reader can go straight to
   the journal. In the horizontal strip keep the highlight around today
   the same size across month boundaries. Format the number of the day in
   the user's calendar, keeping the full spoken date for VoiceOver.

Check the quiet week, dated links and large text with
`ReviewRecentDayTests`. See Apple's [Charts](https://developer.apple.com/design/human-interface-guidelines/charts.md)
and [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility.md).

### 2026-12-12 · Undoing schedule changes

1. Applying a suggestion or clearing times changes several tasks at once.
   Offer one undo for the batch. On the phone the sheet covers the tab bar,
   so show the same action inside the sheet. Closing it keeps the remaining
   time to undo on Today. On Mac, register the inverse during the system
   undo callback so Redo is immediately available.
2. The largest Dynamic Type preview showed an intact Undo button but cut
   off the first line of Suggest Times above the schedule. Let the title
   wrap beside its symbol, align on the first baseline, and make the
   entire row tappable. Check both the standard clear confirmation and
   the largest text after saving in `TodayScheduleButtonTests`.

Only restore planned dates and times this operation changed and that
still match its result. Later rescheduling wins. See Apple's
[Undo and redo](https://developer.apple.com/design/human-interface-guidelines/undo-and-redo.md).

### 2026-12-12 · Deciding on suggested times

1. The half sheet offered Done, Dismiss, Use These Times and a menu for
   clearing saved times. At the largest text size its introduction filled
   the screen. Expand the iPhone sheet when the preview starts. Keep Dismiss
   in the header and acceptance at the bottom of the mobile schedule. Show
   the saved schedule below for comparison. Clearing belongs outside preview.
2. A day with 14 unplaced tasks hid the move action under repeated labels.
   Show the count above the timeline and disclose the names as one group.
   With no placements show that group immediately and omit acceptance.
   Use the row separator because a standalone divider became a vertical
   line in a list cell.
3. Wrapping the full title between two columns still left long titles
   touching the next row. Stack the clock and duration on the leading edge.
   Align the marker with the first line. At large sizes put both time fields
   above the title. Keep the saved timeline's compact layout.

Checked Apple's [Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets.md),
[Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)
and [Disclosure controls](https://developer.apple.com/design/human-interface-guidelines/disclosure-controls).
Reproduce with the sample and stress fixtures, the suggested-times preview
and the 11:20 preview clock. Compare local captures in `.build/plan/before`,
`.build/plan/build1`, `.build/plan/build2` and `.build/plan/final`.
Run `TodayScheduleButtonTests` for the scroll and confirmation path and
`DayTimesRemainderTests` for write failures and edits after preview.

### 2026-12-12 · Reading the habit list on iPhone and iPad

1. Keep the user's order and put totals above the rows. Each habit counts
   once, under the period its ring measures. Hide totals during search and
   selection. For a weekly quota, one segment represents a credited day.
   A check inside a partly filled ring means the person logged today and
   can undo it. A full green ring means the period is complete.
2. The first header inherited a muted section color twice. Give counts
   primary contrast and use the same ink for cues and period labels as for
   small task metadata. Align counts in a second column when the periods
   need separate lines. At accessibility sizes give the icon's space to
   the name and let it wrap without a line limit.
3. Test all three periods together at the largest accessibility size.
   The first grid overlapped the navigation title and first habit in a
   section header. Let the summary take its intrinsic height and stack
   separate rows with trailing counts when the single line does not fit.

Checked Apple's [Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables)
and [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)
guidance. Open `lorvex://tab/habits` with sample data, then add the stress
fixture for all three periods. Compare `.build/habitlist/buildbefore`,
`.build/habitlist/build1` and `.build/habitlist/final`. Run `HabitCatalogTests`
to check both directions of a tap and entry into selection mode.

### 2026-12-12 · Correcting a habit on iPhone and iPad

1. Opening a habit should answer “Did I log yesterday?” before asking for
   a change. A tap selects one of seven dates. Only the actions below it
   write a record. Use the habit's icon and name to identify the page and
   keep Edit beside them. Group streaks and the milestone below the actions.
   Weekly and monthly summaries still show longer runs of periods.
2. The first pass crowded the date labels at large text sizes. Give each
   date at least 44 points, switch to a date menu where the row cannot fit,
   and move the cue below the actions at accessibility sizes. Show a mark
   for completion, a partial ring for a tally and a distinct skip symbol.
   The minus button always removes one, even after lowering a goal.

Use Apple's [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)
and [Steppers](https://developer.apple.com/design/human-interface-guidelines/steppers)
guidance. Compare the sample habit at `lorvex://firsthabit` in the local
captures under `.build/habits/before`, `.build/habits/build1` and
`.build/habits/final`. Reproduce both corrections with `HabitDayTests`.

### 2026-12-12 · Reading habit progress on Mac and mobile

A percentage needs a denominator. Pair it with a quieter count of credited
and scheduled check-ins. One day checked off yesterday and an open day
today should read “50% 1/2” even when the habit was created today. With
nothing due, use a dash. At narrow widths, let the count move under the
percentage on Mac and let the stat move below its label on mobile.

The first mobile pass exposed the same accessibility identifier for
progress, milestones and history. Keep separate readings inside the group.
A new habit already says it has no completions. Reveal the heatmap when
a check-in or skip first gives it something to show. Reproduce with
`HabitDayTests` and `HabitDetailActionsLayoutTests` at 230, 300 and 400
points on Mac.

The Add Reminder row is the whole target even before the first reminder.
Keep Archive and Delete below the content, visually secondary with neutral
and destructive tints. Give both at least 44 points of tappable height and
stack them when their labels need the width. Check the bottom of the page
with the `habit-detail-end` accessibility audit and the reminder editor test.

### 2026-12-14 · Checking a capture before saving

Keep the sentence at the same starting point as it gains a date or a list.
Show recognized details below it with a symbol and a label. Keep the saved
title behind a disclosure so a long sentence appears only once while typing.
Use the same disclosure for a paste, with one numbered result per task.
Include inherited days and lists so someone can check where each line will
land. Keeping the original wording must leave the insertion field intact.

The first keyboard pass exposed a missing destination on plain pasted
lines. The second grouped the preview and the literal title option and
checked the defaults against the tasks written by Capture. Repeat with
the keyboard up, a recurrence, and a long translated label. See Apple's
[Entering data](https://developer.apple.com/design/human-interface-guidelines/entering-data.md)
and [Disclosure controls](https://developer.apple.com/design/human-interface-guidelines/disclosure-controls.md).

### 2026-12-15 · Today and assistant handoffs

The clock describes the schedule. The prominent action belongs to the
person. Keep the original time block in the agenda when the assistant
holds it, and choose the current personal action from the remaining work.
Check the featured task by ID so it cannot appear twice or displace the
wrong row. After a return, opening details preserves the task's status.

On mobile, put the assistant's context before the property list on a
returned task. The first pass stacked two handoff rows above the other
actions. Keep the choices beside each other when they fit and let each
wrap at larger sizes. On Mac the second action is Take Back during the
handoff and Mark as Read once the assistant replies.
Start remains an explicit option in detail with secondary emphasis.

Check the seeded phone at 10:00 and 11:20, then open the returned task.
See Apple's [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons.md)
and [Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables.md).

### 2026-12-15 · Giving an assistant a specific task

A task title names the goal. Instructions can limit the work. Someone
handing over "Book a table" may only want a shortlist, with no booking.
The stores previously supplied an empty request even when the person
needed to say this. Leave the row menu quick. In details, show the
task and one optional multiline field. Make it clear that the assistant
must check Lorvex before it sees the handoff.

Keep the request separate from personal notes and the last reply.
Start a follow-up with an empty field to avoid repeating the last order.
Closing the editor without confirming writes nothing. If another device
has already changed the handoff, keep the draft available to copy.
The simulator's keyboard raised a two-height sheet to full screen,
leaving most of the editor blank. Give the keyboard a single compact
height. At accessibility sizes the editor scrolls at full height with
both choices pinned below. See the Handoff instructions and Large
handoff attachments in TodayScheduleButtonTests. The Mac sheet was
rendered offscreen in both appearances. Keep the row shortcut unless
a mistaken or underspecified handoff shows the need for another step.

### 2026-12-15 · Following a suggestion into a saved task on Mac

1. The review of two studio suggestions took 520 pt, even though the
   decisions occupied only the top part of the sheet. A recurring offer
   hid the work in its checklist until the editor opened. Fit the sheet to
   its contents up to 520 pt, show a short checklist preview, and keep
   editing and comparison in the scrollable area.
2. Accepting next week's task left nothing in Today to open. Keep the
   latest accepted task and its destination together, with the other
   tasks added in this review in a menu. The first compact design dimmed
   the destination twice and squeezed the title beside Open Task. Give
   the title more room with a chevron in the workspace. Keep the explicit
   verb in the sheet. Open the inspector only on request and read the task
   again by ID. A decline or deadline update creates no new link.

The review belongs to the window that opened it. It keeps the same rows
while the store refreshes after a decision. Reuse the discard alert for
opening a task with unfinished edits. After the last decision, return to
the workspace automatically. Closing the confirmation, leaving the
workspace or starting a new review clears these links.

Run `MacSuggestionJourneyTests` with `LORVEX_REVIEW_CAPTURES` set to an
empty directory to inspect the offers, editor, acceptance and compact
confirmation in light and dark appearances. These runs use offscreen
panels and in-memory data. See Apple's [Feedback](https://developer.apple.com/design/human-interface-guidelines/feedback.md)
and [Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets.md).

### 2026-12-15 · Following a suggestion into a saved task on iPhone and iPad

The first weekly task could disappear from view as soon as the next
suggestion opened. Show what was saved above the next offer. One tap
opens that task, or the list of tasks added together. Ask before dropping
unfinished edits and offer an explicit Cancel. When the sheet closes
normally, start the existing save confirmation in the originating tab.
Only a committed creation with a local task ID belongs in this list.
Changing a deadline, declining or waiting on another device adds nothing.

Moving between short and detailed offers used to move the decision under
the person's finger. Keep actions at the bottom when they fit. For a
comparison, a short viewport or accessibility text sizes, follow the
content with the actions so the person can read the details first.

In `SuggestionReviewTests`, accept a weekly task, edit the next offer and
cancel opening the saved one. Check the draft, then discard and verify the
task that opens. At the largest text size, add two tasks, close the sheet
and open both from the confirmation. Exercise the offline retry separately
with the simulated shared queue.

### 2026-12-15 · Opening Calendar and Review on Mac

A person moving the pointer toward Week should find it in the same place
from the first frame. The search field and period navigation share the
space on either side. Measure the localized mode control once per window,
reserve its click area on both sides, and fit both neighbours to the
current split before the toolbar appears. The principal item positions the
control inside that area before drawing. Its position can follow an actual
window resize without sending a second offset through SwiftUI.

In an isolated window, Calendar initially moved 6 pt between samples and
Review moved 2.5 pt. After narrowing the window in Tasks, Calendar first
appeared 66 pt from its final position. Pre-sizing the neighbours alone
removed the large jump but left a small correction visible. Check both
the first visit and a return with the inspector previously open. Compare
the navigation, mode and search frames against their settled positions
with `LORVEX_TEST_WORKSPACE_TOOLBAR=1` and the
`WorkspaceToolbarGeometryTests` filter. Inspect a burst of real window
captures with the `enter-calendar` and `enter-reviews` scenarios too.

### 2026-12-15 · Opening details in a tiled Mac window

Keep the frame the person chose. Below 1320 points, let a detail panel
take the sidebar’s place. Restore the sidebar when the panel closes or
the window becomes wide enough, unless the person hid it themselves.
In Calendar, move the four date controls beside the heading when their
128-point group would fall into toolbar overflow. Keep them together
as the date changes, including across New Year.

Run the Calendar tour at 1000×600 on a wide display. Compare the window
frames before, during and after inspecting a meeting. Verify the same
width at every stop, the sidebar’s return, and visible date controls
alongside the mode picker and search. Repeat at 1440 with both columns.

### 2026-12-15 · Leaving an inspector on Mac

When someone changes workspaces or lists, the next page should arrive
at the width they will use. A panel with nothing left to show should
disappear in the same change as its subject. Never keep a deleted entry
open for the sake of a transition.

When someone closes the detail itself, keep its content visible but
inactive until the column slides away. Apply the same rule when the
sidebar takes its place on a narrow display. Let Reduce Motion govern
these transitions.

A sidebar pick during an inspector transition highlights immediately.
Keep the old workspace mounted until AppKit has released the split
constraints, then open only the last destination picked.

Run the `workspace`, `workspace-rapid`, `close`, `close-habit` and `sidebar` scenarios of
`script/ui_slide_capture_macos.sh` with seeded data. In each burst,
look for the destination toolbar at the right edge on arrival and
for visible detail during an explicit close. Compare the native column
widths in `navigationRemovesTheInspectorInOneStep` with
`LORVEX_TEST_WORKSPACE_TOOLBAR=1`.

### 2026-12-15 · Editing without disturbing the page on Mac

A keystroke should reach the field and its save timer without rebuilding
the inspector or the journal’s date controls. Keep the timer in its own
view modifier. Read only the relevant fields of the draft and publish
changes to search results independently of the Memory composer.

In task detail, leaving a note saves it. A new checklist step has a
separate confirmation action. Keep unsubmitted text with its task in
this window until the person adds or erases it, including on a return
after closing the inspector. Never add it to another task. Discard this
temporary text when the workspace database is replaced. Picker dates
remembered while a field is off also belong to just that task.

From `apps/apple`, run
`LORVEX_EDITOR_BENCH=1 script/verify_swift.sh --no-parallel --filter mountedEditorAutosave`.
The check mounts each editor in a separate offscreen window and changes
its draft 32 times. Verify the original content during the burst and the
complete text in the database after the pause. Count evaluations of
`TaskDetailView.body` and `ReviewsWorkspaceView.body` between the start
and end markers with SwiftUI Instruments or a temporary trace. This
measures page invalidation during input. The editor itself still updates
and the save can update the page once typing stops.

### 2026-12-15 · Seeing a busy day in Mac Calendar

Day and Week show a small grip only when dragging can change the number
of rows. Leave the whole divider available to the pointer. The grip uses
the space already reserved at the edge so the first hour stays in place.
Double-clicking restores three rows. The slider remains the VoiceOver
alternative.

The +N button is for reading what didn't fit. Keep its date above the
list, distinguish events from tasks by shape, and let the names wrap.
Short lists should end after the last item. On a busy day scroll just
the entries, keeping the day in view.

From `apps/apple`, run `LORVEX_TEST_CALENDAR_STRIP=1 script/verify_swift.sh --filter 'Calendar(AllDay|WeekGridGutter)'`.
The pointer check sends events to an isolated Mac window. Compare both
the stored setting and the top of the time grid. A binding that records
a change without redrawing the grid would otherwise pass.

### 2026-12-15 · A tall Mac window

- A 900 pt display simulation opened at 1000 pt. The outer scene repeated
  the two-column width even when the split had already lowered its floor.
  Let the split own the width once the display is known. Fit an oversized
  window when moving to a narrower display. Keep the height and the existing
  policy for replacing the sidebar with an inspector.
- With the window at 900 pt, two side panels left only about 42 pt per day
  in Week. Put Unplanned Tasks below the grid when space is tight, leaving
  about 88 pt per day. Keep its count by its title, put search on the same
  line, and point the toolbar symbol to the actual edge. Leave at least
  400 pt for Calendar. In a wider workspace or a short detached window the
  list stays on the side. Day can use the side sooner than Week or Month.
- At 840 pt the Chinese week label lost its middle. Move the complete
  period below the title earlier, at a fixed threshold for the controls.
  Stepping between weeks must never change which layout is used.

From `apps/apple`, run `script/ui_tour_macos.sh light .build/portrait` with
`LORVEX_TOUR_EXTRA_ARGS="-uiPreviewBehindDesktop -uiPreviewCalendarOnly -uiPreviewWindowSize 900x1100 -uiPreviewScreenWidth 900"`.
Compare `calendar-rail`, `calendar-rail-event` and `calendar-rail-restored`.
Repeat in dark appearance at 840 pt with `-lorvexSeedStressData -AppleLanguages (zh-Hans)`.
Use 1180 × 720 without a screen override for the side placement. Check the
logged frame separately from the layout rect. On the development Mac the
600 pt content floor included another 52 pt of toolbar in the window frame.

### 2026-12-15 · Scrolling past the pointer on Mac

In All Tasks, a stationary pointer can cross many rows while the list
scrolls. Keep the highlight when fingers rest on the trackpad. Once
the list moves, hide the pointer highlight and hover-only actions until
motion ends, including momentum and animated jumps. Highlight only the
row the pointer lands on. Leaving the list clears that target. Selection,
keyboard focus and the space reserved for actions stay in place.

Profile a long list in SwiftUI Instruments. Move the pointer repeatedly
across the same six rows without scrolling. Hover alone should cause no
`LorvexTaskRow.body` updates. Then scroll down and back with the pointer
over the list and again outside it. With multiple tasks selected, check
that the batch controls stay quiet during motion and respond on landing.
Try a reversal before momentum ends and switch workspaces mid-scroll.
Check the separate Start and Defer buttons on Today. `TaskListHoverTests`
exercises the event sequence. The offscreen `LORVEX_SCROLL_BENCH=1` run
of `TaskScrollBenchmarks` exercises scrolling without a pointer. Use it
as a separate baseline.

### 2026-12-15 · Keep the reader’s place during refresh

While scrolling All Tasks, a change to the Today briefing should leave task
rows alone. Update the time label when a task moves and its blocked state
when a dependency changes. The same offscreen benchmark also publishes a
new briefing every fourth scroll step. Compare the work on those steps
separately from ordinary scrolling. These timings measure synchronous work
in the test window and do not measure display frame rate.

In a list with more than 500 tasks, load the next page and select its last
row. Refresh without changing the filter. Keep the expanded pages and the
selection if the task still matches. Repeat with a new item inserted above
the page boundary while loading more. Each task should appear once in
its section. A different list, search, sort or priority starts at page one.

### 2026-12-15 · The first scroll in All Tasks on Mac

The unfiltered overview shows up to ten open tasks followed by the
Backlog, Later and History controls. Measure this short page when it
opens so the scroll thumb keeps its size as the last rows come into view.
Keep the same container when a section opens. Create its rows on demand.
Single lists, filters and searches can start with hundreds of open tasks
and still need on-demand layout from the first row.

Use a short window and a mix of one- and two-line titles. Scroll to History
and back, then expand Backlog and use End, Up, Home and Return. The task
that opens should match the focused row even across the section boundary.
Compare the preview and expanded runs of `TaskScrollBenchmarks` and check
initial layout cost alongside scroll times. Only the collapsed preview
has a known height throughout the first pass.

### 2026-12-15 · Keep the same task in view on refresh

After scrolling partway into All Tasks, a new task above the visible ones
moved the text by a full row. In a 700 × 390 pt offscreen Mac window a
65 pt insertion moved the reading area down 65 pt in the folded preview.
Within a long section, let the lazy stack keep the text still as SwiftUI
refines its height estimate.

In the preview, track the first visible task that survives the update
and measure how far it moved. A scroll position bound to an ID alone
did not hold the measured stack still. Correcting the offset alone worked on
instant updates but missed animated ones. Apply a change to the leading
rows in one step so their movement and the offset correction coincide.
An update further down the list can still animate. At the top show the
new task. A reorder or width change should not pull the list to a new row.

Run `TaskScrollBenchmarks.readingPosition` with `LORVEX_SCROLL_BENCH=1`.
It changes the in-memory task array using the workspace row animation and
also checks the instant update. The visible title band matched the original
after insertion and removal in both previews, the expanded queue and a
single list. Save the windows with `LORVEX_TEST_TASK_ROW_CAPTURES` for
inspection. This checks settled positions, not live sync or frame pacing.

### 2026-12-15 · Scrolling and keyboard focus on Mac

When a trackpad scrolls past a task, keep the keyboard focus where the
person left it. Only a keyboard jump needs to track its destination as
the row enters the viewport. In the folded preview, remember which tasks
precede and include the first visible row for the next change to the task
order. Crossing a row boundary alone should leave the stack untouched.

Run the offscreen scroll and keyboard checks serially with
`LORVEX_TEST_TASK_NAVIGATION_FOCUS=1 LORVEX_SCROLL_BENCH=1 bash script/verify_swift.sh --no-parallel --filter 'macTaskNavigationFocusFollowsSelection|TaskScrollBenchmarks'`.
Scroll back and forth before inserting a task. Check reading position
after both insertion and removal. Compare the folded preview and expanded
Backlog separately. On a Mac, also scroll under the pointer with a trackpad,
then use End, Up, Home and Return to open the focused task.

### 2026-12-15 · Scrolling past the tenth task on Mac

The first ten tasks and the rows under Backlog are one queue. A task
planned for today keeps its clock range on either side of the fold.
Read the time when the row is built. When the day advances the row
can show its duration again.

On a fast scroll each new row used to build an invisible batch button.
Reserve the space so entering a batch leaves the text in place. Build
the controls when there is a batch, when Today has actions or when a
keyboard or assistive technology needs them. Keep that decision in the
overlay. See Apple’s [keyboard navigation setting](https://developer.apple.com/documentation/appkit/nsapplication/isfullkeyboardaccessenabled)
and [assistive technology environment](https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilityenabled).

Run the scroll and focus checks above. In the expanded queue, compare
the cost of a 108 pt step with 120 mixed-length tasks. Select two tasks,
click a trailing check and verify the inspector stays closed. Check
the time and estimate in both places with `MacTaskRowSurfaceTests`.
When testing with Keyboard navigation enabled, Tab to the trailing
button and press Space. Repeat after leaving a batch.

### 2026-12-15 · Finding and editing a memory

The original Mac list ran across the window. Each date took a line of its
own and looked like part of the note. Give the title, note and editor a
common reading width. Reserve the date’s place for Edit and Delete on
hover. Keep the title, excerpt and row height still under the pointer.

In the first 1320 × 780 capture the subtitle’s unconstrained height pushed
the header and part of the sidebar behind the toolbar. Bound the subtitle
to three lines. At 1000 × 680 the orange editing strip read as a warning
and put Cancel far from Update. Keep the original name above the fields,
mark its row and put both controls under the text. Update becomes available
when the name or content changes.

Run the Mac tour with `-uiPreviewBehindDesktop -uiPreviewMemoryOnly`.
Inspect the list, a search that matches beyond 4096 characters and the
editor. Repeat in dark appearance and Simplified Chinese. The excerpt and
VoiceOver label should explain the match in its original spelling. On
iPhone and iPad, check the same query in the Memory catalog. Clear the
search and verify that the start of the note returns.

### 2026-12-15 · Finding a task just added on Mac

1. A task for tomorrow disappears from Today as soon as Return clears
   the field. Filters, folded sections and an explicit list can hide a
   successful save too. Use the shortcut’s space for a checkmark and
   the actual destination. Keep focus and scroll position. The next
   keystroke retires the confirmation. Local comparison images are under
   `.build/form/quick-receipt/trial` at 304 and 610 pt.
2. The list alone looked like a destination picker. Show the saved title
   beside the list when both fit. Retain the full details in the help
   text and speak the save confirmation. In dark appearance the extra
   secondary tint made the list name hard to read. Use weight to separate
   the title and destination at the same contrast. Compare `round2` and
   `key` in the same folder. Set `LORVEX_RECEIPT_CAPTURES` to an output
   directory when running `MacCaptureReceiptTests` to repeat the captures.

Open the confirmation to inspect the task without clearing a filter or
changing the active day. A separate list window has no inspector, so a row
or a confirmation opens an editor sheet owned by that window. Close it
and check both the changed row and the draft left in the main window.

### 2026-12-15 · Returning to a list after saving on iPhone

The save confirmation covered a list row for eight seconds, even after
following the list into its tasks. Let a tap on the trailing close control
or a deliberate swipe down clear just the confirmation. Keep the task,
the current scroll position and any separate Undo. Open still leads to
the saved task or batch. VoiceOver reads the destination before Open and
keeps the confirmation available until the user acts.

The first capture left a wide gap above the tab bar. At the largest text
size the close symbol grew almost as tall as its touch target. Place the
card nearer the bar, keep both targets at least 44 pt across and let the
text grow independently of the symbol. Check the standard and largest
text sizes with `TaskPlanningTests` on an iPhone. Swipe from Open and
verify the same row stays in place. Check the spoken order and timeout
with `CaptureVoiceOverTests`.

### 2026-12-15 · Reading and selecting tasks on a narrow iPhone

1. On the 390 pt iPhone 17e at the largest accessibility size the first
   stress task took ten lines and pushed its deadline below the tab bar.
   Removing the trailing spacer and bounding the icon column took the title
   down to seven lines. In the first pass the circle sat above the text
   and the overdue label broke “ago” into two pieces. Center the control on
   the first line and keep ordinary spaces in large text. Preserve the gap
   between Complete and the task link. At XXXL the same title fits in
   three lines. Use the same leading edge in selection mode.
2. The first batch layout left too little reading room for the task. In
   German the count was clipped and two rows of icons and labels took
   nearly half the screen. Keep the count inline at accessibility sizes.
   From XXL use two rows of text actions with independent heights. The
   second pass needed more height below the divider for “Wieder öffnen”.
   Tomorrow names the day the action actually uses. Check the four labels
   in English, German and Simplified Chinese. Compare the local simulator
   captures in `.build/form/mobile-rows` from `batch-before` to `last`.

Open All Tasks with sample and stress data. The initial screen waits
for results before showing an empty state. Replace loading placeholders
in place so they don't fade over real tasks. Keep the exit animation
when completing a task. Run `TaskPlanningTests` for the title width,
hit areas, batch actions, opening a selected task after leaving batch
mode and keeping the first row still while clearing a save confirmation.

### 2026-12-15 · Searching within a collection on iPhone

On a populated list, an unmatched term showed “No Open Tasks” and
an invitation to create one. The large title touched the screen edge.
It still counted a hidden selection, with Complete, Tomorrow and List
available below it.

Keep the search field at the top. Name the collection above the matches.
Show the number of results there, or the selection count once a person
selects a match. Quote a missed query in the same search row as the Tasks
home. Reserve the collection's empty message for unfiltered browsing.
Offer a retry when a read fails. On iPad the right pane keeps its width
and only prompts for a task when a row can actually open details.

A selection belongs to one search. Changing or clearing the term clears
the selection immediately, even before the search runs. Trimming spaces,
paging and refreshing the same query keep selections that still belong.
See the iPhone simulator attachments in `TaskPlanningTests` for
`testChangingSearchDoesNotLeaveHiddenTasksSelected` and
`testAllTasksHasAVisibleSearchControl`.

### 2026-12-15 · Selecting habits and memories on iPhone and iPad

A person could check a habit, search for another, then reset or delete both
while seeing only one. Memory deletion had the same risk. Keep the search
entry visible and apply the Tasks rule above. A changed query releases the
batch. An edit or sync can also remove a match, so resolve the count and
every action against the current results. An open detail on iPad is
independent of these checkmarks.

In selection mode the leading circle selects the row. Show a kept habit
with a small check at the trailing edge. The normal tap-to-log ring
returns on Done. Bring in actions with the first checkmark and retire
them with the last. Use the same symbol-over-label layout as Tasks so
Complete fits on a phone. Name the item before deletion, or show the
count and up to three titles for a group. Keep the confirmation anchored
to Delete. Exercise both catalogs in `CatalogBatchSearchTests`.

### 2026-12-15 · Opening Today on a phone

At 10:00 a proposed deadline for a different day occupied a full card
before the task already on the clock. At 15:40 the morning routine
still came before every task. At 07:45 that same routine was useful.

Keep pending decisions beside the briefing. See the preview below. Keep a current task, its next appointment
and the remaining work together. A routine can lead when it has steps
on the day, the clock is in its two-hour window and no task has the
primary action. Keep other habits below work. Keep the task pane in
landscape and the list at accessibility sizes work-first.

With the same sample day on a 390 pt iPhone simulator, all three
afternoon task titles fit above the tab bar. Morning and evening still
open on their steps. The last check-in and its undo stay in place.
See the local captures in `.build/day264/{before,after,zh}` and
`TodayScheduleButtonTests`. Revisit the order if someone misses a
pending decision or has to scroll past unrelated work during a routine.

### Previewing the next assistant decision

Keep the actual task on the clock prominent. On Today, share the briefing’s
marker and put one link directly below the text, even on a busy Mac day.
Show the number waiting and the first title. Fit the repeat pattern or
deadline action when there is room. Tasks opens the same decision with
its own marker. No pending decisions means no entry. The mobile preview
uses development fixtures. Pending suggestions still live on the source Mac.

The first draft reused a separate row from Tasks, duplicating the briefing
marker on Mac. A compact link keeps the action alongside its context and
lets a reader distinguish a weekly commitment before opening the sheet.
A tap always opens review. Only the editor can commit a change from here.

## 8. The calm page grammar

Today, and the pages built after it, compose from a small grammar instead of
stacked cards. The parts live in `Sources/LorvexCore/Support/LorvexCalmComponents.swift`
and are presentational: callers pass localized strings and actions, so macOS,
iPhone, and iPad share them with their own copy tables.

| Part | What it is | Component |
|---|---|---|
| Ground | the page background itself; the header, briefing, and wells sit directly on it | — |
| Task list | every task the day holds, in one list with no section headers; its facts line starts with Started, Blocked or the hand-off marker and goes on with a timed task's time, how often it was pushed and its deadline, and the current task leads with a heavier title | `LorvexTaskRow` (macOS), `MobileActionTaskRow` (iOS), `LorvexTaskRowChip` |
| Labels | a row's estimate and tags on one line; the last ones drop whole when the line runs out of room, never cut to "w…" | `LorvexWholeLabelsLine` |
| Ring | a task's circle grown into a timer; it fills as a running time passes, and is also the Done control (the menu bar panel, the task detail) | `LorvexTaskRing` |
| Well | one question for the user with one verb: today is overbooked ("Move to Tomorrow"), or suggested times wait ("Use These Times"); the button moves under the words where they would not fit beside it | `LorvexDecisionWell` |
| Timeline row | the day as rows in a schedule pane: a time, a marker (a task's circle, a hold's thin bar), a title, a quiet duration; the lead task's row tinted; a red marker where the clock sits | `LorvexTimelineRow`, `LorvexTimelineNowMarker` |
| Label | a quiet group label on the ground in the secondary style, with an optional trailing note | `LorvexPageLabel` |
| Current work | one high-contrast action aligned with the task title, with a separate target for the next appointment | `LorvexWorkButtonStyle` |
| Sky | the time-of-day wash; the sun arc takes the list's place on an empty day | `LorvexDayHeading`, `LorvexSkyWash`, `LorvexSunArc` |

Use `SerifVoice.pageSentence` for the opening date on Today and the
opening sentence on Review. Keep task titles, dates within rows, and
user-written notes in the system face. Section titles use
`Typography.listSection`. A longer briefing uses `Typography.briefing`
with a sparkles glyph so that the paragraphs stay readable.
`SerifVoice.assistantSecondary` (serif
italic) marks a reason the product inferred wherever it appears, such as a
proposed schedule's rationale. Text enters the serif voice through
`Text(_:serifVoice:)`, which on macOS sets a string's Chinese runs in Songti:
New York's own fallback to Songti lays the full-width marks out one and a half
ems wide, so a Chinese sentence would read as if a space followed every stop.
Chinese stays upright where the Latin aside leans. Keep generated sentences
visually distinct from user text. Counts are numerals on every page,
"1 task" as well as "6 new tasks
came in", so Today's facts line and a review's sentence count the same way.

Keep the time under Today's date easy to check. Pair the task count with
its estimate in one disclosure. Leave the calendar count on the page,
outside the button. Try a shorter event count before moving it to a new
line. Keep the remaining timed event count in the accessibility label.
A day with no tasks stays plain text.
The [Mac popover](https://developer.apple.com/design/human-interface-guidelines/popovers)
and [iOS sheet](https://developer.apple.com/design/human-interface-guidelines/sheets)
show the same minute total and the same tasks in page order. Put saved
times and handoffs under the title so durations line up for comparison.
Selecting a row closes the breakdown and opens that task. At accessibility
sizes let the duration sit below the task instead.

#### 2026-12-20 · Reading the day before opening the schedule

The phone preview showed three tasks and “about 2 hr of work.” Only two
had a duration. The remaining events took a second line. The first pass
paired the date with the landscape and removed the filled summary button.
In the second pass we enlarged the Mac summary, kept the phone button
44 pt tall without a sticky highlight, and put the next appointment's time
at the trailing edge. At large sizes the time moves under the title. See
[Typography](https://developer.apple.com/design/human-interface-guidelines/typography)
and [Disclosure controls](https://developer.apple.com/design/human-interface-guidelines/disclosure-controls).

When the heading includes a duration, use the sum shown in the breakdown.
Append + if personal work has no time or estimate. Explain the gap with
a count in the breakdown and in the spoken summary. Exclude assistant
work unless a saved block still reserves time. With no known durations,
omit the total. A separate iPad schedule already shows the day to scale.
Use a content-sized form for the breakdown on a regular iPad. A navigation
stack left more than half of the form empty for the three-task sample.
Keep the large sheet for accessibility text and allow long lists to scroll.

Check the path from summary to task and back in `TodayScheduleButtonTests`.
Keep the date readable ahead of the illustration. Revisit the layout if
a longer translation clips a time or pushes an action out of reach.

The day model behind Today is `LorvexCalmToday` (`Sources/LorvexCore/Support`).
It holds Today's whole list in Today's order — started tasks first, then by
priority and due date — picks the lead among them (`TodayLead`: a task whose
saved time contains the clock, else a started task, else the next saved time
today, else none; calendar events are never the lead), and writes the facts line and the overbooked decision
from the same inputs. The page lists the whole thing with no section headers:
an overdue task's due date reads red and a started task carries its own chip,
so each row already says what a header would. Nothing the user or the
assistant put on today is folded away; only Done (on request) and the
assistant's change log (by default) fold, because they are records rather
than work. A task pushed off three or more times carries a "Pushed N times"
chip. The schedule beside the list (a sheet on iPhone) shows calendar
holds and timed tasks. Cancelled occurrences leave the agenda and free time
(`LorvexTodayTimeline.build`). On macOS it is a rail beside the column, the
Calendar's day grid for today (`CalendarGridModel`), 320 to 460 pt wide, with
an all-day strip on a day that has an all-day event; a window too narrow for
a 480 pt column beside it, and Today in a window of its own, move the
schedule into the column as rows above the tasks without a time
(`TodayPageLayout`).

On iPhone and iPad a free day offers **New Task for Today**.
It opens Capture with the planner day selected. The user can
clear it, choose another day or type a date on an individual line. The
global plus still captures an undated task by default. **Choose Existing
Task** appears below the primary action only when there is eligible work.
The two targets keep separate actions so a late picker result never
moves the primary button. Leave a finished day quiet.

Once a task occupies Today, the top bar keeps **Plan** beside Settings.
Use it to add another dated task or bring in work from other lists.
A finished day keeps the same menu without another prompt in the page.
The global Capture action keeps its independent, undated draft.

A tap on a candidate plans it immediately. **Select** switches to
checkmarks for planning several together. Keep the task title primary
and show its list, deadline and estimate below. Count the choices at the
bottom and show a total only when every selected task has an estimate.
Changing the search releases the selection. **Clear** removes the checks.
Cancel leaves the plan unchanged. Save checks eligibility in one write.
The Undo banner covers precisely the changes that committed and yields
to later scheduling edits. Exercise the flow from first launch in
`TodayTaskPickerTests.testKeepPlanningAfterTheFirstTaskAndUndoTogether`.

On Mac, place **Unplanned Tasks** beside the Today entry field. Open the
choices above it, keeping the schedule, the day and the original draft in
place. A checkbox selects work without writing. Show the count and the
known total before committing. Cancel discards the selection. Use the
window's Undo and Redo for the group.

On both platforms the picker only adds work that would join Today.
A started task and a task due today or overdue are already on the day,
even without a planned date. Leave those and tasks held by the assistant
out of the choices. Check again at save, including the logical day.
The Calendar rail still offers undated work for explicit time placement.

Check a free day with and without eligible work. Cancel or swipe away
the untouched sheet and check that the plus still offers No Date. Save
a task through Today and reopen the app to confirm its placement.

After the briefing, the current task offers Start or Continue while the
calendar permits work. Its next appointment opens the event independently
of the task. The current task appears once, leading visual and keyboard
order. Continue opens the task. Future tasks retain their chronological place.
An overlap on the upcoming lead names the event alongside Open Details.

While day hours remain and the day's estimated work exceeds the free
working time left, one well says so ("About 6 hr of work, 4 hr free") and
offers to move the named tasks to tomorrow. With nothing that can move on its
own, it states the fact alone. This is the one decision Today asks about the
shape of the day; nothing else about capacity asks for attention. The
facts line under the date leaves the estimated work out while this well
states it, so the page names the figure once.

Suggested times are a draft until the user answers them. On iPhone they wait
in a well whose button opens the schedule sheet; on iPad they stand in the
schedule pane; on macOS they stand in Today's column above the task list,
beside the rail that shows the saved times, or at the top of the schedule
section when the schedule is in the column. Either way the suggestion is
headed "Suggested Times" and "Use These Times" is its prominent button;
"Dismiss" discards it without changing the day. A saved schedule that shares
the suggestion's pane or column reads "Current Schedule" while the
suggestion waits; the macOS rail, a pane of its own, keeps "Schedule". On every platform the two answers lead the
suggestion (beside its title on macOS), where a long proposal cannot push
them off screen. Tasks that did not fit get "Move to Tomorrow", so a full day
never ends in a dead-end list; it follows the rows that say what did not fit.

The grammar reaches the glances too. The Today widget and the macOS menu bar
panel draw the same lead task with the same ring and, while its time runs,
the same clock line (`WidgetTodayGlance` mirrors `LorvexCalmToday`'s choice of
the lead from the widget snapshot), then the next lines; the panel sets its
sentence in `SerifVoice.panelSentence`, the serif voice one step smaller than
a page.

On macOS a task's set fields are rows in the order a person plans: an icon,
the field's name, its value ("When — Today, 9:45–10:45 AM", "Due — Thursday").
Normal priority is the default and earns no row. Unset fields follow below a
divider. Each action carries the same icon as its saved field, with the
name underneath. A row opens only that field's editor, and every editor
follows the same rules: presets first and "Custom…" last (priority and repeat
are native menus, whose "Custom…" opens the full editor in place); no empty
state, because an editor with nothing set already shows how to add one; no
popover opened from a popover; an opaque window background; and icon-only
controls are `LorvexIconButton`. Day fields share one picker: presets chosen
per field (Planned and Due offer Today, Tomorrow, This Weekend, and Next
Monday; Hide until offers Tomorrow, Next Monday, and Next Month), then a month
calendar of round day cells.

On iPhone and iPad, put the actions for the current task directly under
the title. Start, Defer and Someday share a single row at normal sizes and
each gets its own line at accessibility sizes. Complete remains the prominent
action. At regular widths, put it in the task header so it stays visible
when the iPad tab bar crowds the toolbar. A task that waits on another
puts its prerequisites beside the
disabled action, before planning fields. Resolve those tasks when the detail
opens, even if the rows are off screen. A pending read keeps Start disabled
without announcing a blocker. Read again after a change.

Display the set fields as rows. A long answer sits below its name and
Add Detail offers unset fields. Bring the checklist input or reminder
choices into view on expansion. For a running task, keep its checklist
above notes and planning fields.

Quick-add reads the same words out of the typed line (`LorvexCaptureParser`)
and previews them under the field before Return creates the task. Every
surface names a day through `LorvexDayPhrase`: "today", "tomorrow", or
"yesterday" within a day of the logical today, capitalized only where the word
opens a sentence or stands alone; the weekday within the coming week; a date
beyond, with the year only when it is not this year. A standalone Due row
always names its day, even when it matches the planned day. A deadline that
passed before yesterday says how late it is ("Sep 20 · 9 days late").


## 9. Motion

Every animation takes its timing from `LorvexDesign.Motion`
(`Sources/LorvexCore/Support/LorvexDesign.swift`), passed to the Reduce Motion
helpers (`lorvexAnimated`, `reduceMotionAnimation`, `lorvexAnimation`), which
apply no animation while Reduce Motion is on. A change of the same kind moves at
the same speed on every surface, so the app has one feel instead of a dozen.

| Token | Value | Use |
|---|---|---|
| `quick` | snappy spring, 0.18 s | a control answering a tap in place: a selection, a toggle, a section or "show more" the person opens or closes with its own header or button, a chip or badge appearing, a color or icon chosen, a dial following its stepper, a list taking the order a drag gave it |
| `standard` | snappy spring, 0.25 s | content changing because of an action elsewhere: rows joining, leaving, or moving between a list's sections after a task is completed, deferred, reopened, started, or paused, a composer or field unfolding, a pane, rail, sidebar, inspector, or toast sliding in or out. The helpers' default |
| `page` | snappy spring, 0.35 s | moving between whole pages of content: the iPhone calendar's day, week, and month, the setup steps |
| `fade` | ease-out, 0.14 s | a hover or press highlight: opacity, and the slight scale that goes with it; actions revealed on hover |
| `progress` | ease-in-out, 0.3 s | a ring, bar, or arc filling to a new value; it does not overshoot, so a full bar stays inside its track |
| `pop` | spring, response 0.34, damping 0.55 | the acknowledgment of a completion: a check or ring scaling up |
| `settle` | spring, response 0.3, damping 0.7 | the return from a `pop` |
| `celebrate` | spring, response 0.45, damping 0.6 | a milestone badge arriving; it settles over about a second |
| `shimmer` | linear, 1.4 s, repeating | a loading placeholder's sweep |

A tap's own feedback is `quick` or `pop`; what the tap changes elsewhere on the
screen is `standard`. Apart from the settle of `celebrate`, nothing a person
waits on runs longer than `page`.

One change waits on purpose. A task completed on the Mac's Today shows done in
its row at once, and Today's column stays as it stood at the click until 1.5 s
after the latest completion (`TodayCompletionHold.standardDuration`); the
finished rows then move to Done together with `standard`. A run of
completions therefore moves no row under the pointer, and the move is one
change. With Reduce Motion on, the rows wait the same time and move without
animating.

`script/verify_design_tokens.py` rejects a literal curve (`.snappy`,
`.spring(`, `.easeOut(`, …) passed to an animation helper or built with
`Animation.`, so a new animation picks one of these tokens or adds a token
here.

### 2026-12-15 · Returning to a short All Tasks list

Base the scroll layout on the rows shown. A saved expansion for a group
that has since emptied should cost nothing on a return visit. Keep the
ten-row preview measured and build each open group on demand below it.
Leave the saved choice intact so the next task in that group appears.
Test with Backlog open while crossing the tenth task, and with Later and
History open while emptying and refilling each section.

Compare the lazy reference and measured preview in TaskScrollBenchmarks.
Measure both mounting and scrolling. The short queue trades some initial
layout work for a stable scroll thumb. A long queue must stay lazy.

At 866 pt with a 232 pt sidebar, the 111 pt Review picker stayed centered
while search occasionally appeared as a 36 pt icon, then expanded to
226.5 pt on return from the inspector. The previous width budget requested
237 pt. Reserve the same gaps as Calendar, excluding its two action slots.
This leaves a 221 pt search field in that window. Keep comparing the entire
field on return, including after switching from a page without search.

### 2026-12-15 · Following text through a scroll on Mac

In All Tasks, follow a title across the boundary between the first ten
tasks and Backlog. Scroll down and back. A longer list can change its
estimated total height without moving the words under the pointer.
Check the words themselves as well as the cost of drawing new rows.

Keep the gap below quick add on the first open task. A clear spacer in
the lazy stack counts as a short first row and can shrink the initial
height estimate for the entire queue. In a single list, test inserting
and removing a task above the viewport at both nine and ten rows.
Only the default All Tasks view folds the queue after ten tasks.

A task with a planned day can show that day beside a different deadline.
Keep the product day as a date when formatting both. Share the visible
plan with the spoken label. On Today a heading can supply the day for
sighted readers, but VoiceOver still needs the day on each task.

Read times from the task in each result. Looking them up in a second
Today snapshot can mix two revisions of a task. It also makes every
visible row observe changes to unrelated appointments. Mac rows place
the plan and deadline directly in the same wrapping layout.

Run the following modes separately with
`LORVEX_SCROLL_BENCH=1 bash script/verify_swift.sh --no-parallel --filter TaskScrollBenchmarks.scrollAllTasks`.

- Add `LORVEX_SCROLL_MOTION=1` to compare a band of text before and
  after each relative step in the preview and expanded queue. The
  image comparison adds work, so this run reports no timings.
- Add `LORVEX_SCROLL_CLOCK=1` to advance on the main screen's display
  callbacks. Leave the screen awake. Compare the mean of the first four
  steps, the mean for the full run and its 95th percentile in ms. The
  clock reports work that finished after the target time separately
  from gaps longer than one and a half typical callback periods. Neither
  counts visible dropped frames. The test checks travel in both directions
  and uses the display as a clock for an offscreen window.
- Add `LORVEX_SCROLL_TIMED=1` to the display clock run to isolate a
  backlog of 120 timed tasks with independent deadlines. Eighty of them
  are also scheduled for today. Compare short and long steps separately.
- With the display clock active, also set `LORVEX_SCROLL_RESUME=1`
  to stop for 600 ms halfway down and halfway back up a long queue.
  The clock keeps ticking during the pause. Each `[SCROLL-START]`
  line with a `phase` field reports the four individual step times
  in `workMs`, their mean and how many finished late. Compare the
  start, both resumptions and the immediate reversal. Each of those
  steps must move in the requested direction. The short preview
  stays continuous because it has little room to travel.
- Add `LORVEX_SCROLL_DATES=1` to time a 120-task backlog with planned
  days and deadlines on the same and different days. Compare repeated
  runs on the same Mac. The test measures synchronous work in an
  offscreen window. Check a real trackpad separately for frame pacing.

In three runs per revision of the ad hoc signed debug test bundle on
the same Apple silicon Mac, the median of the run means at 28 pt fell
from 3.11 to 2.75 ms. At 108 pt it fell from 7.11 to 6.45 ms and the
median of the 95th percentiles fell from 9.70 to 9.10 ms. The 390 fast
steps included two intervals above 16.67 ms before and four after.
Keep [#235](https://github.com/boyugou/lorvex/issues/235) open for
the occasional long interval. Lower average work alone cannot establish
that the hitch is gone.

### 2026-12-15 · Starting a fast scroll in All Tasks

Keep row bounds local to the first ten tasks in the overview. The rows
inside Backlog, Later and History use lazy layout. Single lists and search
results use lazy layout from the start. Exercise the transition in
`TaskScrollBenchmarks.readingPosition`.

In the dates run above, compare 108 pt steps with and without a Today
briefing update every fourth step. The task rows stay the same.
`[SCROLL-START]` reports milliseconds. Compare the first four steps,
the busiest synchronous step and the longest test loop interval.
`display` measures the call to `displayIfNeeded()`, including layout.
`cpu` measures the main thread during the whole synchronous step.
`intervalWork` is the work during the longest interval, which may
also include a late wake-up. The 120 Hz budget count measures steps
over 8.33 ms. Use a presentation trace to count visible missed frames.

### 2026-12-15 · Opening a task near the bottom of a Mac list

Keep the selected task in view when the inspector takes space from
the list. Earlier titles can grow to two lines and push that task
entirely out of the viewport. Let the inspector finish opening, then
reveal only as much as needed. Leave an already visible selection
in place. Yield to a person scrolling during the slide. A batch, a
separate list window or a later resize should never pull the reader
back to the selection.

Run `LORVEX_SCROLL_BENCH=1 bash script/verify_swift.sh --no-parallel --filter taskStaysInSight`.
The offscreen test changes the workspace from 1150 to 766 pt with
385 pt for the list. It measures the highlight in the rendered window
for a folded and expanded queue, then checks a middle row, a scroll
away and a resize. In the app, also try scrolling away while the
inspector is still arriving and selecting several tasks at once.

### 2026-12-15 · Sizing a Mac task as it scrolls into view

Reserve the completion target and its gap before measuring the text.
The circle stays centered on the first 22 pt of the reading column.
Measure the schedule at the available width first. Give the remaining
width to the longest prefix of estimates and tags that fits in full.
Omit the gap when no label fits. Rows without a schedule give the
labels the whole column. Keep the same arrangement on Today, in a
list, in search results and in the calendar rail.

The list icon occupies a 12 pt square even when the list name wraps
under the title. A single emoji uses the fitted size of the Inbox icon
directly. Check the Inbox, a flag, a joined emoji, a system symbol and
a custom label when changing the task type scale. Larger sidebar icons
keep their own sizes.

`MacTaskMetadataTests` checks the drop and wrap thresholds. Run
`LORVEX_SCROLL_BENCH=1 bash script/verify_swift.sh --no-parallel --filter taskRowCompletionHitTarget`
to click the completion target and the title separately in an offscreen
window. Set `LORVEX_TEST_TASK_ROW_CAPTURES` to an existing directory
to compare the rows at 300, 516, 600 and 900 pt. Compare pictures
separately from scroll timings so capturing a bitmap adds no work
to the steps being measured.

In the separate `LORVEX_SCROLL_MOTION=1` run, setting the same capture
directory records a failing text band as three 224 × 144, single-channel,
8-bit grayscale buffers. Compare `.before` at the expected destination,
`.after` at the next sample and `.later` after another 120 ms. The
extra wait applies only after a failure. The original comparison still
decides the test. The fixture contains only generated tasks.

### 2026-12-15 · Returning from an empty search in the Mac task table

Clearing a search should restore the same task, text wrapping and column
edges. With scroll bars always visible, the table can regain 17 pt when
the results fit in the window. Give that space to the title first.
Spreading it across columns with different width limits can change the
title's truncation point when the scroll bar returns.

Run `LORVEX_TASK_CONTINUITY=1 bash script/verify_swift.sh --no-parallel --filter 'TaskSearchPositionTests|TaskTableLayoutTests'`.
The search check compares all column widths and the rendered titles
before and after an empty result. The resize check follows the selection
and sort indicator while the window narrows and widens again.

### 2026-12-15 · Writing consecutive tasks in Mac Quick Capture

Keep the original editor mounted from the first keystroke through the
receipt. Return takes the line and its interpretation together. A second
Return on an empty field does nothing. Another line can be typed immediately.
Show the destination as a temporary prompt, so typing through the receipt
starts the next task and cancels dismissal. Show progress after 250 ms
only if the user is still waiting on that write.

A failed save returns to its own empty field. If the user has moved on,
keep the failed line under Unsent drafts for this app session. Selecting it
swaps in the failed line and preserves the current draft and both title
choices. Leave the window open when there are drafts to recover.

- First pass. Give the floating field the same Add action as All Tasks.
  Reserve the action height before typing. In a 520 pt card, 88 synthetic
  tags grew the original panel to 438 pt including its shadow margin.
  Scrolling just the preview reduced the panel to 218 pt and left the
  original-title option accessible.
- Second pass. Use the system control background behind text and controls
  for stable contrast over other apps. Keep the leading symbol, editor
  and trailing action in a single row. Fit the panel from the top edge
  immediately when a date appears or disappears. In light and dark
  offscreen renders, the empty, plain and receipt panels measured 102 pt
  and a date, duration and tag together measured 147 pt.

Run `bash script/verify_swift.sh --no-parallel --filter 'QuickCapture|MacQuickAdd|aFailedEarlierCapture|aSecondReturn'`.
Also type a second line during the first receipt and wait past its original
dismissal time before pressing Return again. Verify both titles in Inbox.

### Quick Capture in the Mac menu bar

Use the same writing surface, Add action and confirmation as the shortcut
window. Keep the schedule open after a capture. The receipt takes the place
of the prompt so the next keystroke goes straight into the next task.
A failed line returns with its corrections. If the user is already typing,
put the earlier line in Unsent drafts. Keep these drafts for the current app
session, separate from the shortcut window and the main window.

### 2026-12-15 · Writing a daily review on Mac

Keep the first line in place while the person writes. Reserve the
header height before Done and Saved arrive. Open each optional prompt
independently, with the insertion point at the end. A folded answer
keeps its text. Opening an existing entry for editing reveals every
populated field. Keep an open editor mounted through deletion of its
last character, so replacing a line never closes the field.

- First pass. The first keystroke moved the note down 3.5 pt, and
  opening one prompt exposed all three editors. Compare the seeded
  previews in `.build/review247/before-day.png` and `first-day-auto.png`.
  The prompt row keeps the choices beside the writing.
- Second pass. On a 1060 pt page with a persistent scroll bar, the
  note still lost 17 pt of width when more content arrived. Keep the
  page in the same column and let the bar use the trailing margin.
  Match the placeholder and insertion point. Show the prompt name
  above the answer only when several prompts are open. Compare
  `second-day-more.png` and `press-blank-click-4.png`.
- Reading. The saved note used to sit behind two headings and the
  rating answers ran into their questions. Lead with the prose and
  repeat the face and battery from the writing scale beside the
  selected words. Compare `before-saved.png` and `third-saved.png`.

Run `LORVEX_JOURNAL_CLICKS=1 bash script/verify_swift.sh --no-parallel --filter DailyReviewJournalTests`
for the offscreen prompt click, focus, folding and save checks. Repeat
with a short window, a long note, and scroll bars set to Always.

A 390 pt tall test viewport put the second prompt's insertion point
below the screen. When an explicitly opened field takes focus, reveal
the end of that editor in its enclosing page. Leave a field that already
fits in place. Check the writing position with both short and tall
windows, including switching among prompts while the page is scrolled.
When typing adds a line at the end of a growing note, keep the new line
in sight. Editing an earlier paragraph must keep that passage in place.
The short and tall prompt checks cover both cases.

### 2026-12-15 · Moving between periods and journal prompts on iPhone

Give Calendar and Review the same native period control. In Simplified
Chinese the shortest titles are a single character. On iPhone Air the
original segments were 33 pt wide in both toolbars. A 56 pt minimum
per period keeps each target distinct. The upper bound still leaves room
for longer names. Compare the control frame before and after tapping Week
or Month. Keep the selected period under the same finger.

When the keyboard covers the rest of an entry, use the current prompt
as the keyboard menu title. List Note, Wins, Blockers and Learnings in
reading order. Check the current prompt. Keep Done separate so the
person can leave the keyboard in one tap. Moving to an empty prompt
reveals just that field, with the insertion point above the keyboard.
Going back to a written answer must focus its existing editor.

- First pass on iPhone Air. Compare the day, week and calendar controls
  with short titles. Write past the visible lines, jump to Learnings
  and return. Verify both edits after relaunch.
- Second pass on iPhone SE. Check the same trip with the software
  keyboard visible and no saved answers. Repeat with an existing
  answer. Keep the other empty prompts folded. Check the toolbar in
  German and Simplified Chinese.

Run MobilePeriodPickerTests and the long-note and multiline cases in
ReviewRatingTests. Capture the full simulator screen for keyboard
controls, which can live outside the application window.

### 2026-12-15 · Keeping the writing line in sight on iPhone

On the daily Review page, give the prompt menu and Done their own row
in the bottom safe area while an editor has focus. Keep the keyboard
dismissible by dragging. The two tap targets are at least 44 pt high.
Confine the page identifier to the scroll view so both controls retain
their own accessibility identifiers.

The editor can grow as the person writes, or the viewport can shrink
around an existing entry. Reveal the active field by the smallest
necessary distance in either case. Reserve a small gap below the text.
Use the height of the scroll container, which already accounts for
insets. Keep the chosen text size and let the field scroll internally
when there is too little room for all its lines.

- First pass on iPhone SE (3rd generation). After eleven lines the
  keyboard covered the insertion point. Check the long-entry capture
  and the move to Learnings with the software keyboard on screen.
- Second pass on a saved note at its line limit. Check both ends of
  the field against the toolbars after reopening the first paragraph.
  Repeat at Accessibility Large. Subtracting insets twice left only
  two lines of writing space in portrait. Using the container height
  left about seven.

The long-note test in ReviewRatingTests saves the full-screen captures
as XCTest attachments. Inspect the cursor as well as the field bounds.

### 2026-12-15 · Reading a saved entry on iPhone

Keep the save confirmation in the note heading. Reserve its space while
the draft changes and hide it from VoiceOver until the write matches the
selected day. At accessibility sizes, give the space used by the pencil
and checkmark to the two words. On iPhone Air, the first pass let the
final letter of Saved wrap by itself at the largest text size. The second
keeps Note and Saved on one line without reducing the text size.

The calendar disclosure belongs with the day's other sections. Keep its
name in the primary text color and group the number with the chevron.
The number previously inherited a faint secondary tint from the control.
On the same sample entry, the luminance range across the digit and its
background went from about 1.6 to 7.0 in light appearance and 3.0 to 9.4
in dark appearance. These are screenshot samples of that digit only.

Use `ReviewCalendarTests` to open the agenda, inspect an event and move
between days. In `ReviewRatingTests.testSaveChangeAndClearJournalRatings`,
check that the confirmation grows with the text, stays above the editor
and leaves the writing line in place when the keyboard is open.

### 2026-12-15 · Opening Backlog without losing the reading position

In a 700 × 390 pt Mac window, opening Backlog replaced the stack and
took the reader from 350 pt down the list to the top. With Backlog
already open, adding an eleventh task above the visible rows moved
their titles by 65 pt. Keep the same overview stack and headers alive.
Only the rows of the expanded group need a lazy stack.

Check both directions in `TaskScrollBenchmarks.readingPosition` with
`LORVEX_SCROLL_BENCH=1`. Opening and closing kept the offset at 350 pt.
On insertion it went from 92 to 157 pt and back on deletion. In both
examples the strip of visible titles matched exactly. With search,
a single list can round its fractional restoration anchor by one display
pixel. Compare the entire strip there too, allowing that translation
only when clearing the search.

Four alternating pairs of optimized offscreen runs used 120 sample tasks
and a 120 Hz clock. Average the first four 108 pt steps in expanded
All Tasks. The median across runs fell from 9.00 to 5.47 ms. Estimated
heights gave different travel distances, so compare pauses separately.
At 28 pt per step over the same 200 steps with planned dates, median work
on the first downward step after a 600 ms pause was 14.02 ms before and
14.87 ms after. Keep tracking [#235](https://github.com/boyugou/lorvex/issues/235).
These runs measure synchronous work, not presented frames.

### 2026-12-15 · Reading across the open Backlog disclosure

In the Mac overview, scroll until the Backlog heading reaches the
top of a short window. Insert a higher-priority task above the ten
preview rows, then remove it. A task can change sides of the heading.
Keep the titles that stayed in Backlog in place. Repeat just inside
the lazy group and several pages down, alternating one- and two-line
titles. Compare the text itself. An estimated offset can change even
when the visible titles stay perfectly aligned.

The disclosure ends where lazy content begins. If the reader was
already past that new boundary, the lazy stack accounts for rows
entering or leaving it. Add only the difference in the height above
it. A two-line insertion of 82 pt can move a 65 pt row into Backlog,
leaving 17 pt to account for. With the heading still in view, use
the displacement of a surviving preview row. Check both paths in
`TaskScrollBenchmarks.readingPosition`.

For the display-clock test, run once with `LORVEX_SCROLL_RESUME=0`
and again with `LORVEX_SCROLL_RESUME=1`. Compare movingDown against
resumeDown and movingUp against resumeUp at matching origins. Fast
steps travel 60 × 108 pt each way, with a midpoint of 3240 pt. Slow
steps travel 100 × 28 pt each way, with a midpoint of 1400 pt. Check
the origins in the log before comparing the first value of workMs.

### 2026-12-15 · Correcting a sentence on iPhone and iPad

Someone typing “Read tomorrow 20 min #Work” can change the day without
retyping the sentence. Keep the list and day directly under the writing
line as the words become recognizable. Show the resulting values there
once. The disclosure holds other details and the cleaned title. When
only the two controls have values, show the cleaned title directly.

Choosing a different day leaves the deadline and clock alone. A clock
needs a day. A repeating schedule determines its own first occurrence.
Choosing the recognized value again restores automatic interpretation.
A paste still uses the two controls as defaults for lines that omit a
destination. Check the saved task using the receipt, then try a second
entry to confirm it starts clean.

### 2026-12-15 · Correcting a sentence on Mac

In Capture, put the calendar and tray controls where the recognized day
and list already appear. Align the title, controls and duration on one
line when space allows. Let them wrap at smaller widths. Keep other
facts as text. A cleared day stays reachable even if it was the only
recognized word. Repeat schedules keep their first occurrence.

The floating window closes when another window takes focus. Expand its
month and shortcuts side by side under the entry instead. Escape closes
the month first. In a workspace, use the existing date popover. Quick
dates in both count from the planner's logical day.

Check a typed day, a duration and a named list. Change the day, press
Return and type again while the receipt is visible. Confirm the two
stored tasks independently. Retry a failed line from Unsent drafts and
check both destinations. See MacCaptureCorrectionTests.

### 2026-12-15 · Choosing the next action in mobile task details

The detail screen offered Start on a task that Today correctly left
with the assistant. The status, instructions and Take Back occupied
separate rows. Keep the status and Take Back together. Show any request
under its own label and distinguish it from assistant context. Returning
a task can leave an earlier assistant note intact. Keep that note below
the planning fields during a new handoff.

For personal work on a phone use Today's Start button. Make Defer and
Someday secondary. Let the text set the width. Remove secondary symbols
before stacking the choices and give each action a separate line at
accessibility sizes. On a wider screen, put Complete beside a short
title and use quieter work controls. Never compete with a reply for
attention. See Apple's [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)
and [Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables).

While waiting, omit Start from the detail and the full swipe. Deliberate
parallel work is still possible through the task row menu. Keep Pause
available for running work. Take Back restores the personal actions.
Check these transitions with `TodayScheduleButtonTests` and test reminders,
blocked work, large text and German labels with `StartedTaskChecklistTests`.

### 2026-12-15 · Choosing what to undo on Mac

1. One Undo button forced a choice between keeping a reschedule and
   losing useful notes. Keep the historical comparison. Add checkboxes
   for independent fields only when more than one can be restored. Count
   selected fields on Undo. Keep the planned day and its times together.
2. The first result still pointed from the earlier value to the assistant's
   value. Show only the saved values after undo, with an outcome beside
   each field. Reserve the lock for values protected from restoration.

Checked offscreen with sample data in the 570 × 480 pt Mac sheet. Local
captures in `assistant-field-undo/` include `selected.png`, `dark.png` and
`result.png`. Unchecking the title and pressing Undo restored the notes
and the cross-day time block, preserving a later priority correction.
Revisit if someone mistakes which value will remain or cannot reach the
action with long notes. See Apple's [Toggles](https://developer.apple.com/design/human-interface-guidelines/toggles.md)
and [Undo and redo](https://developer.apple.com/design/human-interface-guidelines/undo-and-redo.md)
guidance, consulted 2026-12-15.

### 2026-12-16 · Finding Habits and Memory from Tasks

With four sample lists on iPhone Air the tab bar covered Habits, and
Memory was below the fold. Both destinations used to follow the entire
list catalog, archived lists, and two history rows.

1. Move the links next to the four smart collections. Four separate
   capsules over two bare links looked like unrelated controls. At large
   text sizes, the unscaled symbol column crowded the German labels.
2. Use one group. Counts mark task filters and disclosure arrows mark the
   two other workspaces. Give them the same scaled tiles and align each
   column. Stack the workspace links when either name needs the width.
   Keep both available before the first task exists.

Checked the seeded and empty layouts on iPhone SE, large German text on
iPhone Air and Simplified Chinese in dark mode on iPad. Local captures
in `.build/hub282/` include `first.png`, `second.png`, `large2.png`,
`small.png`, `empty.png` and `wide2.png`. Recheck if an entry moves below
Inbox, if two targets overlap, or if a title clips. See Apple's
[Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables)
and [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons).

### 2026-12-16 · Reading a crowded Mac calendar

At 1260 pt with the planning rail open, three simultaneous blocks can
leave only a few letters per title. Keep the time grid and its drag
targets in place. Give a populated date a disclosure beside its number,
without moving the number off its column. The compact 1000 pt Chinese
week mixes dates with and without disclosures.

Opening the date puts timed work first, then the all-day strip. A long
title wraps above its own time. Use the calendar and checklist marks to
distinguish rows, with a separate status for delegated work. A shared
scrolling list keeps the date visible for a long day, including Month
overflow. A read-only calendar row can open details like its visible block.

To reproduce, use the Mac tour with `-uiPreviewCalendarOnly`, the stress
seed and `-uiPreviewWindowSize 1260x760`. Compare calendar and calendar-rail.
Set `LORVEX_STRIP_CAPTURES` to an existing output directory and filter the
Swift tests to `dayAgendaMixes` for day, hidden and crowded captures.

### 2026-12-16 · Marking suggestions on Mac

1. In the two-offer sheet, Dismiss sat beside Add and permanently
   removed an offer. A mistake on the last card closed the sheet.
   Keep each marked title in place with a minus sign, a strike and an
   Undo button. Only the counted action in the header commits the marks.
   Cancel clears marks without undoing a task that has already been added.
   A revised card needs a fresh decision. Never mark by title.
2. In the first capture the counted action made the header two points
   taller than Done. Reserve the same height in both states. Allow the
   actions a second line in languages where one row would truncate them.
   The schedule preview and the assistant queue use the same verb for
   discarding a suggestion. Distinguish that action from closing a view.

Run MacSuggestionJourneyTests with LORVEX_REVIEW_CAPTURES set to a
scratch directory. Compare offers, marked-1 and marked-2 in both
appearances. Revisit this interaction if someone mistakes a mark for
a completed dismissal or loses a draft by undoing one. See Apple's
[Undo and redo](https://developer.apple.com/design/human-interface-guidelines/undo-and-redo)
and [Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets)
guidance, checked December 16, 2026.

### 2026-12-16 · Returning from a task in Schedule

On iPhone, opening a meeting kept the schedule in place. Opening a task
dismissed the sheet and discarded the plan under comparison. Keep task
navigation inside the sheet. Expand for the editor without replacing the
list underneath. Back returns to the same expanded sections and draft.
Closing Schedule still discards unapplied times.

Keep Undo reachable on the visible screen. In a wide iPad pane, keep
schedule actions beside the schedule and other actions with the main
navigation. Use one expiry timer across transitions.

Check the task and event return paths in TodayScheduleButtonTests. Switch
off Keep upcoming times, expand Current Schedule, inspect a task and go
back. The selected preview and Use These Times should still be available.
See Apple's [Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets)
guidance, checked December 16, 2026.

### 2026-12-16 · Reading a reply without finishing the task

Take Back belongs to work still with the assistant. Once the assistant
returns it, offer Mark as Read first and keep Hand to Assistant available.
Opening a reply alone changes nothing. Use an open envelope to distinguish
acknowledging the reply from completing the task. Keep the task open and
its assistant notes intact. The handoff and its request end together.

Bind each action to the task and handoff the person saw. A stale menu must
not clear a newer request or reply. Test this after importing a competing
change, and check the reply controls together at large text sizes.
StartedTaskChecklistTests/testReturnedTaskMarksReadWithoutCompletingIt
checks that marking a reply as read leaves the task open.
See Apple's [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)
and [Context menus](https://developer.apple.com/design/human-interface-guidelines/context-menus)
guidance, checked December 16, 2026.

### 2026-12-16 · Adding the first step in the Mac inspector

An empty checklist used three lines of explanation before the notes:
a heading, a field prompt and a hint. Keep the entry field at the leading
edge of the section, with the hint available on hover. The initial design
revealed the title below the field. The December 20 revision keeps the
title visible above it. Adding the first step or removing the last must
preserve the position and identity of the entry field.
Keep the draft attached to its own task when selection changes.

- Round one, 1050 × 700 pt, English light. Removing the empty heading
  and moving the hint into help exposed a second cause of movement.
  In a 320 × 590 pt hosted inspector, submitting the first item narrowed
  the title from 220 to 203 pt and moved the entry by 12 pt.
- Round two. Reserve the system scroller width when bars occupy space.
  The empty and populated states share a leading edge. Overlay scrollers
  leave the column at full width. Check the headless Mac tour stops
  `tasks-inspector-unplanned`, `tasks-inspector` and
  `tasks-inspector-assistant` in English light and Chinese dark.
  The German overlay capture checks the longer labels. The hosted
  `checklistEntryStaysPut` test sends Return and checks the editor,
  title width and field position. Revisit if a different task length
  causes a reflow while typing.

### 2026-12-16 · Sharing a task with assistant notes

The person sharing a task from a list may never have seen its assistant
notes. Those can survive Mark as Read or a later handoff. Keep Share and
Mac Copy as Text (including a selection) independent of the assistant's
state. Put **Share with Assistant Context** beside Share only when it
adds content. The choice lasts for one share. Keep the original handoff
request out of both texts. The person's own notes remain part of the task.

Check the two choices with a returned sample task and the single action on
an ordinary task. Revisit if the two scopes are hard to distinguish or
someone needs to share a smaller part of the task.

### 2026-12-16 · Finding an event from a phrase

Two meetings can have the same name. In Calendar search, emphasize the
matching words in the title and location. When a word is missing from
both, show one short excerpt with the same type and field symbols as task
search. Quote only the returned occurrence. A match on the title or place
alone should never reveal a note. Keep the clock and date out of the
highlighting. Give VoiceOver the excerpt once.

Keep a result tied to its search and date range. On Mac, opening a result
can refresh the timeline. Keep rows in place during that refresh. A read
failure offers Try Again, and only a successful empty response offers
spelling advice.

Run captureCalendarSearchContexts with LORVEX_CALENDAR_MATCH_CAPTURES
pointing to a scratch directory. The two Project meeting rows should
explain different matches in light and dark appearance. On iPhone, run
CalendarWeekTests.testSearchExplainsANoteMatchAndClearsItOnNewQuery.
Revisit if a real result still requires opening several events to tell
them apart, or a search shows content for a previous query.

### 2026-12-16 · Cancel in an editor

A swipe down already protected a changed task, but a tap on Cancel
could silently lose a paragraph. Use the same alert for Capture and
task editing. Name the safe way back **Keep Editing**, so a second
Cancel never has to mean its opposite. Keep the text in place.

Ask on Cancel for a changed title or note and for a new tag, including
one still in the entry field. Unchanged text and picker-only changes
keep a one-tap exit. A swipe still protects all unsaved changes.

The same holds in every sheet with words of its own: an event's title,
place and notes, a list's name and description, a habit's name and
encouragement, a memory. `MobileDraftCancelButton` is the button for it on
iPhone and iPad. On the Mac, `DraftSheetFooter` asks for Cancel and for
Escape, which is pressed by accident more easily than a button; a second
Escape keeps editing.

Check both exits with the keyboard up in TaskPlanningTests, then reopen
the task to verify its original notes. Keep the priority-only cancel
test. `EditSheetDismissGuardTests` and `DraftSheetCancelTests` hold what
counts as writing. Revisit if writing is lost or someone has to confirm a
clean exit.

### 2026-12-20 · Reading and editing a task

The Mac workspace title identifies the current destination, including a
list's own symbol. Reserve the accent outline for the field taking input.
A task or habit inspector groups related content on a single surface. Let
notes use that surface directly. Use the same symbol for an optional
property before and after it has a value. Keep the popover anchor alive
while that transition happens.

- First pass, English light. Compare the Mac tour stops `tasks-inspector`,
  `tasks-inspector-unplanned` and `habits-inspector`. The empty checklist
  lacked a heading and the filled one put progress below the input. Put
  the heading first in both states and move the count beside it.
- Second pass, narrow Mac windows, Chinese and German dark. Reserve the
  meter's space before the first step so a longer heading can wrap without
  moving the field on Return. Repeat the hosted first-entry test.
- On iPhone and iPad, give each task action a visible target. Preserve
  the reply's priority when an assistant has returned work. Let actions
  stack at large text sizes. Checklist and milestone progress share a
  track. The checklist count remains readable when the track is hidden.
  Compare `task-detail` with the started task in the `checklist` preview.

Checked Apple's [Text fields](https://developer.apple.com/design/human-interface-guidelines/text-fields)
and [Progress indicators](https://developer.apple.com/design/human-interface-guidelines/progress-indicators)
guidance on December 20, 2026.

### 2026-12-20 · Reading the clock in Calendar

A meeting can cover the time guide. Keep the dot on the minute and the
clock in the margin. At midnight the label may move inwards. Hide only
hour labels that collide with it. Open with a quarter hour above the
anchor so a :45 start and the label on the hour remain visible.

On a phone, keep the three paging targets together and separate from
the agenda switch. At a year boundary let the range use two lines. At
large text sizes put the whole range below the controls. The control
positions should survive both paging and a switch to the agenda.

Compare Day and Week at 11:20 with a busy column, at 11:04, and in a
week without today. Check a December–January range and enlarged text.
See Apple's [Layout](https://developer.apple.com/design/human-interface-guidelines/layout)
and [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)
guidance, checked December 20, 2026.

### 2026-12-20 · Setting a plan and a deadline

Keep the day visible as text, including inside a form. At the iPhone
`task-edit` stop, a deadline exposed its value to VoiceOver but only
showed a symbol in a tall gray control. A person comparing dates should
see them together before opening a picker. At larger sizes put the value
on a second line and let the priority options stack with independent
touch targets. Keep the title and notes together. Let empty notes grow
when editing begins.

- Opening an optional date leaves it empty. Choosing a date in Edit Task
  returns to the draft. Moving a plan keeps its time. Clearing a plan
  removes that time and preserves the deadline. Save and reopen to check.
- Compare the Mac tour's `tasks-inspector-unplanned`, `tasks-inspector`
  and `habits-inspector-open` stops. A field without a plan needs an
  action. Set Date takes the accent. Keep the field icons aligned with
  the sections below. Reserve space for hover cues so values stay put.
  Menu arrows stay visible even before the pointer arrives.

See Apple's [Pickers](https://developer.apple.com/design/human-interface-guidelines/pickers)
and [Text fields](https://developer.apple.com/design/human-interface-guidelines/text-fields)
guidance, checked December 20, 2026.

### 2026-12-20 · Task and habit inspector actions on Mac

- In a 320 pt inspector, a short Chinese field name took space from the
  deadline and pushed the number of overdue days onto a second line. The
  fifth action also sat alone below four smaller buttons. Fit the label
  column to the translations and separate saved values from optional
  actions. Compare the Chinese `tasks-inspector-unplanned` and
  `tasks-inspector` stops at 1080 × 710.
- Equal widths pushed the five English actions onto two lines even though
  their titles fit together. Share spare room before wrapping. Keep at
  least 40 pt per action where space permits and balance rows when two
  lines are needed. Check `habits-inspector-open` with just two actions,
  plus the longer German labels and right-to-left layout. Exercise actual
  panel measurements with `InspectorPropertyMetricsTests`.
- Compare Start in a background window in light and dark modes against
  `tasks-inspector-waiting`. The generic shape fill faded until an enabled
  Start looked disabled. Use the system label color for its backing and
  leave unavailable actions subdued.

See Apple's [Layout](https://developer.apple.com/design/human-interface-guidelines/layout)
and [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)
guidance, consulted December 20, 2026.

### 2026-12-20 · Checking a task before adding it on iPhone and iPad

Type “Read tomorrow”, then add “20 min”. The extra detail used to hide
the saved title behind a disclosure arrow. Show the saved title with the
duration as soon as the sentence is recognized. Keep list and day editable
above the result. Expand only a batch, where every line has its own plan.

The first pass put Notes before the result. On iPhone SE the keyboard
covered the switch for keeping the original title. Put the result and
switch together before Notes and keep the insertion point still. Check
`capture-filled` and `capture-repeat` with the keyboard up. In
`TaskPlanningTests`, toggle the interpretation twice and paste another line
without losing the first sentence.

See Apple's [Entering data](https://developer.apple.com/design/human-interface-guidelines/entering-data)
and [Text fields](https://developer.apple.com/design/human-interface-guidelines/text-fields)
guidance, consulted December 20, 2026.

### 2026-12-20 · The first daily check-in on iPhone and iPad

- A new daily habit showed four zero readings above Add Reminder. Show
  the next milestone alongside the check-in until there is a record to
  explain. Keep the statistics for a previous day due, any check-in or
  skip, and longer cadences. A partial day counts. See MobileHabitDayTests.
- The first pass left the cue and frequency on two lines below the icon.
  Group them under the name. At XXXL on iPhone SE the German Edit label
  left “30 Minuten lesen” four lines. Give the title the row below the
  controls when the two groups cannot fit at full width. At accessibility
  sizes keep the date and actions ahead of the cue. The selected number has a filled circle so
  the status mark under the date can change independently.
- Keep Edit visible. Group Archive and Delete in More. Check the named
  confirmation and cancel it in HabitDayTests. Recheck the habit detail
  when changing the date selector or the initial history calculation.

See Apple's [Menus](https://developer.apple.com/design/human-interface-guidelines/menus)
and [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)
guidance, checked December 20, 2026.

### 2026-12-24 · Correcting a past check-in on iPhone

- At 375 points with the older 20-point page margins, the card left 307
  points for seven 44-point dates. Let the outer targets use part of the
  card padding. Keep the actions aligned with the rest of the card. Use
  a date menu in a narrower pane or at accessibility sizes. Selecting a
  date never records a check-in.
- On the SE simulator the first pass split “Complete” across two lines at
  the largest text size. Drop the decorative action symbols at these sizes.
  The menu already names the day, so the actions need no second heading.
- The first pass also repeated a partial count in the week, the stepper
  and a dial. Read the selected count at the stepper. When correcting
  yesterday, keep today's partial count under today's date if it fits.
  Keep a ring for a wider count and the full reading for VoiceOver.
  MobileHabitDayTests checks the older margins. HabitDayTests checks
  touch areas, switching dates, and correcting one count at a time.

### 2026-12-20 · An unsuccessful search on Mac

- Try `-uiPreviewSearchMiss Overnight` at 1000 × 600. Tasks, Calendar,
  Review and Memory used different cards, and the journal repeated the
  query above an empty list. Give one heading to the words searched.
  The first drawing resembled Zoom Out. The lens now frames the landscape
  from Today. Keep the controls below it, including with long search text.
- In a list, widening the search keeps the words and the unfinished draft
  in its original list. Remove a priority constraint first if present.
  Ordinary navigation still starts a fresh search. Check MacTaskSearchContextTests.
- On macOS 26 and later, keep the search field at the trailing edge when
  Review hides its date controls. Compare the field entering and leaving
  search in WorkspaceToolbarGeometryTests. Clear only the originating window.

### iPhone and iPad task search · December 20, 2026

- A search in All missed a completed appointment. The first button repeated
  the search prompt, which didn't explain why trying again might help.
  Name the wider scope on the button. Pass the words to Tasks and keep
  them visible when returning from a result. Never widen a batch selection.
- Share the Mac lens illustration on an empty search. Keep it short enough
  to leave the action above the keyboard. A global miss has no wider scope.
- In global results, pair a quiet folder with the list name. Tags alone
  couldn't distinguish tasks in different lists. Keep deadlines ahead of the
  folder and let long names wrap at accessibility sizes. Check TaskPlanningTests
  and MobileTaskMetadataLayoutTests.

See Apple's [Searching](https://developer.apple.com/design/human-interface-guidelines/searching)
and [Search fields](https://developer.apple.com/design/human-interface-guidelines/search-fields)
guidance, consulted December 20, 2026.

### 2026-12-22 · One set of columns for every Mac page

- In a 1440 pt window the titles of Today, All Tasks, Habits, Review and
  Memory started at five different places, and rows sat 14 pt to the right
  of the title above them once the pane passed 1180 pt. Two lanes centered
  themselves, so opening an inspector also moved every row. Put the page's
  edge, marks and text on `WorkspaceTaskColumns` and keep lanes leading.
- Rows lost 8 pt of height and the sidebar went from 44 to 28 pt a row, the
  system's own size. Settings' sidebar uses the same row. The list's name
  now ends the row, so a glance down the edge reads one column.
- A header drew the bar material above a page of a fixed color. Dark mode
  tints that material with the desktop, which cut Habits, Lists and Memory
  in two. The page's container draws the one surface; headers draw none.
- To check: run the tour in both appearances up to Memory, then compare the
  first text on each page. Open the inspector in All Tasks: only the
  trailing edge should move. Hover a row, then select two, and confirm the
  actions stay beside the list's name.

### 2026-12-22 · The same facts about a task on every screen

- One deadline read "in 3d" with a calendar on All Tasks, "Due Thursday"
  with no mark once the task had a planned day, "3d ago" with a clock in the
  table and "Due 3 days ago" in Review. The planned day used the calendar
  too. `LorvexTaskFactsLine` is now the one line under a title on Mac and
  iPhone: the calendar is the day it is planned for, the flag its deadline.
- The planned day is a label ("Tomorrow · 9:00 AM"), not a sentence
  ("Planned for tomorrow"). A task planned for the day it is due shows the
  deadline alone, unless the plan has a time. A deadline counts back for a week ("Due 3
  days ago") and is a weekday or a date otherwise.
- Started, Blocked and Pushed were filled capsules on a line of their own,
  the heaviest thing on the row after the title. They are facts now, so a
  row is never more than a title and that line.
- Review's rows drew a gray circle for every task, put the date at the far
  end of the title and ended with a chevron on iPhone. They have the priority
  circle and the facts line under the title, like every other row, and an
  overdue deadline is red there too.
- Every length reads in hours and minutes. A 90-minute estimate no longer
  reads "90 min" beside a total of "2 hr 30 min".
- To check: put a task with a planned day, a deadline and an estimate beside
  itself in Today, All Tasks, its list, the table, a search and the iPhone;
  the words and marks should be identical. Repeat in German and at the
  largest text size.

### 2026-12-22 · A calendar where color means something

On the Mac the week was mostly blue: dashed blue outlines and washes for every
task, a blue bar under each busy day, blue for the current task, the selected
one and today. Nothing blue stood out, and a month of tasks was a page of
dashed boxes.

- A task is a plain card with a thin outline and its row's circle, in its
  priority's color. Events keep their calendar's color. The accent marks
  today, the running task and the selected one, on both platforms.
- In a month a task is its circle and title, without a box. On the Mac the
  circle completes it.
- A day that is not today has a gray load bar.
- The page's title is the period ("December 2026", "Tuesday, December 22").
  It said "Calendar", beside a sidebar that already does, while the date sat
  small in the toolbar.
- One day has no column header of its own. Its blocks originally stopped at 720 pt with
  room for six side by side. They ran the window's width, so a title and its
  end stood a hand apart.
- An event's text clears its rail by 5.5 pt instead of 1.5.

Compare `calendar`, `calendar-day` and `calendar-month` from the Mac tour and
`calendar-week` and `calendar-month` on iPhone, in both appearances.

### 2026-12-22 · A task page on iPhone that is edited where it stands

A pencil opened an Edit Task form that repeated every field of the page behind
it under other names, and a green Complete button sat in the toolbar over a
bar that said "Task". Correcting one word took five taps.

- The title and the notes are written on the page. Leaving the field saves,
  Return ends the title, an emptied title keeps the old name and emptied notes
  go away. While someone writes, More gives way to Done.
- The Edit Task form is gone. Each field already had its own editor, and Add
  Detail now offers notes too.
- The circle beside the title completes the task, as it does in every list,
  and reopens a finished one. A someday task offers Move to Open where an open
  one offers Start.
- The bar is empty under the headline and shows the task's own title once that
  has scrolled away, so the back menu names it too.
- After an assistant's reply its text stands under one heading, not two. The
  second returns only beside the person's request.

Compare `task-detail`, `task-writing`, `tasks+task-detail` and
`lorvex://findtask/<title>` for a someday, finished and answered task, on
iPhone and in the iPad's split. `testWriteTheTitleAndNotesOnTheTaskPage`
writes both and leaves without pressing Done.

### 2026-12-22 · Toolbars in the system's ink, and an iPad that uses its width

The app tinted its whole tree in the accent, so every glyph in every iPhone
and iPad bar was blue, and Capture, the one that matters, looked like the rest.

- Bars draw their glyphs in the label color, as the system's own apps do. On
  systems that can fill one bar item, Capture is it.
- On iPad the Day / Week / Month switch had a full-width row of its own above
  the grid. It stands in the grid's header row, so the grid starts there.
- Habits and Memory open on their first item in a wide window. The right half
  of the screen was empty until something was tapped.
- "Up next" is one line when it fits.
- A list without a symbol is a folder, as on the Mac. It drew Inbox's tray,
  so two different lists looked like Inbox.
- Event times and the labels of an event's page use `Palette.taskMetadata`.
  They measured 3.1:1 and 3.4:1 on their backgrounds.
- An assistant's reply has the assistant's own symbol wherever it appears.

Compare `calendar-week`, `habits`, `memory`, `lists` and `today` on iPad and
iPhone, in both appearances.

### 2026-12-22 · Lists, Settings and the menu bar on the Mac, finished

A list's card carried a tile, a name, a sentence of counts, a progress bar and
a menu button, and its tasks had dots that looked like circles but did nothing.

- A list is its icon, name, description and how many tasks are open. The
  counts sentence and the bar are gone, and "…" appears under the pointer. The
  previewed tasks have the working circle and the facts line of every other
  task row.
- The assistant's note on a task is a panel like the rest of the inspector,
  under the assistant's symbol. It was a tinted card that outranked the
  person's own notes.
- The Repeat, Reminder and Waits on editors open under their own title. They
  opened as bare controls.
- A permission that is granted is drawn in plain ink. Only one that needs
  something is colored.
- Assistant Activity and the remote access details open from the same kinds
  of row as the rest of Settings.
- The button that returns to the current period says "Today" in both reviews.
- The menu bar's headline and its list are computed for one instant, so
  they cannot disagree about which events are over.

Compare `lists`, `tasks-inspector-assistant`, `settings-mcpHost`,
`settings-permissions`, `reviews-weekly` and `menubar`, in both appearances.

### 2026-12-22 · First launch is one page, and the calendar asks for itself

Welcome already took a first task, an assistant or an existing iCloud plan.
Behind "Sync with iCloud" and then "Not Now" stood three more pages about
permissions that most people never saw, and that explained features away from
where they are used.

- Setup is Welcome and the optional sync page. Not Now returns to Welcome.
- The Calendar page offers the system calendar while the system has never been
  asked for it: a strip under the title on the Mac, a card above the tab bar on
  iPhone and iPad (`LorvexCalendarOffer`). Turn On asks for access, Not Now
  hides the offer for good, and Settings keeps the switch.
- Notifications are asked for with the first reminder, as before.
- An assistant connects on the Mac. iPhone says so beside iCloud sync, the way
  its work arrives there.

Compare `setup-welcome`, `setup-cloudSync` and `calendar-offer` on iPhone, and
`calendar` with `-uiPreviewCalendarOffer` on the Mac, in both appearances.

### 2026-12-22 · The event inspector and sheet on Mac

- The event inspector was white where its siblings are gray, ended in a
  button bar, and set the time as its faintest line. Build it from the task
  inspector's column, cards, chips and property columns. The date and the time
  share one style. Delete moved into the More menu and still asks first.
- The event sheet nested gray wells in a gray panel and explained what an
  event is. It now has the habit sheet's layout. The location is typed under
  the title, and a one-off event fits at the default size. Check
  CalendarEventEditorLayoutTests after adding a row.
- A read-only event offers Open in Calendar in place of Edit and has a lock on
  its Calendar row. Compare `calendar-event`, `sheet-createEvent` and
  `sheet-editEvent` with `habits-inspector` and `sheet-createHabit`.

### 2026-12-22 · The command palette and the capture chips on Mac

Return in the palette created a task even when the search had found the one
typed, and the panel was a fixed 560 × 420 however little it held.

- Return opens the best match. A new task leads only when nothing is found,
  when the line holds a detail capture reads (a day, a time, a length, a list,
  a tag, a priority, a repeat), or when three or more words are found only
  across a task's notes and not together in any title. A title that contains
  the whole line wins over a detail: "weekly review" opens the task of that
  name. `CommandPaletteIntent` holds the rule. New Task stays pinned under the
  matches, and ⌘Return creates from any row. A Return pressed before the
  search answers waits for it.
- When results take long enough to show provisional rows, replace the
  magnifier with a progress indicator in the same space. Hide the Return
  arrow until its destination is known. Keep ⌘Return on the capture row
  because that choice is available immediately. A click or explicit capture
  supersedes a waiting Return. Closing the sheet retires the choice.
- Places whose name the line begins lead, then tasks, habits, events, and
  places that hold it inside a word.
- The panel is as tall as its rows, and scrolls past 392 pt. The system centers
  a sheet, so a sheet that grew with its rows would move the field while
  typing. The sheet keeps one size and is clear; only the panel's lower edge
  moves. Rows keep room for a scroll bar that is always shown, so the trailing
  column does not shift when a list overflows.
- A task row says what other task rows say, in their order and with their
  symbols. Its circle and its list sit on the title's line. A long title takes
  a second line, or the word that matched could be cut off.
- The pointer moves the highlight only when it moves. Rows that slid under a
  resting pointer used to take the highlight, and with it Return.
- First pass. The sheet's own card showed around the panel. Capture mixed
  capsules, icons and bare gray words in one line. Give every detail one chip.
- Second pass. "Adds …" led the chips, so they moved with each letter of the
  title, and three details wrapped. Put the chips first and the title beside
  the switch that keeps it as typed; both rows now start at one edge.

Capture with `-uiPreviewPaletteOnly`, also with `-lorvexSeedStressData`. Check
CommandPaletteIntentTests, CommandPaletteModelTests and CaptureChipTests.

### 2026-12-22 · Habit, memory, capture and agenda pages on iPhone and iPad

- Three detail pages kept their actions in three places: the task page in the
  bar, the habit page in its header, and a memory in two colored buttons under
  its text. A screen now has Edit and More in the bar and names itself there
  once its headline has scrolled away (`mobileDetailScreenChrome`). A pane
  shares the bar with its list, so the same two controls end its header.
- Capture said what it had read three times: two chips, a bold sentence with
  gray words, and a switch. Show each detail once. The title to be saved
  is the switch's second line.
- The agenda under the month grid, and the week's task and overlap lists, had
  a wording and a weight of their own. They use the task row of every other
  list, and an event has the bar in its calendar's color that Today and Review
  give it.
- The first-run card was as tall as half the screen, clear enough to read
  Today's rows through, and empty below its last line on iPad. It fits its
  content on a material.
- On iPad, Today and Review grow to one width (`TextColumn.page`), the week's
  chart is as wide as the cards under it, and Tasks no longer has a large title
  at the window's edge beside a centered column.
- A menu or a button in a list row takes touches on its label only. Let the
  label reach the row's edges and give the space back outside the control, as
  Add Detail and a calendar's task row do.
- Notes stay in their editor until the task holds them. A save waits for
  another change to the same task, and one that fails keeps the words on the
  page.
- A calendar row is spoken like every other task row: with its priority, and
  with how long ago a deadline passed.

Check TaskPlanningTests, HabitDayTests, WeekOverlapTests, CalendarWeekTests and
FirstRunTests.

### 2026-12-23 · What assistants did, in a window of its own on the Mac

Settings > Diagnostics listed the log as eight English sentences with record
identifiers in them, and Settings > Assistant had a sheet that knew only task
edits.

- One window lists every write by day in the app's language: the item's name in
  primary ink, what happened to it and its kind on a facts line, and the time
  at the trailing edge. A task is not named as a task, since most rows are one.
- A row does one thing. It opens in place when there is something to compare
  or several items to name; otherwise its button shows the item in the main
  window. An item that is gone keeps its name and has no button.
- It is a window, so it can stay beside an assistant's own window. The list
  follows each write.
- A batch is one row, however many tasks it changed. Its tasks are listed under it
  with a chevron at the leading edge, since the trailing edge has the button to
  the task, and each opens to the same comparison as a single edit. **Undo All**
  stands below them, where the names it applies to are in view.
- In notes, descriptions and memory text, emphasize the changed passage in both
  columns. Give it the same weight and fill on either side. Keep the text a
  person wrote later and the saved result in ordinary type, separate from the
  historical comparison.
- Settings has one row that opens it, with how long the log is kept under it.

Compare `assistant-activity`, `assistant-activity-event`,
`assistant-activity-batch` and `settings-mcpHost`, in both appearances.


### 2026-12-27 · Capture on iPhone and iPad

A row of buttons fit List and When, but adding Due pushed the deadline onto
a second line as soon as both dates had values. Keep the three field names
above their values with a disclosure mark and at least 44 points to tap.
Stack them at larger text sizes. Repeat schedules own their first date.

Keep the sentence still. Separate the saved title from the switch that
keeps the entire sentence. A duration, priority or tag stays plain text
with a colored symbol, as in a batch preview.

Compare `capture`, `capture-filled` and `capture-repeat` with the keyboard up.
`MobileCaptureDayTests` and `TaskPlanningTests` check the dates and saved result.
See [Entering data](https://developer.apple.com/design/human-interface-guidelines/entering-data)
and [Pickers](https://developer.apple.com/design/human-interface-guidelines/pickers).

### 2026-12-24 · Choosing a review period on iPhone and iPad

- Opening Week directly on iPhone 17 placed the period switch at the
  leading edge. Opening Day centered it. Search and Share now flank the
  switch, including when Share appears only after loading the entry.
- Review and Calendar share the same three paging targets. The middle one
  returns to today. A review always ends on the chosen day, so show the
  exact seven dates as a range above the calendar before committing. For
  example, January 3 reaches back to December 28 of the previous year.
- Keep a long date from moving either arrow. Above XL, put the controls on
  their own line above the range. Show the year on historical daily links
  and both years on a review spanning New Year.
- Verify with MobileReviewPeriodTests, MobilePeriodPickerTests and
  ReviewRecentDayTests. Compare the review and review-week captures on a
  phone and a tablet, including a direct launch and a switch in the app.

### 2026-12-24 · Switching tasks in the Mac inspector

Reading a long note and selecting another task could leave the new title and
close button above the pane. A different task opens at its title, as in the
event and habit inspectors. A new revision of the current task leaves the
reader in place. Check both paths in `TaskInspectorReadingTests` and typing
across selections in `TaskNotesCompositionTests`.

### 2026-12-27 · Planning and setting a deadline in Mac capture

Keep the work date and deadline next to each other, followed by the folder.
Typing a title is enough to reveal all three. Giving every detail a tinted
background made tags and duration look clickable. Put read-only information
on its own line in the same quiet type as task metadata. The empty field
and confirmation stay one line.

Use one calendar at a time. In the floating window, keep it inside the
panel so the window keeps keyboard focus. Identify the active field by
name and symbol. Elsewhere anchor the popover to its button. A timed task
needs a work date, but can still lose its deadline. A series owns its dates.
A typed date overrides the draft default while its words are present.

Compare quick-capture-plain, quick-capture-clock, quick-capture-many,
menubar-capture and quick-add in both appearances. MacQuickAddTests checks
that the field stays in place. MacCaptureCorrectionTests checks the saved
dates, time and list against the preview. See Apple's guidance on
[buttons](https://developer.apple.com/design/human-interface-guidelines/buttons),
[pickers](https://developer.apple.com/design/human-interface-guidelines/pickers)
and [popovers](https://developer.apple.com/design/human-interface-guidelines/popovers).

### 2026-12-24 · Opening a task from Today widgets

- The small widget's lead was plain text. Check that tapping the title
  opens the same task before and during its time slot. A decorative check
  made an unfinished task read as selected. Verify both the empty center
  and the button's accessibility state.
- With the largest text, the open day could show only a count. Keep a
  title and a separate completion button. Check the all-clear state too,
  since its footer could be cut in half.

Run `WidgetLinkTests` in the iPhone gallery. Compare the Today sheet in
`WidgetGalleryRenderTests` and the Mac tour's `menubar-capture` in both
appearances for the shared ring.

### 2026-12-27 · Meetings after the last task

At 10:12 the small Today tile gave a green all-clear while Medium
showed an 11:30 meeting from the same sample day. Reserve the check for
a day with no tasks or events left. A list filter still means tasks only.

In the 162 pt desktop tile, a bottom-aligned calendar bar left the time
in a different place for every title length. Two meetings cut off the
first title. Give one event the tile. Keep its time at the top, its name
below, and the completed count at the foot when it fits. A calendar
symbol distinguishes the link from a completion ring.

At the largest text size the medium widget once showed only the done
count. Give the time and title priority over that count in both sizes.
Keep AM or PM with the time. VoiceOver reads the full title even when
the small tile truncates it. Check the `events-only` Mac gallery and
`widgets-events` on iPhone.

### 2026-12-24 · Opening the first tasks on a previously empty day

The iPhone showed three tappable tasks, then inserted a meeting above them.
A tap aimed at the third opened the second. When the first tasks arrive
with calendar changes, read the local day's appointments before showing
the rows. Keep the week someone is browsing in Calendar. A failed agenda
read must not prevent access to the tasks.

Give the meeting in progress the same light tint and stronger time as in
Schedule. Retain the word “Now” and the calendar's own mark. Keep the
standalone and joined destinations at least 44 pt tall. Compare 14:10
with 11:20 on the sample day, including larger text. Check both refresh
paths in TodayFirstReadTests with the distant week held back, then open
the third task and take it back in TodayScheduleButtonTests.

### 2026-12-24 · Moving between dates on iPhone and iPad

- Only Week exposed both arrows. Keep a stable group in every view.
  Give the date the remaining space, abbreviating a month before wrapping
  it. Keep its full spoken name. A narrow iPad column moves the mode
  picker above the row. On a folded month, use the same weekday next or
  previous week, as a swipe does.
- In the first SE images, the tiny clock on the center button looked like
  a time control. Show today's number in a calendar outline, even when
  browsing next year. The same mark returns to the current journal week.

Compare the December, January and folded January attachments from
`CalendarWeekTests` with light Chinese iPad and dark German SE captures
of `calendar`, `calendar-week` and `calendar-month`. Check the large text
layout and a narrow iPad column in `CalendarHourScaleTests`.

### 2026-12-24 · Reading counts on the iPhone and iPad Tasks home

- On iPad the count for All sat closer to the next calendar icon than to
  All. A large number above each title took space from lists. Plain inline
  text made “Priority 2” sound like a level. Put a quiet count badge beside
  each name and give VoiceOver the number with its localized task unit.
- Measure the grid and place the links in one layout pass. Reserve space for
  two digits while loading. On an SE, going from 7 scheduled tasks to 56
  previously pushed Inbox down a row in the first badge design. Allow longer
  counts to grow. Stack long translations together and use one column at
  accessibility sizes.

Compare the “Task collections” and “Large task collections” attachments in
`TaskPlanningTests`. Capture the `tasks` route with and without
`-lorvexSeedStressData` on an SE and check the position of Inbox.

### 2026-12-24 · Comparing suggested times on Mac Today

- The list proposed 1:30 PM while the adjacent clock still showed the same
  task at 9:45 AM. Put a comparison above the clock when something would
  change. Pin both views to the saved day's scroll anchor. Use the same
  eligibility rules as acceptance, including tasks changed since planning.
- In the first render, dashed boxes crowded a 15-minute title and a ring
  looked actionable. A calendar mark and a dashed leading edge distinguish
  a suggestion without relying on color. Opening one shows the saved task.
  Keep the existing list comparison when there is no room for a second pane.

Compare the Mac tour's `today-suggestion` at 1440 and 1010 points and in
dark Chinese. Run `compareTwoClocksAndOpenTheRealTask` with
`LORVEX_TEST_TODAY_RAIL=1` for the switch and block clicks.

### 2026-12-24 · Adding the first and next tasks to a list

- A new list sent the reader to a global plus. On iPad it also reserved
  half the page for a detail that could never open. Give the invitation
  the whole page once both active tasks and history are known to be empty.
  Keep the list name and its menu visible.
- Move Add a Task below the last row after saving. Keep it beside the
  history links after the last open task is done. Search, batch selection
  and history pages have their own purpose. A saved draft keeps its list.

Check “Empty Studio”, “Studio with task”, “History” and “List archive” in
`TaskPlanningTests`. Open Completed and go back on iPad with both zero
and several open tasks. Check the empty Inbox on a small phone with large
Chinese text.

### 2026-12-24 · Choosing a task on iPad

- Give the detail pane to the first task when both columns fit. Use a
  tint and a short leading mark for the current row so its due date
  and assistant state stay readable. VoiceOver reports the selection on
  the title, separate from the completion control.
- Each list and its history remember their own row. During batch selection
  or when only history remains, center one list. Return to the chosen task
  if it still belongs to the page.
- Budget more space for both columns as body text grows. A narrow window
  opens on the list. Only a deliberate choice travels into a detail page.

Check `testWideListPreviewsTheFirstTaskAndKeepsMyChoiceThroughHistory`
and `MobileTaskPaneLayoutTests`. Compare a full-width Inbox at standard
and accessibility text sizes, including a long translated title.

### 2026-12-24 · Reading a reply before marking it read on iPhone

1. In `task-detail` at Accessibility L on iOS 26.5, German cut off the last word
   of the sample reply. Plain and selectable text did it too. Removing the line
   limit and fixing vertical size still showed an ellipsis. The read button
   touched the divider and the follow-up action wrapped beside its symbol.
2. Read the paragraph's line layout. Give a clipped paragraph another line.
   At accessibility sizes, give both choices their own full-width target,
   with the stronger fill for Mark as Read. Keep the compact pair at regular
   sizes when it fits.

Inspect “German reply before acknowledgement” in `StartedTaskChecklistTests`.
Look for the end of the sentence including its period. The accessibility
label alone can include words that were never drawn. Check “Large reply”
for separate targets and “After reading” for the still-open task and its
assistant context.

### 2026-12-24 · Reading a day on the phone

1. At 56 points per hour, a 45-minute task in the iPhone week showed
   “Review the Q3 plannin…” even with a short last word. At 80 in Day,
   the last meeting in the sample went under the tabs. The first task
   also left a blank quarter hour above its title. Scrolling treated the
   visible margin before the hour as though it were offscreen.
2. Give a quarter hour 18 points in portrait and let it grow with the hour
   labels. Keep the denser base in a short landscape window. The whole
   timeline, including taps and drag distances, follows the same scale.
   Reserve four caption lines before spending space on week padding. On
   one day, set the title a step above the time and keep a short place
   beside the full clock range only if both fit. A one-line meeting sits
   in the middle. The visible margin now counts for scrolling titles.
3. In a German week, “Sprint-Planung” still lost the last word with an
   entire line free below it. Measure the two parts separately at a
   hyphen between letters. Leave dates and nonbreaking hyphens alone.

Compare `calendar` and `calendar-week` at 11:20 with `CalendarWeekTests`
“Day at reading size” and “Day with larger text”. Check the 9:45 start,
the last word in the week, and the address after opening Design review.
Long titles can still shorten in a narrow week. Use the day or agenda for
the full text.

### 2026-12-24 · Reading and clicking a wide day on Mac

In a 1080 pt calendar, clicking the same spot near the right edge at
10:30 and 11:30 opened New Event over a meeting and a planned task.
Only the blocks stopped at 720 pt. The hour lines and creation area
continued across the window.

- Use the whole lane for the appointment and the all-day strip. Limit the
  text to the reading column. Keep the title, clock and room together at
  the leading edge. A single appointment of at least half an hour has room
  for the regular task title. Overlapping lanes and weeks keep smaller text.
- A short meeting can fit its room on the same line. Drop the room before
  the time or title would shorten. Keep the full address in the details.
- In Day, the date above the grid opens the same agenda as a Week date.
  Omit the arrow and button on an empty day.

Compare the Mac tour’s `calendar-day` in a wide window and a crowded narrow
one. `wideDayHitTargets` clicks two occupied times and a free one in the same
column. `shortMeetingPlace` compares the rendered labels with and without a
place. Revisit if a crowded day hides the identity of a meeting or the
location obscures its time.

### 2026-12-24 · Reading the iCloud choice on first launch

With the largest accessibility size in German on a 402 × 874 point iPhone,
the first point began 456 points down the screen under the pinned controls.
The system still reported the text as hittable. Check the bounds and the
rendered screen as well as whether a tap registers.

- The three screens show the same day and the same checked task. The light
  comes from Today's clock. The headings and privacy explanation have a
  single translation per language. The device descriptions stay local to
  each app.
- Size the iPhone sheet to the explanation and actions. The actions
  follow the last point in the same scroll. A separate footer obscured the
  last line on iPhone SE even at the standard German text size. At
  accessibility sizes, give the words the illustration and symbol columns’
  space. Multiline work buttons keep their corners at these sizes.
- On Mac, keep both choices below a scrollable explanation. Opening the
  page has no effect on the sync preference or the first task draft.

Check the two sync layouts in FirstRunTests, including a return to the
draft and a single save. Use the setup-cloudSync tour on each platform.

### 2026-12-24 · Reading a plan and a deadline together

On iPhone and iPad, someone deciding when to work needs the deadline in
sight. Give the dates adjacent, independent targets with their own names
above the values. If either full phrase would be cut short, use two rows.
A time range and the warning about planning after a deadline must stay
readable. Leave the space to the work date when there is no deadline.

Keep the full Add Detail menu. The note, checklist and reminder symbols
alongside it only start missing items. At accessibility sizes the named
menu choices take over. Check both layouts with task-detail-repeat,
including adding a time and clearing the plan in TaskPlanningTests.

### 2026-12-25 · Working with several Mac tasks

Keep View Options and the search field still when a second row joins the
selection. Show the number selected with the actions in the page header.
While selecting search results, show one count, for the selection. Restore
the match count when selection ends. Clear Selection and Cancel Tasks have
different consequences. Give the former a direct exit and leave the latter
behind the menu and its confirmation.

Promote actions only when they apply to every row. In tighter panes, keep
the same order with symbols and named help, then put the commands in the
count menu. A destination that already contains every selected task would
leave nothing to move. Still offer it for a selection from several lists.

Check the tasks-selection and today-selection stops in the Mac tour. In
MacSelectionBarTests check the short filtered header, a list with a long
title and description, and the wide layout. Click Clear in each.

### 2026-12-25 · Finding a task saved from Welcome

At 08:10 on the sample iPhone day, the next meeting and morning routine
leave two task titles in view. Saving a fourth task from Welcome changed
the count but left its name offscreen. Keep the day in place and show
Capture's confirmation after Welcome closes. Open uses
the ID returned by the write, even when two titles match. On an empty
Today, the inline form still gives its place directly to the saved row.

Check the trip through the iCloud choice and back, then open the task,
return to Today and scroll to its row. Dismissing the confirmation
leaves the task in place.

### 2026-12-25 · Reading Scheduled on iPhone and iPad

Give each day one name and date. Keep deadlines visible even when they
match the heading. An item planned for Friday can still be due Thursday.
Show timed work in start order across page boundaries, using priority
to break ties and order flexible work within the day.

Reuse Calendar's trailing start and end times. They belong to the task's
tap target, including in Select mode. Keep the completion circle separate.
At accessibility sizes, give the title the full width and put the time
below it. Keep the full spoken time range once in either layout.

### 2026-12-25 · Identifying and reopening tasks

Two tasks with the same title can belong to different lists. Give the
row and its completion button the same list context on Today and across
lists. Keep the folder beside the title when both fit on mobile. Otherwise put
it after the deadline, ahead of optional tags. Omit it in its own list. If work and deadline
fall on the same day, show the time range and let the flag name the day.

In Completed, let people read the titles without a line through every
word. Keep the green check and use it to reopen the task. Group by the
actual completion day in the workspace time zone, with the time below
each title. Search keeps its result order and each result's own date.

### Editing prerequisites on iPhone and iPad

Add Detail offers Waits On until the first link is saved. Its section then
owns Edit, directly below the explanation for an unavailable Start. Keep
the circle, the linked title and Edit independent. They change completion,
open the other task and change the links respectively. The same title,
list and due information identify a task when picking, removing or opening
it. An unresolved link shows a placeholder while loading, then Unavailable
if missing. Keep it removable without displaying storage identifiers.

Check a blocked task, the last link removed, Cancel after adding a second
link, and a completed prerequisite reopened. Revisit if a saved link is
hard to change or a list or status differs between the three views.

### 2026-12-25 · Planning from the Mac calendar

Two tasks with the same title looked identical even when different notes
matched the search. Show the match under the title and let the list flow
with the facts. Keep the estimate there too, ahead of optional tags. The
question at this width is whether the work fits in a gap.

Use the dates in view for Plan Task. Week reads in column order and Month
groups dates by the rows already on screen. A shortcut and its date share
a line when both would be in the same menu. Keep the four shortcuts within
one menu in Month. Check a cross-year week, a search that matches only notes,
and Undo after the last result leaves the column.

### 2026-12-27 · Watch timing and completion

The big blue progress ring on Today was also the control for completing
the task. Putting the elapsed ring inside a named button still suggested
a timer control. Keep the ring beside the end time, in the area that
opens the task's actions. Use the same Complete label here and in that
sheet. Compare `today` and `actions` with `script/watch_sim_screenshots.sh`.
Look for the next task below the button on a 46 mm watch at normal size.

### 2026-12-25 · Checking in from a habit on Mac

The only named action on an open daily habit was Skip Today. Checking in
required recognizing the icon as a button. Keep that shortcut and lead with
Check In. The first pass used Complete Today, which moved Skip Today to a
second line in the standard English inspector. Check In keeps the two actions
side by side and leaves the details below in place when the habit is done.
Keep the full date scope in help and speech.

Put Undo at the trailing edge, clear of the check-in target. Continue to
show a weekly or monthly count even when today is done or skipped. Keep
the stepper for a daily count above one. When translations need more space,
move the second action below the first and let its words wrap.

### 2026-12-25 · Paging through daily entries on iPhone and iPad

Reading the day before an old journal entry used to require opening the
date menu, choosing Date, finding the adjacent day and confirming again.
Use the same previous, today and next controls in Day and Week. Keep
the date menu for direct jumps. The last page is today.

Keep the heading in the journal typeface. Shorten the date before it
competes with the controls. Keep the year outside the current year and
speak the full date. At large text sizes give the controls their own row.
Opening a recent day from a weekly entry starts in reading mode. Preserve
that mode while paging through earlier entries. A writer changing days
stays in the editor within the allowed dates. Save to the source day
before moving, even when a second tap arrives during a write.

### 2026-12-26 · Reading across lists

At 1150 × 740 on Mac, the previous layout gave even Inbox a line of
its own in Today. Putting deadlines at the right edge made them easy
to compare but broke a one-line title in two and separated the plan
from its deadline. Moving folders into the facts saved height but
put four or five symbols under a short title. Keep a separate place
for the list. A short name gives unused space back to the title.

A reply and a missed deadline must both be visible. The reply marker
identifies the handoff, not the age of the assistant notes. A return
can leave an earlier note unchanged.

### 2026-12-26 · Switching between periods

Calendar and Review use one native segmented control on iPhone and
iPad. When a share payload or calendar data arrives, keep the current
press intact. Refresh the destination of the action even if the labels
stay the same. Verify one tap changes both the selected segment and
the page, on cold launch and after moving to a different date.
See [Segmented controls](https://developer.apple.com/design/human-interface-guidelines/segmented-controls)
and [UISegmentedControl](https://developer.apple.com/documentation/uikit/uisegmentedcontrol).

### 2026-12-27 · Welcome asks once

On iPhone and iPad, Skip used to reveal the same question, text field
and disabled button on Today. Leave the short form on Welcome. Name
its destination with **Add to Today**. The arrow inside the field looked
like sending a message and gave no indication of the planned day.

After Skip, show the day. A wide iPad keeps one column until it has a task,
an event or a proposed schedule to show beside it.
**New Task for Today** opens the regular editor
with today selected, even for the very first task. Check the handoff by
discarding a Welcome draft, entering a new task and saving it. Going back
from the sync choice must still preserve the original draft.
See [Onboarding](https://developer.apple.com/design/human-interface-guidelines/onboarding).
