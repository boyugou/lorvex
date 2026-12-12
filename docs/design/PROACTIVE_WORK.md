# Reviewing proactive work

**Product decision, 12 December 2026.** Judge a background assistant by how
much the person can safely stop remembering. Creating more tasks can easily
make that number smaller.

## A week in the product

On Monday a person asks their assistant to watch one project. On Tuesday
there are six messages about a workshop. By Friday the person has already
booked the room and the host has moved the event. When the person opens
Lorvex, the useful question is “Do I still owe anyone anything?”

A good answer might be one draft, “Send the new location to attendees,”
with the reason “The invitations went out before the venue changed.” The
recipient list and the map are steps of that job. Booking a room should
have disappeared. Someone else's catering assignment belongs to that
person. A weekly meeting does not itself justify a weekly task.

There are three different clocks. Evidence has an age, an action may have a
deadline, and the user chooses when to work. The day they happen to read
the suggestion controls none of those. When there is no supported date,
leave the draft undated. When a person actually agreed to do something
every Wednesday, propose one series with a first Wednesday. Seven drafts
or seven notifications make the assistant a second job.

## Which surface earns attention?

| Situation | Assistant behavior | Person's experience |
| --- | --- | --- |
| Explicit capture request | Use the ordinary create path within the request | The task is already where requested. Summarize the result once. |
| A plausible new commitment | Check existing work, group related steps, propose one draft | Review the reason and destination. Keep the idea even if the schedule is wrong. |
| An existing commitment has changed | Leave the task intact until the change is authorized | A future change proposal should show just the current and proposed fields together. |
| A day needs rearranging | Use the existing daily schedule preview | Decide on the use of time separately from accepting the work. |
| Work already delegated to the assistant | Return progress, evidence and the remaining decision on that task | Avoid a second task asking the person to do the delegated work. |
| Low confidence, no owner, an FYI or a repeat | Do nothing | No unread count to clear. A quiet week is a successful outcome. |

Today is for execution. All Tasks is for organization. Both can open one
private queue on Mac. Adding a global assistant tab, a second inbox badge,
a feed of observations or a prompt for every signal would make reading the
assistant part of the day's work. A notification might be justified only
by a specific, opted-in, time-sensitive instruction. Background suggestions
never trigger one.

## Current contract

The external client needs its own authorization and scheduler. Lorvex does
not monitor sources. The helper offers a typed draft. It has no accept
operation. [Proposals-only mode](../../apps/apple/docs/setup/ASSISTANT_MCP_SETUP.md#limit-a-background-connection-to-suggestions)
gates the catalog and direct dispatch for a separately configured helper.
It permits only proposal submission and clock context. A standard client
can still use ordinary write tools. The launcher, other clients and any
shell access remain outside this boundary.

- The main decision is whether the idea is useful. Show the title, a brief
  reason, destination and schedule together. Show recurrence and reminders
  before opening details. Keep source excerpts and explanations out of the
  saved task. The assistant should minimize every field, including notes.
- One click is enough only when the contents are visible and current.
  Unseen child items, tags, notes, dependencies, visibility dates, repeats,
  reminders and past dates require review. People can remove a suggested
  repeat, fix a date or destination, or keep fewer steps before adding.
  Closing review leaves the original draft for later.
- Confirmation is atomic. Two windows can create at most one task from
  one draft. A missing dependency cannot leave a partial task behind.
  The default list is resolved at offer time. A simple manual capture
  with the same title in that list suppresses the undated suggestion.
- Use the same opaque reference across runs. A changed title does not
  bypass suppression. The local queue holds up to twelve pending offers,
  retained for thirty calendar days. Ninety recent records bound the
  suppression ledger. These are initial noise and retention limits, not
  collection targets. A full queue refuses more offers without eviction.

## When trust breaks

Suppose Wednesday becomes Thursday. Start at the task. A person should
be able to tell what the assistant changed, what stayed theirs, and what
one click would put back. The Mac task menu opens the latest recorded
edit for that task. Settings offers a cross-task view on demand. A quiet
assistant leaves nothing to clear. The history lives on the Mac that
recorded the edit. Undo changes the underlying task and can sync normally.

A task suggestion and a recorded edit have different consequences.
Rejecting a draft leaves existing work alone. Undo restores eligible
fields on an existing task. A lock marks the value that stays, whether
because it changed later or because the original operation is outside
the restore contract. Only a valid historical comparison can lead to a
restore. If a second window changes the task after preview, review again.

History has limits. It identifies assistant writes, without reliably
identifying a client or its motivation. Never infer an explanation from
the title, show a technical tool call as a reason, or suggest an undo
for an external effect such as a sent invitation. Task creation, event
changes and batch jobs are outside this first Mac review surface.

## What a longer-running agent still needs

1. **Withdraw stale evidence.** A stable reference currently suppresses
   another offer. It cannot retract or revise one. Give the originating
   client a way to retire its own unresolved offer when the source changes.
   A replacement must invalidate any open confirmation of the previous
   version. Never resurrect a dismissal. A new deadline on an existing
   task needs a field comparison and a check for intervening user edits.
2. **Narrow authority.** Make the limited launcher option discoverable
   in setup. If a client needs to reconcile existing work, design a
   scoped lookup with pause and revocation per source. A repeating approval
   applies to that series only. Repeated acceptance must never silently
   grant write authority.
3. **Make corrections meaningful.** Distinguish “already done” from
   “stop suggesting this kind of work”
   before learning a lasting preference. A dismissal is ambiguous.
4. **Cross-device review.** Syncing private inferences by default would
   change the privacy promise. A future opt-in design needs duplicate-safe
   acceptance from two offline devices and deletion of rejected evidence.

Test with a delayed week, a changed venue, an independently finished task,
two clients, a mistaken recurring rule, and an entirely quiet week. In
usability sessions ask the person what Add will change before they press
it. Count missed commitments, duplicates, corrections and time spent
deciding. Acceptance rate alone rewards overly safe and obvious suggestions.
Use synthetic scenarios and voluntary feedback. No background analytics
are required.
