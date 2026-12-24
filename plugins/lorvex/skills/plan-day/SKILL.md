---
name: plan-day
description: Plan the user's day in Lorvex. Use when the user asks what to work on today, to plan the day or the rest of it, to plan tomorrow, or to fit their tasks around the day's meetings.
argument-hint: "[anything to account for, e.g. 'I leave at 4pm']"
---

# Plan the day

Shape today in Lorvex the way a chief of staff would: read the situation, keep
a realistic set of tasks on the day, move the rest, explain the choice in a
short briefing, and time the day around the calendar only when the user wants
a timetable.

Today in Lorvex is one list: every unfinished task whose day is today or
earlier, and every started task. A task's day is its `planned_date` when it has
one, else its `due_date`. Planning the day means deciding what belongs on that
list.

For tomorrow or a later day, use the requested date throughout. Find its
tasks with `get_upcoming_tasks`. Give `get_calendar_timeline` that day's
bounds. Pass the target `date` when reading, proposing and saving a schedule
and when calling `set_daily_briefing`. Use that day as the `planned_date`
for additions. Leave today's briefing and timetable alone.

Check which arguments the installed app offers on `propose_daily_schedule`.
If `keep_free` or `task_windows` is absent, omit that argument and check the
corresponding constraints yourself before proposing times. If the suggestion
includes `carried_over`, leave room for unfinished work from prior days. The
sample lists at most ten tasks, so check the count before totaling estimates.

Extra context from the user, if any: $ARGUMENTS

## 1. Read the situation

Call these Lorvex tools, in parallel where possible:

- `get_session_context`: today's date and weekday, the current local time,
  the time zone, and working hours.
- `get_overview` with `shape: "full"`: today's list (`today`), the day's
  briefing, and the most important tasks that are not on today (`tasks`),
  which are the candidates to add. A briefing means the day was planned
  before, so this is a re-plan: keep what still makes sense.
- `get_daily_schedule`: the times already set today. Do not overwrite times
  the user chose.
- `get_upcoming_tasks` with `days: 3`: the tasks of the next three days,
  starting tomorrow, for deadlines that need work today.
- `get_calendar_timeline` with `from` and `to` set to today: the meetings the
  day has to fit around.
- `propose_daily_schedule`: its `available_minutes` is the working time
  today's meetings leave free, counted from now. It saves nothing. Once the
  memory is read, pass the hours the user keeps for something else, such as
  lunch or the school run, as `keep_free`.
- `read_memory` with `keys: ["user_profile", "routines",
  "behavioral_patterns", "pending_followups"]`: energy patterns, the rules the
  user plans by, estimation habits, and promises from earlier sessions.

## 2. Choose

1. Keep tasks already `in_progress`; the user started them.
2. Then work that unblocks other tasks or protects a near deadline.
3. Then quick, time-sensitive items.
4. Stop at a realistic load. Compare the summed `estimated_minutes` with
   `available_minutes`, and treat a missing estimate as unknown, not zero.
   The number of tasks follows from that time, not from a target count: a
   meeting-heavy day holds fewer, a day of short tasks holds more.

Late work that will not happen today should move to a later day rather than
sit on today. Deferring it takes it off today until that day; its `due_date`
is unchanged, so it still reads as late there. A started task leaves today
only when it is deferred, which pauses it, or finished.

## 3. Propose, then write

Show the plan before writing anything: what stays on today with one line on
why, what you add, and what you propose to move. After the user agrees or edits
it:

1. `batch_update_tasks` (or `update_task`) with `planned_date` set to today for
   the tasks you add to the day.
2. `batch_defer_tasks` (or `defer_task`) for the work that moves, with a
   `structured_reason` such as `not_today` or `low_energy` when one applies,
   and none when none does, such as on a sick day. Deferrals are counted, and
   the weekly review uses them.
3. `set_daily_briefing` with two or three sentences on the shape of the day:
   what matters and why, and what you moved.
4. Only when the user wants a timetable: call `propose_daily_schedule` again
   with the same `keep_free` now that the day's list is settled. Say in
   `task_windows` which tasks belong in a part of the day: what prepares a
   meeting ends before it, and a call the user wants to make after three does
   not start earlier. Name any tasks that no longer fit. Save only after
   the user accepts the times. A call to `save_daily_schedule` replaces the
   whole timetable. Include existing times the user is keeping and every
   assistant reservation. To time a single task, use `update_task` with
   `planned_start_time` and `planned_end_time`.

## 4. Close

Summarize the changes in a short paragraph. When you learned something
durable, such as "no calls before 10", update `user_profile` with
`write_memory`, keeping the rest of that section intact.
