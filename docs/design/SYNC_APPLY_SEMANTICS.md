# Sync Apply Semantics

Current contract for the Apple sync core. The implementation is under
`apps/apple/core/Sources/LorvexSync`; code and executable tests remain the
ultimate authority.

## Canonical envelope

Every synced record is a `SyncEnvelope` containing:

- `entityType`: a typed `EntityKind`;
- `entityId`: the kind's canonical identity;
- `operation`: `upsert` or `delete`;
- `version`: a canonical HLC;
- `payloadSchemaVersion`;
- canonical JSON `payload`;
- the originating `deviceId`.

CloudKit record names are fixed-width lower-case SHA-256 identities derived from
the wire `entity_type` and `entity_id`. They do not contain either raw string,
but enumerable low-entropy pairs remain dictionary-testable by an observer of
record metadata. Transport metadata never participates in LWW conflict
resolution.

Payload JSON is compact and key-sorted. User-authored strings are preserved;
only fields with an explicit comparison contract, such as a tag lookup key,
are normalized.

`EntityKind.allSyncableTypes` in
`core/Sources/LorvexDomain/NamingEntity.swift` is the wire inventory. Local
control kinds such as `device_state` and `import_session` never enter CloudKit.

## Local MCP mutation idempotency

MCP idempotency receipts are device-local and never enter a sync envelope. A
keyed tool call computes a canonical request checksum and claims
`(tool_name, idempotency_key)` before its domain body inside the same SQLite
`BEGIN IMMEDIATE` transaction. A live row with a different checksum aborts the
transaction; a matching row from another call replays its response or reports
`idempotency_response_unavailable` when only the applied marker survived.

Batch tools carry one private claim token across their component transactions.
This lets the owning call continue while every other process remains fenced.
After the complete tool result is built, a compare-and-swap replaces only that
private claim with the replay payload. An expired row may be deleted and reused;
an unexpired conflicting row is never overwritten.

## Transaction boundary

`Apply.applyEnvelope` must run inside the caller's SQLite write transaction.
It opens a per-envelope savepoint. A deferred result rolls that savepoint back,
so an envelope parked for retry leaves no partial tombstone removal, conflict
log, alias, shadow, or domain-row mutation behind.

One apply timestamp is captured at entry and shared by the domain rows written
by that envelope. Outbox rows minted during apply stamp their `created_at`
with fresh wall clock, and merge-loser tombstones' `deleted_at` diagnostics
may differ between merge paths; none of those timestamps participates in LWW
or GC decisions.

## Ordinary apply pipeline

For a normal domain or edge envelope, apply proceeds in this order:

1. Skip `ai_changelog` envelopes: the audit trail is device-local, so an
   inbound audit record is never applied.
2. Validate `payloadSchemaVersion`. A payload newer than the supported
   compatibility window defers.
3. Reject local-only kinds and validate the canonical entity id.
4. For composite edges, resolve each parent through permanent aliases and
   rebuild the composite id before any death or LWW gate.
4. Look up a permanent alias for the exact identity. Alias handling precedes
   ordinary tombstones and is described below.
5. Gate an equal-HLC mutation semantically, before the tombstone and LWW
   gates. An envelope whose version equals a local mutation at the same
   identity (live row or tombstone) is compared as a semantic mutation: an
   exact semantic replay skips; two DIFFERENT semantic mutations reusing one
   HLC return the `resolveEqualVersionCollision` repair obligation described
   under "Repair obligations". Grouped-register kinds (task, base calendar
   event) and the upsert-only series cutover pass through to their appliers'
   deterministic joins instead of the whole-row repair.
6. Gate against the exact ordinary tombstone. A strictly newer upsert
   supersedes the death barrier; an older upsert loses. A newer delete
   advances the death frontier without recreating a row.
7. Compare the local row version with the envelope HLC. A strictly stale
   mutation skips for whole-row kinds. For the grouped-register kinds a stale
   whole-row envelope still reaches its applier when it carries a winning
   independent register (see "LWW and conflict records").
8. For upserts, check hard dependencies after LWW. Missing parents return a
   typed deferral for the durable pending inbox.
9. For an admitted upsert, prepare its forward-compatible payload shadow before
   dispatch. A natural-key merge may delete the addressed identity inside the
   applier, so post-dispatch shadow storage is too late.
10. Dispatch to the registered typed applier and finalize any delete state.

An ordinary successful delete removes the live row and writes only this shape:

```text
sync_tombstones(entity_type, entity_id, version, deleted_at)
```

`sync_tombstones` contains death knowledge only. It carries no redirect target
or cross-type metadata.

## LWW and conflict records

Whole-row aggregates and independent children use entity-level HLC LWW.
Composite relations use their canonical composite identity. Parent-owned child
collections embedded in an aggregate payload are replaced or merged according
to that aggregate's typed applier.

`task` and base `calendar_event` rows are grouped registers, not whole-row
LWW. A task carries four independently versioned registers — content,
schedule, lifecycle, archive — and a base calendar event carries two —
content and topology. The row `version` is only the transport/delete
high-water mark: a whole-row envelope that is strictly stale on `version`
still reaches the typed applier when it carries a winning register clock, and
only that register's fields apply. Equal register clocks resolve through the
deterministic canonical-byte join, so opposite arrival orders converge.

Equal envelope HLCs are compared semantically before the tombstone and LWW
gates. An exact semantic replay is a skip. Two different semantic mutations
reusing one HLC produce the deterministic byte-max join of the local and
remote mutations as a contender and return the `resolveEqualVersionCollision`
repair obligation: the consuming transaction mints a strict-successor HLC,
applies the contender (which may carry the remote content), and re-emits the
canonical result. A child whose parent is deleted here is the exception: the
parent's delete marked it deleted at the child's own version, so seeing the
child's write again is not a second mutation and stays dropped. Promotion paths may explicitly accept equal versions where
needed to replay a retained forward-compatible payload.

Whenever local state wins a meaningful contest, `sync_conflict_log` records the
winner version, loser version/device/payload where permitted, timestamp, and a
typed resolution name. Conflict logs are local diagnostics, not synced state.

## Edits of one record on two devices

Lists, habits, tags, checklist items, daily reviews and habit check-ins carry
one version for the whole record. On its own that would let the newer copy
replace the older one, so a list renamed on one device and recolored on another
would lose one of the two changes. `ConcurrentEdits` prevents it without a
change to the wire: the device-local table `sync_shared_records` keeps the
fields iCloud was last known to hold for each record, taken from every record
the zone delivers or accepts.

When a record arrives from another device while this device still has an unsent
edit of it, both are compared with those fields. The newer version is the
starting point, and each group of fields that only the older one changed is
copied into it. Fields that describe one thing move together (a habit's cadence
and goal). A field both sides changed follows the newer version. The result goes
out through `resolveEqualVersionCollision` at a version above both, so for every
other device, whatever its app version, it is an ordinary newer record. A save
refused because the zone holds an older edit takes the same path (`.resave`).

The check-ins of a day are a count, so what each side added is added up, up to
the habit's goal. Reviews and check-ins are identified by their day, and two
devices can each create one; both then count as edits of an empty record.

One record replaces the other as before when the received record was written by
this device itself, when either side is not newer than the shared fields, and
when a newer app's record or fields are held for that kind.

Limits: a check-in whose reply was lost, and that another device built on before
this one fetched it, can be counted twice, up to the goal; and an edit that was
waiting to be sent when the app was updated to this table still follows the
newer version.

## Repair obligations

`Apply.applyEnvelope` can return `repairRequired` with a typed obligation that
the caller must discharge inside the same transaction that consumes the
envelope, before the engine state that covers the fetched records is
persisted:

- `reassertRequiredInbox`: a peer deleted the canonical inbox list. Keep the
  local row and replace the peer's shared delete record with an upsert whose
  HLC dominates the remote delete version.
- `reassertCalendarSeriesCutover`: reassert the upsert-only recurring-series
  boundary after an invalid peer delete targeted its CloudKit record.
- `propagateCalendarCleanup`: a durable cutover invalidated materialized
  calendar payloads or references. Replace every affected shared record with a
  strict-successor delete or current upsert.
- `propagateTaskRollover`: a task lifecycle decision normalized task-graph
  records. Re-emit every canonical task/reminder/day-root snapshot and
  dependency tombstone.
- `resolveEqualVersionCollision`: two different semantic mutations reused one
  HLC, or two devices edited one record. Apply the deterministic join at a
  freshly minted strict successor and enqueue the resulting canonical state.

Each obligation names the entity kinds its repair may mutate, so the caller's
reload/report surface covers every derived write rather than only the
triggering envelope's kind.

## Convergence re-emit

Some applies deliberately land a row that differs from the envelope's payload:
an older-schema envelope that omits an absence-preserved child collection
keeps the local children; a list delete re-homes the list's live tasks to the
inbox; a grouped-register join composes fields from both contenders. In each
case the applying device re-emits the complete merged snapshot at a fresh
dominating HLC so peers converge on the composed state instead of the
envelope's partial view.

The re-emit's fresh HLC can, in a one-round-trip window, overwrite a peer's
subsequent genuine edit that lands between the omitting envelope's version and
the re-emit's version — an accepted low-frequency trade-off with no cheap
mitigation.

A re-emit skips a row that holds a future-authored record: the held record
decides that row after the upgrade. Repairs of task lineage and calendar cleanup
skip it too, so one held row cannot roll back the page that touched it.

## A delete that loses to a later edit

Deleting a task, tag, habit or calendar event also deletes what is attached to
it: the deleting device sends a delete for each child it knows and then the
parent's, and a device that applies the parent's delete drops the children it
has. When another device edited the parent later, the edit wins, but its upsert
carries only the parent. `OutlivedDelete` puts the children back, and each
device does the part it can:

- **The device whose newer parent wins** skips the child deletes that belong to
  the losing one (same author, stamped at most five seconds before it, in the
  same page) and sends its children again at a new version. This also runs when
  a save meets the older delete on the server (`.resave`).
- **The device that deleted the parent** rebuilds the children it deleted with
  it from the delete records its outbox still holds, at the first version above
  the parent's delete. That beats every trace of the delete and loses to
  anything another device wrote to the child since.
- **A device that only applied the delete** removes the tombstones it derived
  from it. It cannot rebuild what it dropped or discarded, and CloudKit does
  not deliver those records a second time, so it sets the `refetchRequired`
  checkpoint and the transport fetches the whole zone again. A tag's delete
  removes its task links without a trace, so for a tag it always asks.

The children are restored after the whole page and the pending inbox have
applied, so a newer copy that arrived with the parent is not replaced.

Limits: the deleting device can rebuild children only while its outbox keeps
the deletes (seven days); a child the user deleted within five seconds before
deleting its parent comes back with the parent; and a child that is sent again
can replace an edit of the same child that a third device has not sent yet.

## Next occurrence of a repeating task

Completing or skipping an occurrence creates its successor on the device that
does it. Two devices can do that for the same occurrence before they sync, so
the rows they create must be the same rows:

- the successor's id derives from the occurrence and its series, and the ids of
  its copied checklist items and reminders derive from the successor and the
  copied row (`TaskRecurrenceSuccessorID`);
- a new successor takes its content, lifecycle and archive clocks from the
  occurrence as it was before the completion. It only repeats what that
  occurrence held, so work already done on the other device's copy, such as
  completing or renaming it, wins the merge;
- its schedule clock is the completion's own, so the later completion's date is
  kept. A date another task of the series already holds is passed over.

## Durable pending inbox

Missing hard dependencies and future-compatible envelopes are retained in
`sync_pending_inbox` with the complete envelope and typed reason. Retry is
event-driven by relevant local or inbound changes. HOLD-class future records do
not consume the ordinary retry budget.

Neither do failures the envelope did not cause. `ApplyError.dbTransient` covers
SQLite lock contention (`SQLITE_BUSY`, `SQLITE_LOCKED`) and a database suspended
so the process holds no App Group file lock while the system suspends it
(`SQLITE_ABORT`, `SQLITE_INTERRUPT`). Those refresh `last_attempted_at` without
bumping `attempt_count`. The distinction is load-bearing rather than cosmetic:
crossing the attempt cap promotes an envelope to a permanent conflict and
discards it, so charging the budget for attempts that never reached an applier
would drop inbound records because the app happened to be backgrounded. Any new
SQLite result code that means "try the identical envelope again later" belongs
in this class, not in the `db` default.

### Rejected versions

When a known record passes wire validation but fails deterministic apply
or cannot be encoded for the pending inbox, the receiver records its
type, ID and version in `sync_quarantine_blocklist`. This uses the same
identity as a version that exhausted retries. It retains no rejected
payload in the marker. The page can still commit healthy changes. The
marker is written after the rejected change rolls back and before the page
commits, so a failed page cannot leave a warning behind.

An empty sync pass, a duplicate delivery or an older version cannot
resolve the marker. A terminal inbound result for the same record at
the same or a newer version, or confirmation of a corresponding upload,
clears it. The existing retention horizon and restore rules still apply.
Quarantine can suppress parking the identical version again. A corrected
write should always carry a fresh version.

Settings warns while the device has quarantined versions and sync is
running. `get_sync_status` exposes `inbound_quarantined_count` separately
from queued uploads and deferred incoming versions. A dependency that
has yet to arrive is ordinary waiting. Records rejected before wire
validation count towards the pass's `undecodable` total only. Upgrading
does not recreate markers for records discarded by previous builds.

## Permanent entity redirects

An identity merge produces two independent facts:

1. the loser is dead as an ordinary domain identity; and
2. future references to that identity resolve to the canonical winner.

The second fact lives in:

```text
sync_entity_redirects(
  source_type, source_id, target_id, version, created_at
)
```

It is synced as the independent, upsert-only `entity_redirect` kind. It is not
a special tombstone. A wire redirect payload contains exactly
`source_type`, `source_id`, `target_id`, and `version`; its opaque wire id is the
digest of the source tuple.

Redirect invariants:

- source and target have the same supported aggregate kind;
- `target_id < source_id`, making cycles impossible for valid stored edges;
- only `tag`, `habit`, `memory`, and `habit_reminder_policy` may be aliased —
  the schema CHECK on `sync_entity_redirects.source_type` enforces the same
  closed set. Task identity collisions (duplicate recurrence-instance claims)
  fail closed through the tasks recurrence-instance UNIQUE index instead of
  merging, and calendar events never alias;
- the record is permanent and has no delete operation;
- competing targets union their complete terminal components at the
  lexicographically smallest terminal target. Any displaced live terminal is
  aggregate-merged and gains its own permanent alias/death record; changing only
  the original source alias would leave two live aggregates;
- chains are compressed to one hop, and every changed predecessor emits a
  dominating corrective alias upsert;
- a missing live/dead terminal target defers with zero side effects;
- a terminal target's ordinary tombstone satisfies the dependency: the alias is
  retained and any live source is suppressed rather than resurrecting data.

The transport ignores CloudKit record deletions, because Lorvex deletes records
only logically, as `delete` envelopes. A physically deleted `entity_redirect`
record therefore never removes the local alias, which stays permanent.

An alias may arrive in an earlier fetch batch than its target record. It stays
in the durable pending inbox; either a later live target upsert or a later target
tombstone satisfies the dependency and replays the alias.

A next-payload-generation alias is held whole rather than partially applied.
Identity aliases are irreversible control state, so unknown future fields cannot
be truncated and repaired later through an ordinary aggregate payload shadow.

When an ordinary envelope addresses an alias source:

- an upsert remaps to the terminal winner, rewrites identity-bearing payload
  fields, and then runs target tombstone, LWW, and FK gates;
- a delete is dropped. A delete authored against a stale loser identity must
  never be translated into deletion of the winner.

The delete of a merged record can also arrive in an earlier page than its alias.
Its children were dropped by then, although they belong to the winner. When the
alias lands and the winner is live, `OutlivedDelete.recoverChildren` removes the
derived tombstones and asks for the whole zone again; the alias then maps the
children to the winner.

Forward-compatible payload shadows follow the same alias path. The shadow that
belongs to the selected content participant moves to the winner as one complete
snapshot; fields from different participants are never unioned. Redirects never
cross entity types.

## Deterministic aggregate merge

Natural-key collisions for tag, habit, memory, and habit reminder policy use
`AggregateMergeEngine`.

- Identity winner: `min(id)`.
- Content winner: the canonical max-HLC participant, with min id on an equal HLC.
- Merge version: the smallest canonical HLC successor of all parent
  participants, using the dominating participant's suffix.
- Children: re-pointed with their own HLC floors preserved.
- `created_at` (tag, habit, habit reminder policy; memory has no such column):
  a min-register, neither content nor identity-pinned. A merge folds the winner
  to the participant-set minimum, and every apply of a payload addressed to the
  row — including a payload remapped through a permanent alias, and including
  LWW-rejected payloads — folds `min(existing, incoming)`. The fold uses only
  envelope-local information, so a peer that saw the alias before ever
  materializing the target row converges to the same floor as a peer that
  collapsed both live rows.

One atomic merge emits current state for all three independent facts:

- canonical winner upsert;
- permanent `entity_redirect` upsert for every loser;
- ordinary domain delete for every loser.

This means another device and a full-resync backfill do not need to
rediscover the original collision to preserve alias semantics.

## Transport boundary

`CloudSyncController` (`apps/apple/Sources/LorvexCloudSync`) wraps `CKSyncEngine`
and reaches the apply layer only through `CloudSyncEngineStore`:

- **Inbound.** Fetched `LorvexEntity` records are decoded. The decoded
  envelopes and the schema-ahead raw records go to `applyFetchedRecords` in one
  transaction; corrupt records are counted as undecodable and foreign record
  types are ignored. Inbound `ai_changelog` envelopes are ignored and CloudKit
  record deletions are ignored. The transport persists the engine state that
  covers a fetch only after its apply has committed, so a crash re-fetches
  records that the apply treats as replays.
- **Outbound.** The newest unsynced outbox envelope of each entity is sent, and
  older rows for the same entity are confirmed with it. `reconcileOutbound`
  commits each sent batch in one transaction: confirmed rows are marked synced,
  server winners are applied, equal-HLC and typed-join collisions are joined,
  and per-record failures are recorded. A `serverRecordChanged` conflict is
  classified as an exact replay (confirm), a schema-ahead server record (park
  it and hold the local intent), a server win, a local win (send again on top
  of the server's change tag), or a collision for `reconcileOutbound`.
- **Device-local audit.** `ai_changelog` is never uploaded: Core refuses to
  enqueue it, so it never reaches the outbox.

## Full-resync backfill

A device that uploads its whole database into a fresh zone (its first sync, a
newly adopted iCloud account, or sync turned back on after iCloud data was
deleted) calls `enqueueFullResyncBackfill`. It enqueues, at their stored
versions:

- every live syncable row and edge, parents first;
- every `sync_entity_redirects` row as an `entity_redirect` upsert;
- every ordinary tombstone as a delete, last.

`entity_redirect` tombstones are never emitted, and `ai_changelog` is never
enqueued. The backfill never mints a fresh HLC, and re-enqueuing at the stored
version is idempotent. It cannot overwrite a concurrent peer edit because a
record fetched with a version newer than every unsent row of its entity lends
those rows no change tag (`CloudSyncController.namesNewerThanTheirUnsentRows`;
the same rule covers a server record a send returns), so their save comes back
`serverRecordChanged` and the HLC merge decides. CloudKit
delivery order is not semantic: a missing alias target defers durably in the
pending inbox until its live row or tombstone arrives. Tombstones stay in
CloudKit for the life of the zone; deletes are not compacted. Nothing local is
discarded when an account is adopted: the local database is uploaded and
merged with the account's existing records by HLC.

## Payload shadows

When a supported newer payload generation contains unknown keys, the typed
known subset may apply while the original canonical payload is retained in
`sync_payload_shadow`. Preparation happens immediately before dispatch in the
same per-envelope savepoint. Outbound snapshots overlay the live known fields
onto the retained unknown object and preserve the higher payload-schema version.

An older-schema update cannot express an intentional clear for a field it does
not know. When it supersedes a same-identity row that carries a higher-schema
shadow, the shadow is retained and its base HLC advances atomically to the new
live version. The receiver then emits the complete merged snapshot at a fresh
dominating HLC. This makes a fresh peer recover the preserved value
instead of recreating only the legacy insert default.

Promotion is fail-closed. The shadow and live row must name the exact same HLC;
a missing row, corrupt version, schema-version value outside `1...UInt32.max`,
or any provenance mismatch leaves the shadow intact and emits diagnostics.

For a same-type natural-key collision, any participant payload shadow makes the
entire merge defer. The shadow contains fields this binary cannot interpret, so
even whole-row HLC arbitration cannot tell whether a field absent from an
independently-authored older-schema duplicate means preserve or clear. This
generic hold is present in the version-1 binary: after an upgrade promotes the
opaque fields and removes the shadows, the typed merge can proceed. Redirects
outside an aggregate collision still move one complete HLC-selected shadow;
unknown keys from different participants are never unioned.

Released payload contracts evolve only by optional top-level additions with
immutable legacy insert-default/update-preserve metadata. Cross-ID collision
aggregates (`habit`, `habit_reminder_policy`, `memory`, and `tag`) reject
additive field evolution by default: without persisted
per-field provenance, every collision needs an executable entity-specific
adapter and opposite-arrival-order convergence coverage. See
`schema/sync_payload/README.md`.

Calendar occurrence decisions add a related storage invariant. A base row has
no series linkage and owns both register clocks. A decision row has a nonempty
series id, the master's recurrence generation, a real original occurrence date,
and one of `replacement`, `cancelled`, or `inherit`; it owns neither base-event
register clock. Its UUIDv8 id is derived deterministically from that complete
address, so every device writes the same LWW identity for the same occurrence.
Shared domain validation covers sync, import and workflow writes, while SQLite
CHECKs/triggers make direct writers obey the same shape.

## Outbox recovery and future-record fences

`sync_outbox.disposition` distinguishes two non-retryable-by-default states
from ordinary pending rows:

- `retry_wait` keeps the full envelope and a bounded backoff schedule;
- `future_record_hold` preserves a local intent fenced by a future-authored
  CloudKit record, carrying that record's maximum HLC
  (`future_record_version`) and a durable `future_record_resolution` policy
  (`lww`, `remote_authoritative`, or `local_after_future`) for the upgraded
  build that eventually understands the opaque record.

A queued base calendar-event or task Upsert also carries the device-local
`sync_outbox.register_intent` bitmask (calendar: content/topology bits; task:
the four task-register bits). It is not wire data. Recovery re-authors only
the registers the local write actually changed; a zero-bit convergence/no-op
snapshot is discarded rather than resurrecting a remotely absent record.
During ordinary outbox coalescing, an old bit survives only when that
register's clock and every known field are byte-equivalent in the replacement
payload. This preserves a pending local content edit across a remote topology
winner without mislabeling remote content as local intent.

## Primary implementation and tests

- Pipeline: `core/Sources/LorvexSync/Apply.swift` and
  `ApplyEnvelopeFlow.swift`
- Permanent aliases: `EntityRedirect.swift`, `ApplyRedirect.swift`
- Aggregate merges: `AggregateMergeEngine.swift`
- Edits of one record on two devices: `ConcurrentEdits.swift`
- Deferred work: `PendingInboxDrain.swift`
- Full-resync backfill: `FullResyncBackfill.swift`
- Transport: `apps/apple/Sources/LorvexCloudSync/CloudSyncController*.swift`
  and `docs/decisions/cksyncengine-transport.md`
- Schema authority: `schema/schema.sql`
- Focused contracts: `EntityRedirectTests.swift` and the per-aggregate merge
  test suites
