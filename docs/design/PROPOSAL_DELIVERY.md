# Reviewing task suggestions across devices

Product direction, December 12, 2026. This is a design for a future release.
On main, the release configuration keeps the queue on the originating
Mac. The public v1.0.4+221 tag predates this feature. No new CloudKit record,
notification permission, assistant permission or sync setting ships with this decision.

## Native development fixture

Pass `-lorvexPreviewSuggestions` to the Mac `--ui-preview` app to see
the same three examples in Today and All Tasks. The Mac and mobile
previews seed independent stores. The matching titles do not indicate sync.

The iPhone and iPad views can review a **local development fixture** from
Today or Tasks. On an empty simulator, launch a Debug build with
`-setupCompleted YES -lorvexSeedSampleData -lorvexPreviewSuggestions`.
For a screenshot, add `-lorvexOpenURL lorvex://tab/tasks` and
`-lorvexPreviewSuggestionReview`. Add `-lorvexPreviewDeadline` for a
change to an existing task. The fixture goes through the proposal API and
uses a real local transaction. The iOS release read path does not load
the local ledger. Do not connect a remote transport to that resolver.

For shared review on an empty Debug simulator replace
`-lorvexPreviewSuggestions` with `-lorvexPreviewSharedSuggestions`.
The source and receiver have separate databases. A disposable server in
memory connects the real publisher and decision queue. Add
`-lorvexPreviewOffline` to interrupt the first decision before sending.
Add `-lorvexPreviewQueued` as well to open directly on a waiting approval.
The simulator sample server lasts only until exit. It cannot receive
proposals from a Mac.

`SuggestionReviewTests` covers local review and the interrupted approval.
Each test starts with an empty store, so they run with the other interface
tests; only those that need a system notification are skipped there.
The mobile store tests exercise stale revisions, competing responses,
preserved edits, duplicate checks and foreground recovery. A queued
decision can be canceled. Once sending starts, only retry is available.
The editor shows a read-only copy while a decision is pending.

The signed Mac development probe below uses the same
`SharedSuggestionReview` session as the mobile editor. It confirms that
a fresh receiver sees the latest revision and the source imports one
task after acceptance. This checks the receiver against CloudKit on Mac.
The ordinary iOS app has no live shared CloudKit session for proposals.
Only the separate development receiver below can connect to a QA zone.

## Local notification experiment

Use a disposable English-language iPhone simulator and Debug build only.
Run `SuggestionReviewTests/testAddFromSystemSuggestionBanner`,
`testDeclineFromSystemSuggestionBanner` and `testReviewFromSystemSuggestionBanner`
separately on empty stores with
`TEST_RUNNER_LORVEX_ALERT_FIXTURE=1`. This explicitly allows local
notification access in that simulator. To exercise it manually, start with
an empty sample store and launch using `-setupCompleted YES`,
`-lorvexSeedSampleData` and `-lorvexPreviewProposalAlert`. Once setup
finishes, send the app to the background. The sample publisher releases
one new offer. SpringBoard presents a real local notification. Long press
to choose Add to Inbox or Decline, or tap the banner to open the editor.
For the cold-launch cases, use `testColdReviewFromSystemSuggestionBanner`,
`testColdAddFromSystemSuggestionBanner` and `testColdDeclineFromSystemSuggestionBanner`.
Each test terminates only the sample app
after delivery. The notification must start a fresh process with no Xcode
launch arguments. The simulator keeps the synthetic server image separate
from the receiver, in an atomic file in Caches named for the opt-in
generation. An absent file cannot bootstrap a new server or grant. No
CloudKit access occurs on the simulator.

The device maintains one outstanding alert and a baseline of pending IDs,
scoped to the private zone and sharing generation. The OS request gets a
random identifier. Only the app retains the mapping to an exact revision.
A first read, foreground discovery, old offer, restore or revision should
be quiet. In the experiment, an offer over one hour old cannot trigger a
new alert and a quick decision expires after at most one hour. A burst
uses a single private review prompt. Quick actions require authentication,
visible system previews, an explicit choice to show titles and a short undated task in the original
Inbox with no hidden fields. Both the receiver and the commit path recheck
the decision. Revoking alerts removes pending and delivered requests.

The ordinary app enables this experiment only in the simulator fixture.
Shipping still requires a production record contract, notification
preferences and verification of remote delivery on physical devices.

## Silent change discovery in development

The Mac probe installs a silent subscription on its disposable private
zone. It verifies the server copy, reuses it on a second registration
and removes it before deleting the zone. The subscription ID identifies
the opaque account and zone scope. Never remove an account-wide subscription
just because one phone opts out of alerts.

On mobile the CloudKit SDK parses the hint. Only a matching private-zone
subscription can wake an existing receiver. The payload cannot supply a
draft, create a receiver, select a database or approve anything. The wake
only fetches. Even an interrupted, previously queued choice stays queued
until foreground recovery. A duplicate read reconciles the pending cards
without another alert. A wake during a read can request one trailing fetch.
The app checks foreground state after fetching and again after reading
system notification permissions. A card discovered while the app opens
remains available for review without a banner. Cancellation before posting
suppresses the request. If the system accepts a request during cancellation,
the receiver invalidates its actions and asks the system to withdraw it.
A banner may already have appeared before withdrawal. Disabling alerts
also disables quick approval of an earlier notification. Opening the app
still checks for changes even when no push arrives.

Run the following separately with the same empty simulator and alert
fixture as above.

- `testSilentWakeDiscoversSuggestionBeforeAdd` suppresses the sample's normal
  local refresh, feeds a synthetic private-zone hint to the app delegate
  in the background, then uses the actual SpringBoard action.
- `testMissedWakeDiscoversSuggestionOnActivationWithoutBanner` deliberately
  supplies no hint and opens the app to find the offer.

The simulator rejected an actual content-available-only `simctl push`
with UNError 1401. The delegate fixture tests processing after delivery,
not APNs transport or a suspended physical device. A live subscription on
the signed Mac and an injected hint on iOS are separate checks.

## Reopening a receiver

An explicit opt-in stores an opaque account and zone scope, a new random
sharing generation, the local alert preference and the database instance
identity in one device-only row. This grant is independent of Mac publishing.
A launch can look it up but cannot create it. Never take a zone or an
account identifier from a notification. A different database instance,
scope or generation invalidates the action. Revocation clears local decision
receipts for that generation in the same database transaction. A stale actor
cannot insert a new receipt after revocation or apply an old response to
a new workspace. As with any remote write, revocation cannot recall a
request the server has already received. An account notification alone
hides cards and withdraws alerts. It does not erase pending work because
the same person may be reauthenticating. Reconnecting requires the same
verified scope. Explicit opt-out invalidates the grant and decisions.

The signed Mac Development probe now closes a disk receiver after reading
a revised proposal. It reopens the database, reconstructs the same receiver
against the authenticated zone, accepts once, verifies one task, and
verifies revocation prevents reconnecting. The December 12 run passed
and removed the temporary zone. A later test used two separately signed
processes with independent connections, described below.
A background action arriving during an activation refresh waits for that
refresh and rechecks the active session and ticket before acting.
A cold launch has to fetch the authorized offer again. It cannot queue
an unseen draft while offline. A warm receiver that already has the draft
can still stage a decision offline.

## What the person should be able to do

Let someone leave their desk after the Mac publishes a suggestion, then
read, edit, add or dismiss it from their iPhone or iPad while the Mac sleeps.
A pending suggestion consumes no time on the calendar and counts as no work.
Keep the ordinary task path for an explicit instruction to create a task.
Accepted work keeps its destination, dates, checklist and recurrence.

In Tasks, show one **Suggestions** row only while there is something to decide.
On Today, link to that same collection with a compact preview when relevant.
Avoid a new tab or a second badge. On iPad, keep the selected card beside the
list when space permits. A compact card tells the person what, why and where.
Show the consequences of adding it. Expand to the full editor, including the
existing comparison, date validation and revision handling, before any edit.
Never use the day of review as the first day of a series.

Offer **Review suggestions on my devices** once in context on the source Mac
when task sync is enabled. Explain that a proposed task and its short reason
can reveal a private inference before it is accepted. Start with new proposals
after opt-in. Never sweep old drafts into a backfill. Leave local review
available without iCloud. This controls where data goes, independently of
what the connected assistant is allowed to do.

## A notification earns its interruption

Start with the shared collection. Offer alerts separately on the device
that should interrupt the person, initially off. Suggest one iPhone as
the alert destination. Existing reminder permission alone does not express
a preference for suggestions. No interruption on initial catch-up, restore,
ordinary revision, foreground review, or an already handled suggestion.
Group a burst, with no bulk acceptance. Avoid sensitive lock-screen content.
Default to a generic preview. Only offer direct Add when the user has
chosen informative previews and the entire consequence can be understood.
Opening the notification navigates to the relevant card or its outcome.

| Situation | Interaction |
| --- | --- |
| One simple new task with a visible title, destination and no hidden effects | Offer **Add to Inbox** (or the actual destination) and **Decline**. Adding an undated task leaves it undated. |
| Hidden details, repetition, reminders, dependencies, a similar task, a deadline change or an expired date | Show a review prompt. Opening it reveals the complete change, including the first occurrence or both deadline values. No blind approval. |
| A swipe clears the notification | Keep the suggestion. Explicit Decline retires this proposal only. |
| The person taps an old alert | Validate the exact revision. Show the replacement for review or the existing outcome. Never transfer a decision to newer content. |
| The phone is offline | Show a pending choice with Cancel. Recheck before committing. If another device acted, display that outcome and preserve any personal edits for comparison. |

Use a separate notification category. Require unlock to change data.
Map a random request identifier to the account scope, proposal identity
and revision on the device. Keep evidence, source text, editor state and receipts out. Recheck
the account, current sharing state and record on action, including cold
launch. Reconcile delivered and pending notifications after every fetch,
account change and foreground refresh. Never promise an immediate banner.
A helper write waits for the Mac main app to publish and a background
fetch on the receiving device can be delayed or skipped.

## Current behavior and reproduced hazard

The helper writes the bounded ledger under `device_state.task_suggestions_v1`
through `TaskSuggestionRepo`. The Today reader loads suggestions on macOS
only. The ordinary outbox carries approved task entities. The suggestion
cache, receipt hashes and suppression history are local. An assistant's
return of work on an existing task already has a different synced representation.

A two-store experiment used two independent in-memory services, the real
outbox and inbound apply. Offering a draft produced zero outgoing records.
Accepting one with one step sent a task and a checklist item. As a negative
control, copying the local ledger to both stores, accepting the same card
on each before exchanging changes, then exchanging both outboxes produced
**two tasks on both peers**. Two windows sharing one SQLite database cannot
reproduce this race. The experiment did not use a live iCloud account.

The default boundary is covered by `TaskProposalSyncBoundaryTests`, including
full resync, revision, withdrawal and dismissal. Sharing the ledger as a
preference would both expose local data and preserve the race.

## Pairing an independent receiver

Use a private CloudKit **Development** container and original sample data
only. The publisher owns its random temporary zone and subscription.
The second installation needs only the run UUID. An explicit pair checks
the signed-in account, the existing atomic private zone and the server's
silent subscription before writing any local grant. A relaunch opens a
device-only database in the test app's Caches directory. It checks the
account and zone scope before looking up the zone, then verifies the
subscription again on first use. Caches can be purged. A missing grant
requires another explicit pairing. The ordinary app has no pairing UI.

1. Launch the signed Debug Mac app with `--pair-shared-proposals` from a
   terminal with stdin attached. Wait for the pairing UUID.
2. On a second installation use the receiver below. Pair before publishing
   and verify the initial empty inbox. For the desktop process test,
   launch the separately signed macOS build of **LorvexMobileApp** with
   `--proposal-peer UUID pair`. It exits after the baseline. Both binaries
   must carry the Development iCloud entitlement.
3. Enter `publish` on the Mac. For a device test, first background the
   receiver and observe whether a notification arrives. Open the app to
   check catch-up if needed. For the separate-process test, start a fresh
   LorvexMobileApp process with `--proposal-peer UUID accept` or
   `--proposal-peer UUID decline`. It reopens the original store and drives
   the same mobile review action. Use `--proposal-peer UUID revoke` or
   Disconnect when finished.
4. After the receiver confirms its choice, enter `finish` on the Mac.
   The sender checks the outcome, its own task count, and the absence of
   pending offers. Each prompt has a five-minute timeout. Check that the
   subscription and temporary zone were removed, including on failure.

On December 12 the two-process test passed in separate runs for accepting
and declining. Each used a fresh zone. Both peers ran on one Mac. This
exercises actual server writes and independent cold reads. It does not
exercise physical-device APNs delivery.

### Separate iOS development app

Generate from `apps/apple` using a different project directory from the
normal build. Build only the receiver scheme in Debug.

```sh
dir="$PWD/dist/xcode-QAReceiver"
mkdir -p "$dir"
xcodegen --spec "$PWD/Config/XcodeGen/proposal-qa.yml" --project "$dir" --project-root "$PWD"
source script/lib_xcode_package_lock.sh
seed_xcode_package_lock "$PWD" "$dir/LorvexAppleNative.xcodeproj"
```

The `LorvexProposalReceiver` scheme uses `com.lorvex.apple.proposalqa`.
It has no App Group entitlement, normal app bootstrap, Watch app or widget.
The scheme requires a development provisioning profile for this separate
identifier with push and access to the same iCloud container for a physical
device. Check the signed entitlements before use. Never reuse the installed
app's bundle identifier. Launch with `-lorvexProposalRun UUID`. Choose
whether to allow sample alerts. System relaunch uses the saved run UUID
and requires the original receiver grant. Pairing a different run uses
a separate store. The actual user-facing review sheet is shared with Tasks.

To isolate the notification interaction, launch with a **fresh** UUID
that is not being used by a Mac run. Select **Test a local alert** and
allow alerts. Wait for the ready status and go to the Home Screen.
The QA app publishes to a local test store and supplies a synthetic
wake hint. Long-press the system notification to test Add to Inbox or
Decline. The local check does not depend on the CloudKit service or
exercise APNs. Disconnect and start with another UUID for a cloud test.

### Repeatable physical-device checks

The receiver can run a single operation on an unlocked USB device. This
mode uses a fresh receipt UUID at each launch, leaves the interactive
pairing alone, and never requests notification permission. Each step
terminates only the test app and starts a fresh process. Use a fresh
run UUID for the offline check, then use the **Mac's** pairing UUID for
the CloudKit check. Never use a real workspace.

```sh
# From apps/apple after installing the signed QA app
probe() { python3 script/proposal_device_step.py --device "$DEVICE" "$@"; }
sample=$(uuidgen)
probe "$sample" local && probe "$sample" reopen-local

# Start the Mac as above. Set RUN to the pairing UUID it prints.
probe "$RUN" pair
# Only after pair passes, enter publish in the Mac terminal.
probe "$RUN" accept && probe "$RUN" revoke
# Enter finish on the Mac. Repeat with a new run and decline.
```

The local check accepts one Wednesday series with a checklist and
declines an unrelated offer. The second launch must find only that
series and no pending offers. The online check exercises the mobile
review action and verifies the result on both devices. Neither test
measures APNs delivery or a tap on the notification. Use the interactive
procedure for those.

A successful installation alone does not establish CloudKit access.
For `ProposalZoneLookup 10` check the exact test App ID and container
assignment and the newly generated provisioning profile following
[Apple TN3164](https://developer.apple.com/documentation/technotes/tn3164-debugging-the-synchronization-of-nspersistentcloudkitcontainer).
`ProposalSubscription` identifies a failure after zone lookup.
Abort a failed run by entering a different word at the Mac prompt and
verify cleanup. Never work around a failed pairing by changing the
installed app's identifier or enabling production access.

### Editing a weekly offer across two signed apps

Use the same signed Mac sender and isolated receiver as above. Add
`--weekly-offer` to `--pair-shared-proposals` on the Mac. Run `pair` on the
receiver, type `publish` on the Mac, then run `edit`, `reopen-edited` and
`revoke` in separate receiver processes. Type `finish` on the Mac. Each
receiver step uses the same pairing UUID. Do not send the weekly sample to
the simple notification test. Its extra fields require review.

The receiver changes a Wednesday series from 2:00–2:25 PM to 3:00–3:25 PM,
changes its title, drops the first of two steps and explicitly moves a
fixed reminder by an hour. The receiver checks the saved task before and
after relaunch. The source checks it again after importing the decision.
Both require one task, one reminder, one remaining step and an empty outbox.

### Running the iOS receiver on Apple silicon

This isolates iOS signing and access to the development container when a
phone is unavailable. Use the **iOS** receiver, not the Mac build of the
mobile module. Follow [Apple’s iOS on Mac guide](https://developer.apple.com/documentation/apple-silicon/running-your-ios-apps-in-macos).
Generate the separate QA project as above. The QA iOS development profile
must cover this Mac. Use the Mac destination ID that Xcode lists with
the “Designed for [iPad,iPhone]” variant. Keep the team and IDs local.
Confirm the signed receiver has Development iCloud, the expected container
and no App Group before the first online step.

```sh
# In apps/apple, with dir as above. Use a fresh local DerivedData directory.
peer_build() {
  xcodebuild -project "$dir/LorvexAppleNative.xcodeproj" \
    -scheme LorvexProposalReceiver -configuration Debug \
    -destination "platform=macOS,id=$MAC_DESTINATION" \
    -derivedDataPath "$QA_DERIVED" -parallel-testing-enabled NO \
    -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution \
    DEVELOPMENT_TEAM="$TEAM" "$@"
}
peer_build build-for-testing
codesign -d --entitlements - \
  "$QA_DERIVED/Build/Products/Debug-iphoneos/LorvexProposalReceiver.app"
peer_step() (
  export TEST_RUNNER_LORVEX_QA_PAIR="$1" TEST_RUNNER_LORVEX_QA_STEP="$2"
  peer_build test-without-building
)
sample=$(uuidgen)
peer_step "$sample" local && peer_step "$sample" reopen-local
```

After the local checks, use `peer_step "$RUN" pair` and the online steps
above with a fresh pairing from the Mac sender for each scenario. Check for
a **passed** `PeerTests.testStep` and the expected operation in the log.
A plain Test action without both inputs cannot exercise the receiver.
The test suite lives only in the separate QA project. It never needs an
upload, notification permission or a new container.

On December 16, a development-signed iOS receiver running natively on the
same Mac paired with the signed Mac app through three disposable private
zones. Each initial pairing verified the zone and subscription.
Accept imported exactly one task at the source. Decline
created none. The edited weekly series passed both read-backs and the
source checks. The receiver grants were revoked and the sender removed
all three subscriptions and zones. This narrows the earlier permission
failure to a condition not reproduced here. It does **not** establish
physical phone access, cross-hardware delivery, APNs, or production readiness.

## Development experiment with independent stores

The signed macOS Debug app accepts `--probe-shared-proposals` before its
normal bootstrap. It requires an explicit **Development** entitlement. It
uses the app's private database, a fresh `LorvexProposalQA-<UUID>` zone,
synthetic entries and independent in-memory and temporary disk stores. It attempts to remove only the zone
it created on success or failure. If interrupted, check that exact zone
before another run. Never reset the container to clean up a probe.

In the December 12, 2026 run, two stores read the same offer and prepared
different task and child identities. The server kept one batch. Reading
each losing key returned unknown item. Two clients and a fresh third store
each applied the winning envelopes twice. Each contained one weekly series,
two steps and one reminder, with no outbound work. For a second offer the
reader fetched the current change tag, another client committed Dismiss,
then the reader submitted Add with the old tag. CloudKit returned
`serverRecordChanged`. Neither the task nor its checklist item existed on
the server. The probe removed the temporary zone. These were independent
stores on one Mac. Physical-device background delivery is still untested.

The probe uses the existing encrypted string field in the disposable zone
to exercise server semantics without changing the container schema. **Never
send that carrier to the ordinary zone.** It would be a corrupt envelope
to older engines. The separate `LorvexTaskOffer` type is a candidate tested
locally for wire isolation and foreign-record handling. It is absent from
both the checked-in schema and the live probe.

The development preparation path uses the ordinary task creator and child
writers inside a rolled-back savepoint. The outer transaction reserves the
clock stamps. The outbox cursor isolates newly created envelopes from other
pending changes. An incomplete or unsupported batch fails before publication.
The proposal is the only record updated in place. The other records are new
identities. A successful save replaces the draft and reason with an outcome
and the keys necessary to fetch the work. The reader can refetch after losing
the reply or restarting with the offer ID.

### Interrupted decisions on a receiving device

The Debug queue stores the exact prepared batch in local `device_state`,
scoped by account, private zone and a sharing generation supplied by the
caller. A queued choice can be cancelled. Once claimed for submission,
its outcome may already be final on the server. Check the server before
another attempt. If still pending, verify the original change tag, revision,
current list, matches and reminder dates before sending the same batch.
No retry creates a new task identity on the server.

After a decision, check every expected record key. Apply the batch and
consume the exact local receipt in a single transaction. If a child fails
validation or revocation removed the receipt mid-fetch, the local apply
rolls back. If another decision wins or a revision supersedes a choice,
retain any personal edits for comparison without sending them again.
Removing local state cannot recall an already submitted server operation.

`ProposalDecisionQueueTests` reopens an on-disk SQLite database after
simulated failures before save, after commit, with a missing child and
with a malformed last child. The tests also cover cancellation, a competing
dismissal, account isolation, opt-in rotation, a new matching task and
revocation during download.

The signed Development probe also exercised an actual CloudKit save, then
deliberately hid the response and subsequent reads. It closed the SQLite
store and opened a fresh service on the same file in the same process.
The new service recovered one weekly series, two steps and one reminder,
cleared the receipt and produced no outbound changes. It did not simulate
the operating system killing a phone app.

### Source ownership and discovery

In the development build an explicit source grant applies to newly proposed
tasks only. The helper stores the publication in the same transaction as
the suggestion and audit row. It leaves the local-only pending field empty.
The helper can revise or withdraw a shared card with the correct receipt.
Existing local proposals, even when revised, and changes to existing
deadlines stay local. No CloudKit calls run in the helper.

The source main app reads its own scoped intents, checks the server and
publishes conditionally. The Mac reviews the same server revision as a
peer. A server decision closes the entire chain even if a newer revision
has not left the Mac yet. Consume the source receipt and apply any task
and children in a single transaction. If withdrawal wins before the first
publish is acknowledged, insert a bodyless marker so a delayed creation
cannot resurrect the draft. Disabling the test grant stops new sharing
and schedules withdrawal of the remaining offers.

In the disposable zone the receiver starts with no proposal IDs. Fetch
all change pages, checking record errors and deletions, and advance the
in-memory inbox and cursor together. A cold receiver can rebuild from
scratch. The test keeps this cursor separate from ordinary task sync.
In the signed Development run, a fresh inbox discovered the original
offer without knowing the ID. The next fetch saw only the revision.
After the peer accepted it, both an incremental read and a fresh scan
returned no pending cards. The source had exactly one task with the
revised title and its checklist. The old local action and helper receipt
could no longer affect it.
See [CloudKit zone changes](https://developer.apple.com/documentation/cloudkit/ckdatabase/recordzonechanges%28inzonewith%3Asince%3Adesiredkeys%3Aresultslimit%3A%29).

### Compatibility evidence

On December 12 we compared all 36 repository tags in the build range
181–221 to main. The full `CloudSyncEnvelopeRecord.swift` and the prefix of
`handleFetchedRecords` through its empty-batch guard were byte-identical
across those tags. The existing wire test classifies a separate
`LorvexTaskOffer` as foreign. These versions count that fetch but ignore
the foreign record when decoding tasks. This is a source comparison.
It does not exercise old binaries, reset, migration or a mixed-device sync.

None of those tags contains the `task_suggestions_v1` key in the app or
core sources. The first implementation of that ledger (ccfed80a) follows
v1.0.4+221. We also compiled the ledger from a4073c03 against an isolated
test store. Its normal write of an unrelated suggestion erased the inline
publication, preventing withdrawal. With the separate journal, that same
older writer could add local work and prune its whole cache. The current
writer still found the publication and withdrew it with its original token.
A second probe used the ledger from 9a05846a to create and acknowledge an
inline offer. After upgrade, that older helper saw no grant or shared card.
It could still add local work. The current helper recovered the original
generation, ID, revision and acknowledged state. These probes reused
the current store dependencies and did not run archived application binaries.

### Source journal in development

The device-only `proposal_source_v2` row owns the source grant and all
outstanding publications, including withdrawal receipts that outlive a
grant. A shared offer occupies a local history slot with its dates and
deduplication hashes only. There is no title, rationale, payload, revision
hash or pending action in that slot. On load the current writer substitutes
the journal entries for matching reservations. New local cards are never
promoted by matching their reference. Today reads the local cache alone.

Reopening sharing for the same scope or saving through the new writer
moves intact inline entries and the existing grant together. The journal,
legacy grant removal and local cache rewrite share a SQLite savepoint
inside the calling transaction. A cache failure rolls the migration back
even when the caller catches the error. Unknown journal versions, duplicate
identities and conflicting grants fail closed. The journal cannot restore
an inline draft already discarded by an older writer before migration.

A second test linked two independent executables to the Debug and
Release LorvexStore objects from this change. On one temporary on-disk
database the Debug writer marked a publication acknowledged and exited.
The Release process could neither read it through the pending API nor
withdraw it. It suppressed a duplicate, resolved an unrelated local card
and pruned history. A new Debug process recovered the acknowledged offer
and withdrew it with the original receipt. This tests store behavior,
not a sandbox boundary. A process with direct file access could read the
journal.

The development and production stores must stay separate. Before rollout,
verify the actual signed upgrade path, reset, restoration and recovery
when the journal is missing. Older helpers can still create independent
local suggestions after they prune the reservation.

### Expiration and offline cleanup

Expiry is an absolute instant set by the original offer. A revision or a
timezone change cannot extend it. Each source ledger rewrite and the
maintenance pass keep outstanding publication receipts past the ordinary
local history cutoff. Once expired, the retained receipt drops the card
and helper revision hash. On refresh the publisher does this locally
before reading the server, even if the Mac is offline.

On reconnect the source reads the server first. An approval that already
won is imported with its children. Only a pending offer can be replaced
by a withdrawal marker with the same identity, revision and lifetime.
An unacknowledged initial publication can instead be fenced by inserting
that marker if still absent. The change tag and empty entity batch are
checked at submission. Adds, dismissals and revisions are refused after
expiry. Once the server confirms expiry the source drops the receipt
without restarting the local 30-day suppression window. A lost reply
leaves a retryable receipt. A missing *acknowledged* record requires
recovery and is never recreated.

The December 12 signed Development probe let a real offer expire, tried
the previously prepared Add, checked that no task appeared on the server,
then verified the bodyless marker and an empty inbox. Tests with isolated
stores cover offline cleanup, lost replies, an already accepted task,
rollover and a delayed initial write. The time check is client-side.
A request already in flight can win. The source has to run and reach
iCloud to erase a remote draft. This does not provide server-side TTL,
garbage collection of terminal markers, or cleanup after losing the Mac.

In release builds of main the queue remains local. Shared review still needs the
main apps to drive the opt-in, show synchronized cards, publish and resume
on lifecycle events, surface comparisons, reclaim orphaned records and
handle account changes, restore and erasure. The development grant is
only for disposable stores. Do not enable it in a shared installation
before mixed-version recovery and production record handling are verified.
Notifications and changes to existing tasks are separate release gates. Work that also updates an existing tag or another shared
entity needs its own change-tag checks. The preparation path accepts only
small supported batches and never splits one decision across saves.

## Commit protocol and remaining release requirements

1. Keep the main apps as the only sync owners. A helper transaction records
   its local offer and durable publication intent together. The source Mac
   retains the tool reference and revision receipt. Give a shared proposal an
   opaque stable identity and a different decision ID on every revision.
   Send a versioned, allowlisted draft with normalized dates, destination,
   dependencies, short reason, creation and expiry. Recompute matches on the
   receiving device. Exclude raw inputs, private agent context and local edits.
2. Evaluate a dedicated encrypted CloudKit record type in the same private
   custom zone as the task. Existing clients classify other record types
   as foreign. Prove this on supported older builds and perform an initial
   scan for upgraded clients whose change tokens already advanced. Keep
   proposal metadata out of ordinary task exports, search and assistant
   reads. Use an explicit wire contract, version gate and store migration.
3. For a shared suggestion, every device, including the source Mac, must
   compete on the same server record for revise, withdraw, dismiss and add.
   Check its change tag with `ifServerRecordUnchanged`. Do not apply a
   last-writer-wins merge to decisions. Do not call today's local-only
   resolver and publish its result later. An unpublished local card must
   have an atomic handoff to shared ownership, including recovery if the
   publication acknowledgement is lost.
4. Prove a same-zone atomic save of the terminal proposal and the ordinary
   task envelopes, including child entities, before enabling quick Add.
   Stage the validated result durably outside the visible task store. Use
   stable operation and child identities across retries. Coordinate with
   the regular outbox, cached system fields and inbound apply. Reconcile the
   saved result locally through the ordinary apply path even after a crash.
   An ambiguous timeout requires reading the decision before retrying.
   A different winner never creates another task. Reopen unresolved conflicts
   without throwing away user edits. Revalidate dependencies, matches,
   reminders and existing task registers. A concurrent independent manual
   task with a different identity needs comparison, not automatic merging.
   Keep unsupported or oversized changes in review until safe to commit.
5. Remove the body and reason on resolution, withdrawal or expiry. Keep a
   minimal terminal marker to defeat stale delivery. Define marker retention
   and enforce expiry on stale devices before deleting markers. Include
   revoke, account switch, reset, remote erasure, old backups and new-device
   catch-up in the lifecycle. Do not assume an offline peer can erase data
   immediately. Run cleanup from a main app and document that limitation.

Do not activate shared review in production until the commit path works on
independent clients. Test double Add, Add versus Dismiss, replacement versus
an old notification, network loss after server success, process death before
local apply, a sleeping Mac, a missing list, a changed deadline, and a replay
after expiry. Include a weekly series with reminders and steps. Verify one
series, one copy of each step, correct notifications and no leaked evidence.
Verify the private database and background behavior on physical devices.
Publish the privacy change and obtain approval before any production schema change.

## Apple references checked December 12, 2026

- [Private record zone subscriptions](https://developer.apple.com/documentation/cloudkit/ckrecordzonesubscription)
- [CKSyncEngine scheduling](https://developer.apple.com/documentation/cloudkit/cksyncengine) and [background delivery](https://developer.apple.com/documentation/usernotifications/pushing-background-updates-to-your-app)
- [Conditional saves](https://developer.apple.com/documentation/cloudkit/ckmodifyrecordsoperation/recordsavepolicy/ifserverrecordunchanged) and [zone atomicity](https://developer.apple.com/documentation/cloudkit/ckmodifyrecordsoperation/isatomic)
- [Notifications](https://developer.apple.com/design/human-interface-guidelines/notifications), [actionable categories](https://developer.apple.com/documentation/usernotifications/declaring-your-actionable-notification-types) and [unlock requirements](https://developer.apple.com/documentation/usernotifications/unnotificationactionoptions/authenticationrequired)
