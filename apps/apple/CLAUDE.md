# CLAUDE.md — Lorvex Apple

Start with the [repository rules](../../CLAUDE.md). Run the commands below
from `apps/apple`. The [architecture guide](docs/architecture/apple-native-architecture.md)
explains the surfaces and service boundary. For the current target graph run
`swift package dump-package`. The domain and storage package is in `core/`.

- Use Xcode 27.x for the SDKs, App Intents metadata and signing tools.
  Set `DEVELOPER_DIR` for the shell. Run `script/doctor.sh` on a new machine.
  SwiftPM covers Mac development. Device and simulator builds use XcodeGen.
- Keep intelligence in external MCP clients. Use the existing Swift SDK
  types and Lorvex's protocol layer ([decision](../../docs/decisions/mcp-protocol-layer.md)).
  Use Swift Markdown for parsing. `script/verify_apple_strategy.py` checks
  both libraries on the shipping targets.
- For previews use `LorvexPreviewCoreFactory` with the in-memory service.
  Exercise real workflow and storage code with sample data.

Sync is multi-master: macOS and iOS each hold a full on-disk DB and sync
peer-to-peer via CloudKit (HLC clocks + last-writer-wins), so no single device is
authoritative. The watch is the exception — it has no DB and is a read-only
snapshot client of its paired iPhone, forwarding mutations via WatchConnectivity
(`LorvexWatchMutation`); the phone applies them and pushes a fresh snapshot (so
"the phone is the source of truth" holds for the watch only). Widgets
read the App-Group-shared snapshot file written by the host app on the same
device.

---

## Core Design Rules

1. **AI-first.** The MCP host (`LorvexMCPHost`) is the primary write interface.
   The SwiftUI app is primarily a read surface with minimal human actions.
2. **Every MCP mutation must pass through the canonical `ai_changelog` funnel.**
   `SwiftLorvexCoreService`'s write surface writes the `ai_changelog` row inside
   each mutation's transaction (`ChangelogWrite` in `LorvexWorkflow`). The sole
   privacy exception is the user's explicit `off` retention policy, which stops
   recording and clears retained entries. Any new write path must still route
   through the canonical funnel; it may not invent an independent bypass.
3. **Canonical task sort key: `priority_effective ASC, due_date ASC NULLS LAST, id ASC`.**
   All task list queries must honour this key. Per-view deviations (e.g.
   date-first for the scheduled timeline view) are permitted only when documented
   in `../../docs/design/SORT_KEYS.md`.
4. **`ai_notes` is AI-only. Never human-editable in the UI.**
   The `aiNotesContent(task:)` view in `TaskDetailNotesSection.swift` renders
   read-only with a visual distinction (tinted background, italic rendering). No
   `TextField` for ai_notes anywhere in the UI. The MCP tools `set_task_ai_notes`
   and `return_task` (the result an assistant hands back with a task) are the
   only write paths.
5. **Idempotency-key + checksum mismatch is always rejected.**
   Reusing an idempotency key with a different payload is an error, not a replay.
   The MCP host's process cache is an optimization; the authoritative guard is
   an atomic durable claim inside the same `BEGIN IMMEDIATE` transaction as the
   domain mutation, before its body runs. See
   `../../docs/design/SYNC_APPLY_SEMANTICS.md` for the full contract.
6. **SECURITY: Prompt-injection fencing on user-supplied strings in MCP responses.**
   `get_task`, `list_tasks`, `get_overview`, and any new read tool that returns
   user-controlled text must use a `ToolDefinition` response-fencing policy.
   The shared policy applies `SecurityFencing.fenceValue(_:)` to the structured
   response, wrapping user content in ⟦user⟧…⟦/user⟧ sentinels (U+27E6/U+27E7).
   Never fence system-controlled fields (IDs, enums, timestamps). Tests verifying
   fence application are required for any new user-content response field.
7. **Rich return values from MCP tools.** Every write operation returns the
   complete updated object(s). Never `{success: true}` equivalent.
8. **Apple platform quality.** Write UI like Apple wrote it: native light/dark,
   correct modal hierarchy, system font, system icons, correct focus rings,
   keyboard navigation, accessibility labels. No third-party UI libraries.
9. **No cross-platform compromises.** This repo is Apple-only. Never add
   Windows/Linux/Web/Tauri shims.
10. **One concern per file.** `AppStore` is split across `AppStore*.swift` by
    domain (actions, state, derived state). Follow this pattern everywhere —
    split by *concern*, when a file starts doing two things, not by line count.
    Follow the [file-size policy](docs/CONTRIBUTING.md#file-size) for source,
    scripts and tests. Keep explanatory comments and cohesive units intact.
11. **`LorvexCoreServicing` is the write contract.** Every mutation goes through
    the protocol. UI never writes to SQLite directly.
12. **Review the interaction as carefully as the layout.**
    - **Declutter ruthlessly.** Remove redundant or low-value affordances: no
      duplicate actions (e.g. a "capture" button when a global ＋ exists), no
      manual-refresh buttons (sync/pull-to-refresh handle it), no decorative
      chevrons on rows whose tappability is already obvious, no counts that
      merely restate the list below them. Every element must earn its place.
    - **Make affordances match expectations.** A leading circle on a task row is
      a checkbox — tapping it must complete the task. Don't show data the user
      can't act on, or actions that belong on another surface.
    - Use the Reduce Motion helpers and the timing tokens in
      [the design system](docs/design/DESIGN_SYSTEM.md). Check loading,
      empty, error, focus and completion states alongside the happy path.
    - Follow [headless visual review](docs/development/VERIFICATION.md#headless-visual-review)
      for Mac, iPhone, iPad, Watch and widgets. Never open Simulator.app,
      activate windows or send keystrokes. Batch light captures, inspect
      each one critically and finish with a dark sweep.
13. Use the [public contact and privacy rules](../../CLAUDE.md#repository-and-privacy).
14. **Finish work on `next`, and release few versions.** Each piece of work is
    committed, pushed and merged into `next` once it is verified; local code
    alone does not finish it. The owner wants long development and few versions
    (2026-12-22), so a build goes out when
    [the conditions for a version](../../docs/development/WORKFLOW.md#when-a-version-is-released)
    hold, not after each fix. A release then includes the new iOS and macOS
    TestFlight builds and confirming processing and tester availability. Follow
    `docs/release.md`; retain the signed source commit, validation evidence and
    test notes. A narrower instruction from the controlling session takes
    precedence.
    [Preserve pending App Store submissions](docs/release.md#preserve-pending-app-store-submissions)
    on each platform unless the owner explicitly approves that withdrawal.
15. **The main app is the sole CloudSync owner on each device.** Only the
    macOS or iOS/iPadOS main app may construct or run
    `CloudSyncController`. MCP, widgets, App Intents, watchOS,
    and other helpers read or mutate the managed local store through
    `LorvexCoreServicing`; canonical mutations atomically enqueue outbox work
    for the main app to upload later. Those targets must not depend on
    `LorvexCloudSync`, import CloudKit, fetch or send records, or delete
    zones. A future background sync daemon is an
    explicit architecture change that requires a new ownership design, not a
    topology to support speculatively.

---

## Coding Standards

### Swift

- Swift 6 strict concurrency. All types crossing actor boundaries must be
  `Sendable`. Prefer `actor` for mutable shared state.
- `@MainActor` on all `ObservableObject` stores and SwiftUI view models.
- Prefer `async/await` over completion handlers. No Combine unless extending an
  existing Combine surface.
- No `force unwrap` (`!`) except in `#Preview` and test fixtures.
- `guard let` / `if let` over optional chaining chains longer than two levels.
- Use `@Observable` for view models. Guard APIs introduced after the relevant
  platform's deployment target with an availability check.

### Naming

- Views: `<Domain>WorkspaceView`, `<Domain>DetailView`, `<Domain>Row`,
  `<Domain>Sheet`
- Store extensions: `AppStore<Domain>Actions`, `AppStore<Domain>DerivedState`
- MCP catalogs: `<Domain>ToolCatalog` (schema) + `<Domain>ToolHandlers`
  (implementation)
- Protocols: noun or adjective + `ing`/`able` (e.g., `LorvexCoreServicing`)
- **`LorvexMobile` `Mobile*` vs `MobileStore*`:** `MobileStore<X>` names types
  that take a `MobileStore` and drive mutations / observe its state (the
  store-bound surfaces and their action extensions —
  `MobileStore<Domain>View`, `MobileStore<Domain>Actions`). `Mobile<X>` names
  store-agnostic value types and presentational components that take plain
  data, not the store (`MobileTaskRow`, `MobileCalendarDraft`,
  `MobileHomeSnapshot`). When a view needs the live store, prefix it
  `MobileStore`.
- **Accessibility identifiers are dot-separated**, hierarchy first, each
  segment lowerCamelCase: `surface.region.element` (e.g.
  `tasks.header.scope`, `task.detail.inspector.close`, `today.row.batchSelect`).
  No kebab-case. The shared `InspectorCloseButton` uses the parallel
  `<surface>.inspector.close` across task / habit / calendar.

### Platform `#if` idioms

Use the narrowest condition that states the real constraint:

- `#if os(iOS)` — iPhone/iPad-only behavior and iOS-only SwiftUI API.
  `LorvexMobile` also compiles for macOS under SwiftPM, so iOS-only modifiers
  (`.keyboard` toolbars, `.navigationLink` picker style, haptics) need this
  guard. Prefer it over a bare `canImport(UIKit)` so the intent is explicit.
- `#if os(macOS)` — AppKit-only behavior in shared modules.

### Comments

Default: no comments. Add one only when the WHY is non-obvious — a hidden
constraint, a subtle invariant, a platform quirk, a workaround for a specific
bug. Describe the current state, not the history. No "previously / originally /
was changed in phase N" narration.

Docstrings must be self-contained. A reader landing on a type via hover should
understand the contract from the docstring alone — not by reading the
implementation or fetching another file.

---

## Development Workflow

### Principles

1. **Be autonomous.** Analyze, decide, execute. Pause only for a decision that
   is hard to undo or that changes scope or direction.
2. **Think before building.** Settle the design and its hard cases in writing
   first, so reasoning decides the contract rather than trial and patch.
3. **Effort in proportion.** Spend verification, review, and documentation
   where they change an outcome. A change is done when it is correct, verified
   once as a whole, and its docs match the code.
4. **Finish what you touch.** A fix removes the dead code and stale comments it
   leaves behind, and a refactor does not stop half-way. Unrelated cleanup is
   its own change.
5. **Self-review once before finishing:** correctness first, then leftovers
   (dead code, stale comments, unused imports).
6. **Read the documentation before using an unfamiliar API:** Apple's for
   SwiftUI and AppKit, the MCP specification and the swift-sdk's for MCP.
7. **Prefer a behavior test to a source pin.** `source_hygiene_rules.py` holds
   the few rules about the source itself (a banned API, a modifier another one
   needs), for a whole tree where possible. Behavior, layout and wording belong
   in a test that runs or draws the code and survives a refactor. When a
   refactor meets a pin that only restates the implementation, delete the pin
   instead of rewording it.
8. **Fix the whole class, or file it.** When a bug's cause can recur
   elsewhere, search both apps for every instance and fix them in the same
   change. An instance left unfixed, and any defect noticed along the way,
   even one unrelated to the change, gets a GitHub issue with what is known.
   A known problem never lives only in a PR's out-of-scope note or a chat.

### Development and verification

- Read recent changes and the relevant roadmap entry. Start with a targeted
  reproduction. Skip a full baseline run on a verified commit.
- During iteration run `script/verify_swift.sh --changed`, which runs the tests
  that name what differs from `next`, or `--filter <SuiteName>`. Use [the build and test guide](docs/development/VERIFICATION.md#builds-and-tests)
  for platform builds, catalog compilation and device-only checks.
- Use `script/swift_style.py --fix` for Swift layout. It skips frozen backup
  files. The [style check](docs/development/VERIFICATION.md#swift-style) runs in the static tier.
- Run `script/verify_static_gates.sh` before pushing and before a release build.
  It includes the script tests. For changed string interpolations also run
  `script/verify_localization_arguments.py`.
- The whole gate runs hosted on each push to `next`: read its result before the
  next merge. Run `script/verify_swift.sh` here in full only before a release or
  when the hosted machines are not available, with `--core` when `core/`
  changed. Test with injected temporary stores. Keep preview and test
  overrides out of production.
- Other sessions build on this Mac. The build and test scripts wait for each
  other through `script/heavy.sh`; put it before a bare `swift build`,
  `swift test` or `xcodebuild`
  ([several sessions on one Mac](../../docs/development/WORKFLOW.md#several-sessions-on-one-mac)).
- For UI work, inspect captures (rule 12). Remove superseded test products.
  Review the diff and commit the verified change with a descriptive message.
- Reserve `script/verify_all.sh` for releases, metadata, entitlements and
  packaging on an isolated Mac. It launches the app against the managed store.
  **On a Mac with real data, use only the static tier of that gate and
  `script/package_dmg.sh --skip-runtime-verification` for a DMG.** The full
  runtime check resets local data. Record any skipped verification.
  See [release procedures](docs/release.md) before signing or distributing.

### Common Pitfalls

`docs/development/ENGINEERING_TRAPS.md` lists the SwiftUI, AppKit, UIKit, and
data-flow traps this codebase has met, each with its rule; read it before
changing views, sheets, gestures, async store code, or sync.
`docs/development/VERIFICATION.md` covers test-suite quirks, the probe suites,
and every headless capture option.

- **Swift 6 concurrency:** `@MainActor` isolation does not automatically apply
  to closure captures. Annotate explicitly or use `Task { @MainActor in … }`.
- **`@Observable` vs `ObservableObject`:** do not mix in the same view graph —
  pick one per feature tree.
- **WidgetKit:** Widget code must not import AppKit. `LorvexWidgetViews` and
  `LorvexWidgetKitSupport` must remain platform-neutral (macOS + iOS + watchOS).
- **MCP tool definitions:** New tools require one entry in the matching domain's
  `*ToolDefinitions.swift`. That typed entry binds the catalog schema, handler,
  read/write + idempotency metadata, and response-fencing policy; listing and
  dispatch are derived from it. Never add a parallel name switch or allowlist.
- **Core service calls are async throws.** Every `LorvexCoreServicing` call must
  be awaited and errors surfaced — never silently dropped.
- **Storage is always the managed App Group store.** There is no external-DB
  selection: every surface (app, MCP helper, widgets, App Intents, notifications)
  resolves the managed database via `DbLocator`. The only injection is the
  unsandboxed dev `LORVEX_APPLE_DB_PATH` env override, resolved directly by the
  core (never persisted or bookmarked). Portability is export/import.
  `ManagedStorageInvariantTests` pins this.
- **Settings import runs beside the sync engine, not inside a sync boundary.**
  Shipping surfaces call `AppStore.applyDataImport` /
  `MobileStore.applyDataImport`, never `LorvexDataImporter.apply` directly.
  With sync live, the store runs one best-effort sync pass first so the
  importer's skip-if-present decisions see the other devices' latest rows, then
  imports, then refreshes. SQLite transactions serialize the importer's writes
  against the engine's inbound applies, and last-writer-wins settles any
  overlap. Imported rows reach CloudKit through the outbox like any other
  mutation. The only rejection is `LorvexDataImporter.BusyError`, thrown while
  another import, factory reset, or iCloud-data deletion is running. The
  importer commits record by record: atomic per semantic unit, not across the
  whole archive.
- **App Group container:** Widget and app share a group container only when
  `LORVEX_WIDGET_APP_GROUP_ID` / `LorvexWidgetAppGroupID` is explicitly set.
  Default local builds use a no-op publisher to avoid repeated permission
  prompts.

### Next steps and references

For ongoing improvement, use [Choosing the next change](../../ROADMAP.md#choosing-the-next-change).
Stop after completing a bounded request.

- [Project contracts and design decisions](../../docs/INDEX.md)
- [Apple documentation index](README.md#documentation)
- [MCP client setup](docs/setup/ASSISTANT_MCP_SETUP.md)
- [Release triggers](docs/execution/CI_RELEASE_TRIGGER_POLICY.md)
- [New machine](../../docs/development/NEW_MACHINE.md)
