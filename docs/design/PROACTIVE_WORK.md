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
| An existing commitment has changed | Leave the task intact until the change is authorized | Compare the old and new deadlines together, with the person's work block separate. |
| A day needs rearranging | Use the existing daily schedule preview | Decide on the use of time separately from accepting the work. |
| Work already delegated to the assistant | Return progress, evidence and the remaining decision on that task | Avoid a second task asking the person to do the delegated work. |
| Low confidence, no owner, an FYI or a repeat | Do nothing | No unread count to clear. A quiet week is a successful outcome. |

Today is for execution. All Tasks is for organization. Both can open one
private queue on Mac. Adding a global assistant tab, a second inbox badge,
a feed of observations or a prompt for every signal would make reading the
assistant part of the day's work. Current Mac suggestions never trigger a notification. The proposed
[cross-device experience](PROPOSAL_DELIVERY.md) separates sharing from alerts
and reserves interruptions for explicitly enabled suggestions.

## The relationship over time

The unit of permission should be a concrete request such as “watch this
workshop thread until Friday and flag promises I made.” The source, owner,
end date and allowed actions should fit in one sentence the person can
correct. A person can delegate noticing something without delegating the
decision to do it. A preference for seeing one suggestion every Wednesday
is also different from agreeing to perform a task every Wednesday.

For a future integrated experience, design these moments together:

- **Starting.** Show one realistic example of what would appear and one
  example of what would stay quiet. Confirm the specific assignment. Show
  precisely where monitoring runs. Today the external client owns the
  watch, its permissions and its schedule.
- **Catching up.** On return after a week, show the remaining decisions
  once. A person can ignore the whole queue and start their day. Keep a
  question about an existing task with that task. Multiple messages about
  the same promise should give one current explanation.
- **Taking over.** Let the person keep the idea, choose their own timing
  and change the wording. Accepting a task should never also send the
  email, invite attendees or enable monitoring. A separate request to
  delegate execution needs its own scope and a result the person can check.
- **Losing coverage.** Silence is useful only when people know what it
  means. In a future source view distinguish a successful check with no
  follow-ups from a disconnected or expired watch. Never infer successful
  coverage from a helper connection or a timestamp on a suggestion.
  Surface an interruption once when it could break a specific promise.
- **Stopping.** Put pause, end date and stop beside the original request.
  Explain what remains in drafts and in the external client. Preserve
  saved tasks. Never imply that removing a Lorvex connection revokes an
  assistant's access to other services.

The first usability test should include doing nothing. Ask someone to
plan their morning without clearing suggestions, then find a revised
commitment and keep it without accepting the proposed time. A week later,
can they explain what is being watched, undo a mistake and stop a watch?
If they feel obliged to audit everything, adding more sources will make
the product worse.

## Current contract

A trusted personal agent needs to do the things a person explicitly
requests, including creating a task, replanning a day or saving a review.
Every connection offers one tool catalog. The assistant client controls
trust and per-tool approvals. The choice to **propose** describes the
person's intent. It is independent of tool permissions. If a person asks
to save a task, create it. If an assistant infers an obligation from a
conversation, offer a draft. A skipped suggestion ends that offer.

A request to watch a source needs an owner, scope and stopping condition.
The client supplies the authorization and scheduler. Lorvex does not
monitor sources. Recent activity shows when each assistant last used
Lorvex on this Mac. It cannot certify coverage, stop a schedule or prove
which client made a change.

- The main decision is whether the idea is useful. Show the title, a brief
  reason, destination and schedule together. Show recurrence and reminders
  before opening details. Keep source excerpts and explanations out of the
  saved task. The assistant should minimize every field, including notes.
- One click is enough only when the contents are visible and current.
  Unseen child items, tags, notes, dependencies, visibility dates, repeats,
  reminders and past dates require review. People can remove a suggested
  repeat, fix a date or destination, or keep fewer steps before adding.
  Closing review leaves the original draft for later.
- A reminder is a fixed instant. Moving a 2 PM task to 3 PM leaves its
  1:45 PM alert alone. The person can change it to 2:45 PM in the same
  review, using the workspace time zone. Flag an expired or repeated
  time beside the control before accepting. Keep removal available.
  If a revision arrives, show the removed and new times. Keeping edits
  preserves the person's new alert and independent new alerts from the
  revision. Check the combined list again before saving.
- Confirmation is atomic. Two windows can create at most one task from
  one draft. A missing dependency cannot leave a partial task behind.
  The default list is resolved at offer time. A simple manual capture
  with the same title in that list suppresses the undated suggestion.
- A shared title is a reason to compare. A single Wednesday does not
  account for every Wednesday. Show a nearby saved task if its list,
  schedule or repeat differs and the dates overlap or either is unknown.
  Treat two known, distinct days as independent. Keep the comparison on
  the Mac. An assistant without task reads receives no candidate data.
- Keep existing removes only the suggestion. Add separately creates an
  independent task after checking the current version of the comparison.
  Never merge fields by title. Check the final edited title, destination
  and timing again on the write path. If the saved task changed or was
  just synced, leave the edited proposal in place while the person chooses.
- Use the same opaque reference across runs. A changed title does not
  bypass suppression. The local queue holds up to twelve pending offers,
  retained for thirty calendar days. Ninety recent records bound the
  suppression ledger. These are initial noise and retention limits, not
  collection targets. A full queue refuses more offers without eviction.

## What happens when the source changes

A draft is a claim about what still needs doing. If the meeting goes
online, a room booking is now noise. The assistant can withdraw it. If the
person now owes the group a link, replace the pending draft in the same
slot. The revised reason should explain the change.

When someone is typing at the same time, treat the change as two
independent contributions. Suppose the user renamed a demo, added a note
and removed the printing step. The assistant then moves it online to Friday
and adds a link-sharing step.

- Show Friday and the new explanation first, followed by the person's
  edits. **Keep my edits** brings the title and note into the Friday
  draft. It removes the printing step if still present and keeps the
  new link-sharing step. **Use update only** opens the Friday draft as
  proposed. Both paths lead to review. Neither adds a task.
- Apply removals only to matching items. Never attach a new series to
  a personal one-off deadline. Clearing a work day clears its time too.
  Skip the choice when there are no edits left to apply.
- Keep edits in the current sheet only. A local review identity joins
  versions, even after several revisions. It stores no previous text and
  cannot accept a later version. Never guess by title. On withdrawal or
  expiry, preserve typed text for copying without offering a stale Add.
  Confirm before closing the sheet with unsaved changes.

- A successful offer gives the caller a private, single-version receipt.
  The stable reference identifies the work. It grants no editing power on
  its own. The local ledger stores a hash of the receipt. A matching
  request in the local retry cache can replay the original response.
  Possession of both values authorizes the operation. Clients are not
  authenticated identities. Do not rely on client names to protect drafts.
- Replace the whole draft, including the reason. Preserve the original
  expiry and position, rotate the receipt and the user-facing decision ID.
  A late acceptance, dismissal or second revision only targets the old ID.
  Validation errors leave the previous draft intact. When the work is
  already covered, retire the redundant draft instead.
- Withdrawal drops draft content and keeps the existing suppression
  window. Neither withdrawal nor replacement can edit a saved task.
  Older drafts without receipts expire normally. Only the person can
  accept them. The agent never receives a list of pending decisions.

## When a saved task gets a different deadline

Suppose the printer moves its cutoff from Friday to Tuesday. You had
blocked Wednesday morning to prepare the handouts. A second task would
duplicate the work. Moving both dates would silently change your plan.

Show Friday → Tuesday beside the reason. Keep the work block visible
below it, with a warning that Wednesday is too late. **Update due date**
patches only the due day. The person can replan separately. Treat a
missing date on either side as an explicit value. Do not infer removal
from a missing field or a new deadline from a missed plan.

- Check the exact task ID and observed due date. A creation receipt
  cannot become a change receipt.
- Allow one pending deadline decision per active standalone task. Hide
  an obsolete comparison on read. Recheck the task's name, list,
  scheduling, archive and lifecycle in the same transaction as the
  decision. A note edit can coexist with a deadline change. A new plan,
  completion or intervening reschedule requires a fresh decision.
- A series needs scope. Changing its anchor could alter future dates,
  so do not offer a one-click deadline change for recurring work.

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

## Design test for a future watch

Try one request, “Follow the workshop thread until Friday. Catch anything
I promise to send.” The person should be able to leave for the week.
Use this sequence to test what actually earns a place on their return.

| What happens | What the person should see |
| --- | --- |
| The assistant connects but has never checked the thread | Setup pending. Never claim the thread is covered. |
| Ten people discuss possible dates | No task. A successful check belongs in the watch details. |
| I agree to send slides every Wednesday from January | One editable series. Show the first day, cadence, reason and destination before commitment. |
| I change my mind about the first date while the assistant also revises it | Keep my draft. Show the newer evidence separately and let me decide. |
| I send this week's slides myself | Suppress the redundant follow-up. Preserve future Wednesdays. Never infer that the whole series is over. |
| Source access fails before Friday | Show when coverage stopped and how to resume. One interruption matters more than a stream of stale drafts. |
| Friday arrives | Stop checking. Preserve accepted work. Future Wednesdays on the calendar do not extend access to the thread. |

The client can control which tools to use. An actual
watch needs a source, an accountable runner and evidence of a successful
check. Keep these controls separate. This table describes the experience
to test, including behaviors the external runner and Lorvex do not yet share.

## What a longer-running agent still needs

1. **Changes beyond a standalone deadline.** Distinguish a single
   occurrence from a series before changing recurring work. A cancelled
   event might remove one step without cancelling the entire task.
   Consider those consequences before offering a broader change.
2. **Narrow authority.** Keep per-tool approvals in the client.
   Design a lookup scoped to one project with pause and revocation
   per source, so reconciliation need not expose unrelated tasks. A repeating approval
   applies to that series only. Repeated acceptance must never silently
   grant write authority.
3. **Make corrections meaningful.** Distinguish “already done” from
   “stop suggesting this kind of work”
   before learning a lasting preference. A dismissal is ambiguous.
4. **Cross-device review.** Syncing private inferences by default would
   change the privacy promise. The [delivery design](PROPOSAL_DELIVERY.md) covers opt-in,
   concurrent decisions, stale notifications and deletion of rejected evidence.

Test with a delayed week, a changed venue, an independently finished task,
two clients, a mistaken recurring rule, and an entirely quiet week. In
usability sessions ask the person what Add will change before they press
it. Count missed commitments, duplicates, corrections and time spent
deciding. Acceptance rate alone rewards overly safe and obvious suggestions.
Use synthetic scenarios and voluntary feedback. No background analytics
are required.
