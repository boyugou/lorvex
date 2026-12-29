# Release

Lorvex Apple has a fail-closed production Developer ID DMG path and a separate
Mac App Store package path. Local app/ZIP packaging remains for development and
CI only. The full verification gate also
builds the `LorvexMobileApp` and `LorvexWatchApp` SwiftUI
entry targets and checks the mobile, watchOS, and Widget metadata
contracts. It also
verifies the XcodeGen project that defines the iOS app, embedded Widget and
Focus Filter extensions, and watchOS app. The repo has simulator packaging
scripts for iOS/iPadOS and watchOS; they preflight the local Xcode
SDK/runtime installation before building, installing, and launching the app on a
simulator.

## Preserve pending App Store submissions

Check each platform separately when submitting an App Store update. Leave
`WAITING_FOR_REVIEW` and `IN_REVIEW` submissions in place. Apple
[restarts review after withdrawal and resubmission](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/remove-a-submission-from-review/).
Continue GitHub, TestFlight and any unblocked platform independently.
Record which build remains in review and which changes are deferred until
the next submission.

A request to ship the latest version or a previous withdrawal approval
does not authorize cancellation. If a serious defect makes the pending build
unsafe to ship or Apple requires a replacement, explain the issue and time
already waiting. Obtain explicit approval for that specific withdrawal.

## Schema freeze — arm before every public archive

The version-1 baseline schema is pinned on real devices and must never be
re-seeded: `schema/migration_policy.json` carries `launched: true`, so the
schema-freeze tripwire is armed. Before archiving each App Store / Developer ID
public build:

- [ ] Run `./script/verify_schema_freeze.py --arm`. This atomically freezes the
  shipped `checksums.lock` entries and sync-payload manifest hashes into the
  policy file's `frozen_baseline`, so every migration and payload-contract
  version the build ships is captured. Review and commit the small
  captured-baseline diff; the archive gate rejects a migration or
  payload-contract version that the release policy has not captured.
- [ ] Never regenerate a released baseline checksum
  (`./script/verify_migration_ladder.py --seed` on an existing entry; the script
  refuses to run while `launched` is `true`). Change the schema only
  by appending a numbered migration to the canonical `schema/migrations/`
  directory (new `NNN_<name>.sql` + a new lock entry + a byte-copy into the Apple
  embed; see `schema/migrations/README.md`). Never
  edit a released `schema/sync_payload/NNN.json`; append the next manifest and
  bump `LorvexVersion.payloadSchemaVersion` for a wire-field change.
- [ ] Treat backup version 1 as a released compatibility contract. The exporter
  may advance later, but `LorvexDataExportPayload.supportedFormatVersions` and
  `ExportManifest.supportedSchemaVersions` must retain `"1"` and route it to its
  explicit decoder. Do not regenerate the committed
  `Tests/Fixtures/BackupFormat/` v1 fixtures; their decode tests are the proof
  that a first-release JSON or ZIP backup remains readable by future builds.

`./script/verify_schema_freeze.py` runs on every gate and fails any mutation of a
released migration identity (filename plus checksum) or sync-payload contract; it
is an advisory no-op only while `launched` is `false`. See
`../../../docs/design/SCHEMA_OPTIMALITY.md` → "Migration model".

## Production Developer ID DMG (default direct-distribution artifact)

```bash
./script/package_dmg.sh
```

This command has no ad-hoc or pre-freeze fallback. It requires a Developer ID
Application identity, expected team, notarytool credentials, explicit
Developer ID provisioning profiles for the app/helper/widget, and production
CloudKit/App Group portal authorization. It also requires a clean Git worktree
so the evidence names reproducible committed source. It builds Release arm64 binaries,
injects profile-authorized application/team identifiers, uses secure
timestamps, notarizes/staples the app payload and the signed outer DMG, mounts
the final disk image, installs that mounted app at `/Applications/Lorvex.app`,
proves installed content identity, permanently resets the production App Group
plus the app's defaults/private CloudSync state without backup or restoration,
cold-launches the exact installed main executable with saved app/window
restoration disabled, verifies LaunchServices and Widget PlugInKit registration,
and then performs a destructive helper write smoke through the real production
App Group. After the smoke removes its own rows, the pipeline performs the full
destructive reset again and cold-launches/reverifies the same installed app; the
retained runtime evidence therefore describes the final clean state, not the
temporary smoke state. That final probe waits for an empty, post-reset Widget
snapshot at the new storage generation, which is published only after the app's
Spotlight/reminder/badge refresh fan-out completes, and rejects any remaining
MCP smoke content. It also opens the recreated SQLite store read-only and proves
the exact smoke task, habit, and list rows are absent. Set
`LORVEX_PRODUCTION_INSTALL_PATH` only when a
release machine needs a different existing, writable, absolute `Lorvex.app`
destination; the script is noninteractive and never invokes `sudo`.

On a Mac that holds real Lorvex data, run
`./script/package_dmg.sh --skip-runtime-verification` instead. It builds,
signs, notarizes, staples, and verifies the final DMG exactly as above,
including the read-only checks of the mounted image, then stops: nothing is
installed, launched, quiesced, or reset, so
`LORVEX_ALLOW_DESTRUCTIVE_APP_GROUP_RESET` and the install path are not used.
It writes the `.sha256` beside the DMG and `runtime-verification-skipped.txt`
in the evidence directory in place of `release-evidence.json`, which requires
the runtime proof.

The artifact is
`dist/Lorvex-macOS-<version>+<build>-arm64.dmg`; its sibling `.sha256` and
`dist/release-evidence/<artifact>/release-evidence.json` are part of the
release record. See `docs/DISTRIBUTION.md` § "macOS — production Developer ID
DMG" for the required environment. Existing local Lorvex data on the release
machine is deliberately erased, and an existing app at the install path is
replaced; no backup/move/restore step exists. The shipped app contains no
automatic install/upgrade reset. Production outputs are immutable: if the exact
version/build DMG, checksum, or evidence path already exists, the command fails
instead of replacing it and `BUILD_VERSION` must advance. Move any differently
named retained `dist/Lorvex-macOS-*.dmg` releases out of `dist` first: an
unexpected Lorvex DMG also makes packaging fail rather than leave an ambiguous
unsigned candidate beside the production image.

The clean cold launch reconciles the empty database into Spotlight, widgets, and
badges. On the normal successful empty-store refresh, the reminder schedulers
also replace Lorvex-owned pending task/habit requests with empty sets and remove
orphaned snoozes. The external harness cannot inspect that app-owned
`UNUserNotificationCenter` namespace directly, so it does not claim notification
attestation. In particular, notifications macOS had already delivered remain
OS-owned history: the ordinary launch path intentionally does not call the
in-app factory-reset-only delivered-notification eraser. Use a dedicated clean
release account/machine when an empty Notification Center is part of the manual
release evidence; no production launch argument or hidden test hook is provided.

## Local development archive

```bash
./script/archive_local.sh
```

This development/CI command builds `dist/Lorvex.app`, creates
`dist/Lorvex-1.0.0+1.zip`, emits
`dist/lorvex-apple-mcp-client.json`, writes
`dist/lorvex-apple-release-manifest.json`, extracts the archive, and verifies
repository contracts. It is not the public Developer ID artifact because it
does not require the armed freeze, production profiles, final-DMG notarization,
or final mounted-artifact evidence:

- pre-package quality gates for Apple-only strategy, core service coverage,
  and hotspot limits
- app bundle structure
- Mach-O load-path safety for the app binary, helper, and widget
- generated MCP client config points at the bundled helper
- generated MCP client config points at an executable bundled helper
- generated MCP client config carries Apple-only Swift-native MCP metadata and
  explicitly forbids a Rust MCP server fallback
- release manifest records the MCP client config generator, verifier, Python
  test glob, and database environment keys
- release manifest records quality gate verifiers for core service coverage,
  hotspot limits, Apple-only strategy, build matrix coverage, CloudKit sync
  readiness drift checks, system entrypoint drift checks, MCP client config
  validation, MCP stdio smoke coverage, Swift MCP tool catalog drift checks,
  user documentation drift checks, and release manifest self-verification
- release manifest records install-package quality gate verifiers for Mach-O
  distribution load paths and codesign entitlements
- release manifest records WidgetKit integration metadata for the embedded
  Home Screen widget and the Control Widget kind/display contract
- release manifest records CloudKit sync readiness metadata: outbound record
  export, private database subscription, remote-change refresh, and
  change-token checkpointing are ready; inbound record application is ready
  with conservative field-level remote/local merge. A Lorvex CloudKit remote-change
  push makes `CKSyncEngine` fetch the private record-zone changes, and the
  store commits the decoded records through the Swift sync engine before the
  normal app refresh. Core planning entities
  including tasks, lists, habits, calendar events, memory, and daily briefings
  have outbox export and inbound applier coverage.
- app bundle and nested Widget extension both include
  `PrivacyInfo.xcprivacy`, declaring no tracking, no collected data types, and
  the approved UserDefaults required reason used for local settings/state
- Swift MCP tool catalog contract: the release manifest records the expected
  tool count from `script/expected_mcp_tools.py`, and
  `script/verify_mcp_tool_catalog.py` proves that the typed tool-definition
  registry contains that exact unique set with valid write/idempotency metadata
- release manifest metadata, artifact paths, archive size, and SHA-256
- release manifest strategy: Apple-only across macOS, iOS, iPadOS,
  watchOS, WidgetKit, and App Intents; Swift-native MCP; no CLI product,
  no Rust at runtime, and system appearance instead of a cross-platform theme
  system
- Mach-O load paths are distribution-safe
- code signature validity
- hardened runtime flag
- absence of AppleDouble `._` sidecar files

## Apple Simulator Packaging

```bash
./script/verify_apple_simulators.sh
./script/verify_mobile_simulator.sh
./script/verify_watch_simulator.sh
```

These scripts generate an Xcode project from `Config/XcodeGen/project.yml`,
build `LorvexMobileApp` for iOS Simulator or `LorvexWatchApp` for watchOS
Simulator, check the generated app bundle metadata, install it on the
configured simulator, launch it, and terminate it. The generated iOS project
also contains the embedded `LorvexWidgets` target with the real
`WidgetBundle` entrypoint and the separately signed
`LorvexFocusFilterExtension` App Intents target.
`verify_apple_simulators.sh` runs the two platform-specific simulator
verifiers plus `verify_mobile_release_link.sh`
— an unsigned Release device-graph build (`-configuration Release -destination
'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO`, a thin wrapper around the
shared `verify_release_link.sh`) that catches Release-only compile/link
failures invisible to Debug/simulator builds and to SwiftPM's single-unit
link, including API calls gated behind an OS version newer than the
platform's deployment-target floor — as the aggregate local Apple platform
gate, printing a per-check summary before returning. If one or more checks
find their simulator runtime or platform SDK unavailable, it returns 78 after
running every check so the missing-environment list is complete.
`verify_xcodegen_project.sh` also emits and verifies
`dist/lorvex-apple-platform-manifest.json`, which records the iOS,
watchOS, Watch complication, Widget, Focus Filter, and shared App Intents targets, bundle ids, Info.plists,
entitlements, simulator verifier scripts, the aggregate simulator verifier, App
Group, CloudKit container, URL scheme, XcodeGen drift checks for bundle ids,
Info.plists, entitlements, and product names, and shared quality gate verifiers
for Apple-only strategy, build matrix coverage, system entrypoints, core service
coverage, hotspot limits, MCP client config validation, MCP stdio smoke
coverage, Swift MCP tool catalog drift checks, user documentation drift checks,
Mach-O distribution load paths, codesign entitlement checks, and release
manifest self-verification.

Set `LORVEX_IOS_SIMULATOR_NAME` to choose a different simulator name. If Xcode's
installed simulator SDK and CoreSimulator runtimes do not match, the
platform-specific script exits before building and prints the available
destinations, SDKs, and runtimes.
Set `LORVEX_WATCH_SIMULATOR_NAME` to choose a different watchOS simulator.

## Standalone ZIP notarization preflight (diagnostic utility)

```bash
./script/notarize_archive.sh --preflight
```

This utility is useful for diagnosing a manually assembled Developer ID ZIP;
it is not the supported final DMG release command. The preflight checks that the archive exists, the archive is readable, the app
inside the archive byte-matches `dist/Lorvex.app`, its signature verifies,
hardened runtime is enabled, and Xcode's `notarytool` and `stapler` are
available. It also verifies Developer ID Application authority, a common
TeamIdentifier, and a secure timestamp on the top-level app and every nested
executable. Set `APPLE_TEAM_ID` to require an expected team; without it,
preflight derives the team from the app signature and checks the nested code
against it. Preflight performs no notary authentication or network submission,
so it cannot prove credential validity or Apple-service acceptance. To submit,
set `APPLE_TEAM_ID` and use the same notary credentials as the DMG command.

Release manifest verification also opens the zip archive and rejects AppleDouble
sidecar files, `__MACOSX` metadata entries, symlink entries, and entries outside
the top-level `Lorvex.app/` bundle. The archive must contain the app
executable, privacy manifest, bundled MCP helper, and Widget extension files.
The core is statically linked Swift, so no dylib is bundled.

## Mac App Store

```bash
./script/archive_mas.sh --preflight
./script/archive_mas.sh --package
```

The Mac App Store path signs `Lorvex.app` with
`Config/LorvexAppleCloudKitAppStore.entitlements`, requires the app and MCP
helper distribution provisioning profiles to be embedded, verifies CloudKit
service, the `iCloud.com.lorvex.apple` container, and
`com.apple.developer.aps-environment=production` (the native macOS
push-entitlement key), then builds the package with `productbuild` and signs
it with `productsign`.

CloudKit production schema promotion and App Store Connect provisioning remain
human-gated release requirements. The release manifest records both the runtime
CloudKit sync readiness and the separate production release readiness gate, so
shipping docs cannot claim production CloudKit is ready before those account-side
steps are complete.

## TestFlight builds

One iOS upload carries the iPhone, iPad, and embedded watch apps; the Mac App
Store package is the second channel. `script/release_testflight.sh` runs both
in parallel and reads every credential and signing identity from
`secrets/apple-developer.env` (see `docs/development/NEW_MACHINE.md` at the
repository root). Release with Xcode 27.x, the toolchain that also builds and
tests the source. `script/doctor.sh --release` checks the toolchain and the
credentials before anything builds.

API authentication uses `ASC_KEY_ID`, `ASC_ISSUER_ID`, and `ASC_KEY_PATH` from
the ignored environment file for validation, upload, and processing status as
well as Xcode provisioning. The issuer ID is on App Store Connect's Users and
Access → Integrations → App Store Connect API page; it is distinct from the
Developer Team ID. The key file stays private on the release Mac. API mode
requires no account password. A partial API configuration fails explicitly;
it never silently falls back to another account. Legacy `APPLE_ID` plus
`APPLE_PASSWORD` (or an exported `APPLE_APP_PASSWORD`) remains supported, with
the password passed through an environment reference rather than command args.

Before another batch on a busy release day, count the last 24 hours of
Beta App Review submissions by platform. Use each submission's
`submittedDate`. Upload times and skipped build numbers give the wrong
window. If the [submission limit](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/)
is full, group routine changes for the next opening. For urgent fixes or
a requested internal rollout, keep the external retry separate from the
upload. See [build 241](../../../docs/releases/1.0.7-241.md).

1. Verify the tree: `script/verify_swift.sh` (build, catalog compile, and the
   full suite; add `--core` when `core/` changed) and
   `script/verify_static_gates.sh`. Apple package validation cannot establish runtime behavior.
   Check local tests and hosted CI against the release source. On a new
   Mac, `script/doctor.sh --release` first.
2. If a migration or sync payload manifest is new, arm the schema freeze first
   (the section above) and commit it; the archive scripts refuse an unarmed
   ladder.
3. Run `script/bump_build.py` (or `script/bump_build.py <number>`). It edits
   each file that holds the build number with one exact replacement that must
   match once, never PlistBuddy `Set`, which re-sorts the plist and deletes its
   comments, and then runs `script/verify_app_metadata.py`, which names any file
   that disagrees. Keep the marketing version within a beta train. Start a new train
   for a new store version. Run the AppMetadata tests, commit, and push the verified source to
   GitHub. Merge verified changes to `main` independently of distribution.
   Use the pushed source for each requested or meaningful beta. The hosted gate runs on that push. The
   steps up to the upload do not wait for it; read its result before the build
   goes to testers.
4. `script/release_testflight.sh validate <log-dir>` archives and signs both
   channels and has App Store Connect validate each package, without
   uploading (about 15 minutes). The archives compile the working tree, so
   leave it untouched until validate finishes: an edit made while it runs can
   land in a package whose build commit does not contain it. Then
   `script/release_testflight.sh deliver
   <log-dir>` checks the host app's bundle ID, marketing version and build
   inside each package and compares its SHA-256 with the recorded Apple
   validation in `dist/testflight-validation/`. A changed package requires
   an explicit validation. If the receipt is missing (including archives
   from earlier releases), the script validates the staged copy with Apple
   before uploading it. Both delivery IDs are printed. `upload` archives,
   validates and uploads in one run. Each channel stops at its first failing step, and a step that fails
   with a transient network error (a lost connection, a 502, 503, or 504) runs
   once more first. Credentials are masked in every log. Keep the Mac on AC
   power: an upload cut off by a low-battery sleep fails when the Mac wakes,
   and `deliver` then has to be run again.
5. `script/release_testflight.sh poll <ios-id> <mac-id> <log-dir>` waits until
   both builds have `"import-status" : "VALID"` and a build status of
   `VALID`, `VALID_BINARY`, or `BETA_INTERNAL_TESTING`. `VALID_BINARY` can sit
   next to an import status of `PROCESSING` for several minutes; wait for the
   import status. Match status values with their quotes, because `VALID` is
   also a substring of `INVALID_BINARY`.
6. Save the English and Simplified Chinese "What to Test" notes on both new
   builds, then read them back. Confirm the builds belong to the existing
   tester groups and their internal build state is `IN_BETA_TESTING`;
   processing `VALID` alone does not prove tester availability. Retain the
   source commit, package checksums and the final App Store Connect status
   alongside the ignored local release logs. Record beta delivery on GitHub against the exact source commit.
   Include both expiration dates in a comment titled `TestFlight delivery record` on the merged pull request.
   When copying groups from a previous build, add only missing external
   groups through the build’s betaGroups relationship. Including an
   automatic internal group in the same request can reject the whole
   batch with HTTP 422. For an [automatic internal group](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/),
   verify both membership and the internal state after processing. The
   external group can be available first. If the internal group has
   `hasAccessToAllBuilds`, recheck membership with a delayed read. Avoid
   retrying the group write or uploading another build for this delay.
   [Build 234](../../../docs/releases/1.0.7-234.md) took about 13 minutes.
7. Delete the superseded packages in `dist/`.

Failures and what they mean:

- `403 FORBIDDEN.REQUIRED_AGREEMENTS_MISSING_OR_EXPIRED` or
  `FORBIDDEN_ERROR.CONTRACT_NOT_VALID`: the account holder must accept a
  required agreement at developer.apple.com/account, and check App Store
  Connect → Business → Agreements if needed. Allow a few minutes for acceptance
  to propagate, then retry API access and only the package validation and
  upload steps; the signed packages do not need rebuilding.
- `422 ENTITY_UNPROCESSABLE.SUBMISSION_LIMIT_REACHED` during Beta App
  Review means the [six submissions in 24 hours](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/)
  limit was reached. When shipping multiple batches, check recent beta
  submission times before promising external availability. Combine small
  changes into a later build if testing can wait. For an existing upload,
  keep the previous build available. Once a slot opens, confirm the target
  is still current and ready, then retry only its beta submission. Check
  the external state separately from group membership.
- `422 ENTITY_UNPROCESSABLE.ANOTHER_BUILD_IN_REVIEW` when submitting a build
  for Beta App Review: another build of the same version and platform is
  still waiting for or in that review, and only one may be. Submit the new
  build once the earlier one is approved or rejected; it keeps its notes and
  groups meanwhile.
- `NSURLError -1005` (a lost connection) or an HTTP 504: a transient network
  failure. The script retries the step once; a second failure means re-running
  the step alone (`script/archive_mas.sh --upload`, for example).
- `iOS 26.5 is not installed` from `xcodebuild`: a slim Xcode download holds
  only the macOS platform. Install the platforms with `xcodebuild
  -downloadPlatform iOS` and `watchOS`.
- `archive_mas.sh: line N failed: <command>`: the script's error trap naming a
  step that failed without a message of its own. Run that command alone to see
  why.
- App Store Connect `90255`, "files that are only readable by the root user":
  a file in the app bundle is owner-only. `sign_app_bundle.sh` sets the
  embedded profiles to mode 644 whatever the source file's mode, and
  `archive_mas.sh --package` stops before building the package when any file
  in the bundle is not world-readable.
- A package step that sits at 0 percent CPU for minutes, with a `SecurityAgent`
  process running, is a keychain dialog asking to let a tool use the installer
  key. `productbuild --sign` raised one; the package is signed with
  `productsign`, which does not. If another tool ever raises it, approve it once
  with Always Allow.
- `Extracted no relevant App Intents symbols` with a successful processor exit:
  const-value extraction is module-scoped. Extract the linked intent-owning
  modules and merge their static metadata, keeping the App Shortcuts provider
  in the primary pass. `extract_app_intents_metadata.py` handles this and
  rejects missing output, stale output, missing Shortcut phrases, and an
  action without a declared authentication policy before signing a package.
  The current Mac payload carries 84 app intents and 10 App Shortcuts; the
  widget carries its configuration plus four actions.
- `altool --build-status` can hang for several minutes on its first call or
  report that `Defaults.properties` could not be opened. Neither is a
  credential failure; stop that process and poll again.
- Never print the secrets file or a process list that shows `altool`'s
  arguments. List variable names only, for example with
  `awk -F= '/^export / {sub(/^export /, "", $1); print $1}' secrets/apple-developer.env`.
  BSD `sed` has no `\s`, so a `sed` substitution meant to strip values can
  match nothing and print the whole line.

## Produce the direct-distribution release

From `apps/apple`, load the App Store Connect team API key used for TestFlight
uploads. The script uses `ASC_KEY_PATH`, `ASC_KEY_ID`, and `ASC_ISSUER_ID` to
submit both the app ZIP and DMG and read their notary logs. It passes the path
to the key file to `notarytool`.

```bash
source ../../secrets/apple-developer.env
unset NOTARY_KEYCHAIN_PROFILE

export APPLE_TEAM_ID="TEAMID"
export CODE_SIGN_IDENTITY="Developer ID Application: Example, Inc. (TEAMID)"
export DEVELOPER_ID_APP_PROVISIONING_PROFILE="$PWD/secrets/profiles/LorvexApple.devid.provisionprofile"
export DEVELOPER_ID_MCP_HOST_PROVISIONING_PROFILE="$PWD/secrets/profiles/LorvexMCPHost.devid.provisionprofile"
export DEVELOPER_ID_WIDGET_PROVISIONING_PROFILE="$PWD/secrets/profiles/LorvexWidgets.devid.provisionprofile"
export LORVEX_ALLOW_DESTRUCTIVE_APP_GROUP_RESET=1
./script/package_dmg.sh
```

To use an existing `notarytool` keychain profile, export
`NOTARY_KEYCHAIN_PROFILE` with its name. An explicit profile takes precedence
over the API key variables.

If duplicate identities share a display name, `CODE_SIGN_IDENTITY` may be the
SHA-1 value from `security find-identity -v -p codesigning`; the script still
proves that it resolves to Developer ID Application and verifies the final team
and authority. In headless automation, unlock the keychain and grant
`/usr/bin/codesign` access to the private key before running. The release path
always uses secure timestamping and never accepts `SIGN_TIMESTAMP=none`.

A submission that fails before Apple answers, such as a connection timeout
while the app is sent to the notary service, ends the script and leaves
`dist/release-evidence/<artifact>` holding only the files written before
notarization. The next run refuses to overwrite that folder. When the folder
holds no `*-notary-submit.json` and no DMG was written, nothing was produced:
move the folder aside and run the script again. A folder that holds an
accepted submission is a produced build and is never replaced; advance the
build number instead.

Publish only the final DMG after its `.sha256` matches and the evidence manifest
contains accepted app and DMG notary logs. Do not upload this DMG to App Store
Connect; use `archive_mas.sh` for that separate channel.

## GitHub Releases

The releases page is the download channel for people who cannot or will not use
the App Store, including DMG users in mainland China. A DMG never updates
itself, so the page has to answer which file is current and what changed. It
lists published DMG builds only. A TestFlight build is not a release: App Store
Connect and the `Build N` commits already record each one, and a notarized DMG
for every build would bury the ones people choose between.

- One release per published DMG build: tag `v<version>+<build>`
  (`v1.0.0+118`), title `Lorvex <version> (<build>)`, created with `--latest`,
  never a pre-release, never left as a draft. The marketing version belongs to
  the App Store's version train and does not move for a DMG; the build number
  tells two DMGs of one version apart.
- The website and README point to GitHub's latest release. Keep earlier
  published DMGs and their release pages available for links in release records
  and for comparisons when a tester reports a regression.
- The tag marks the commit the DMG was built from and never moves, so the
  source archive GitHub attaches to a release is the source of its DMG. New
  code that DMG users should get is a new release. Only repackaging the same
  commit (a failed notarization, a signing mistake) replaces a release's DMG in
  place, with `gh release upload <tag> <dmg> <sha256> --clobber`; the notes then
  say it was repackaged.
- Every release carries the same two asset names, `Lorvex-macOS-arm64.dmg` and
  `Lorvex-macOS-arm64.dmg.sha256`. `package_dmg.sh` writes
  `Lorvex-macOS-<version>+<build>-arm64.dmg`; rename both files when uploading.
- The notes, in English, keep the shape of the existing release: install
  steps, the Mac and macOS requirement, what changed since the previous
  release, the language count, and the SHA-256 the download must print.
- `script/github_release.py` does the mechanical part. `notes <build>` prints a
  skeleton of the notes with the DMG's SHA-256 and the build source commit
  filled in and a marked place for what changed. Keep the matching
  `dist/release-evidence/<DMG stem>/` directory with the image. The packager
  records its starting Git commit and the final image checksum in
  `release-evidence.json` or, for read-only verification, `build-source.json`.
  For older images without either receipt, supply the independently verified
  full SHA with `--source-commit` to both commands. `publish <build> notes.md`
  checks the DMG (its checksum file, Gatekeeper's notarization verdict, its
  staple), refuses notes that still hold the marker or miss the checksum or the
  commit, renames the two assets, and creates the release at the build's commit
  with `--latest`. It reads back the public release and checks the SHA-256 of
  both uploaded assets. Rerunning with an existing tag and matching published
  assets verifies the release and returns its URL. New releases must have a
  higher build number than the current latest release. Git and GitHub CLI
  operations target the repository configured as `origin` for both fetch and
  push. Run one publisher per repository at a time because the latest pointer
  is shared across checkouts. A draft or mismatched release requires
  inspection. `--dry-run` runs the preflight and changes nothing. Notes paths
  are resolved relative to the invoking shell before GitHub commands run from
  the repo root.
- Keep the page current: cut a release after each batch of changes DMG users
  would notice (a crash or data fix, a feature people asked for, a new set of
  languages), not per TestFlight build, and never leave the page more than a
  few builds behind the newest VALID one. Package a build that has processed
  VALID in App Store Connect and passed the full suites.

- After publishing the GitHub release, refresh the website in its separate
  `site` checkout with `python3 scripts/release-facts.py --write`. The script
  reads the release tag and public US App Store listing independently. Add a
  translated changelog summary for a new marketing version, then build, commit,
  push the site branch and run `scripts/deploy.sh`. The site verifier checks the
  rendered pages against the tagged app and listing before publication.

## Standing maintenance

Check these at the start of a maintenance session. Dates are absolute.

- **TestFlight builds expire 90 days after upload.** Check the newest
  [TestFlight delivery record](https://github.com/boyugou/lorvex/issues?q=is%3Apr+is%3Amerged+%22TestFlight+delivery+record%22+in%3Acomments+sort%3Aupdated-desc)
  for each platform. Confirm the build number and expiration against App Store Connect before relying on a date.
  The prior [build 256 record](../../../docs/releases/1.0.8-256.md) lists March 25, 2027.
  Allow two weeks before the earliest active expiry for distribution and Beta App Review.
- **Signing material.** The Apple Distribution and Mac installer certificates,
  and every iOS and Mac App Store profile that embeds them, expire on
  2027-07-23. The current Developer ID Application certificate expires on
  2031-03-07; its direct distribution profiles expire on 2044-07-19, but a
  longer-lived profile does not extend its signing certificate's validity.
  Renew the first set by 2027-07-01. `script/doctor.sh --release` lists the
  expiry of the identities and profiles it checks.
- **Toolchain.** Release with the newest Xcode 27.x that App Store Connect
  accepts; Apple has raised the minimum SDK for uploads in the spring in recent
  years. After an Xcode update, run `script/verify_swift.sh --core` and one
  `validate` before the next release.
- **Dependencies.** Each quarter, review the pinned packages in the tracked
  `Package.resolved` files (`swift package update` in `apps/apple` and
  `apps/apple/core`), read what changed in anything that moved, run the full
  suites, and commit the new pins. The Xcode project has its own lock,
  `Config/XcodeGen/Package.resolved`: generate a fresh project
  (`xcodegen --spec Config/XcodeGen/project.yml --project <dir> --project-root
  apps/apple`), run `xcodebuild -resolvePackageDependencies -project
  <dir>/LorvexAppleNative.xcodeproj -scheme LorvexMobileApp`, copy the
  `core/Package.resolved` it rewrote over the Xcode lock, and `git checkout
  core/Package.resolved`; then `script/ios_sim_build.sh` builds from the pinned
  lock. Also read the security advisories of each package
  (`gh api repos/<owner>/<repo>/security-advisories`) and whether the affected
  code is linked into the shipped binaries (`strings` on the build). Last
  review: 2026-10-12, which moved swift-nio from 2.100.0 to 2.104.0 (the
  advisory GHSA-qcc5-f287-vgmq in `NIOWebSocket` is fixed in 2.101.0; no shipped
  binary links that decoder), swift-markdown and swift-cmark to 0.9.0,
  swift-collections to 1.7.2, swift-log to 1.16.1, swift-system to 1.8.1,
  swift-atomics to 1.3.1, and eventsource to 1.5.1. swift-collections went to
  1.7.3 later that day. GRDB moved from 6.29.3 to 7.11.1 the
  same day. GRDB 7 begins every write transaction as `BEGIN IMMEDIATE`, which is
  what `LorvexStore` had set by hand with `defaultTransactionKind`, so those two
  lines are gone and the behavior under the shared App Group store is the same.
  The whole app and core suites pass, and the iOS and watchOS simulator builds
  resolve 7.11.1. Watch the next TestFlight build for database lock errors.
- **Crash reports.** A tester who taps Share on TestFlight's "Did Lorvex crash?"
  prompt creates a crash submission whose log App Store Connect keeps; it is the
  only complete crash log a TestFlight build has. `script/testflight_crashes.py <dir>`
  lists them and saves each log (the variable names `ASC_KEY_ID`,
  `ASC_ISSUER_ID`, and `ASC_KEY_PATH` come from `secrets/apple-developer.env`).
  Read the exception and termination lines first: an unfamiliar class is the
  most urgent finding. On 2026-10-12 it showed that a crash with no app open
  was `0xdead10cc` on build 115, a background launch whose refresh held a
  database lock as the process was suspended; builds 129 and later refuse
  database work while the process is suspended
  (`docs/development/ENGINEERING_TRAPS.md`).

  `script/testflight_feedback.py <dir>` lists the feedback testers sent with a
  screenshot and saves the pictures, with the same variables. Both hold private
  content: keep `<dir>` outside the repository.

  A crash nobody shared is still in the device's own diagnostics (Settings, or
  `get_recent_logs` with `include_details` on the Mac). Its `details` name the
  build, the system and the stack of the thread that failed, each frame as
  `binary+offset`. With the dSYM of that build, whose UUID is under `images`:

  ```bash
  atos -arch arm64 -o Lorvex.app.dSYM/Contents/Resources/DWARF/LorvexApple \
    -offset "$(printf 0x%x 110324)"
  ```
- **Validation of record.** The hosted `Apple CI` run on the release commit,
  from a clean checkout on a UTC machine
  (`docs/execution/CI_RELEASE_TRIGGER_POLICY.md`), and on this Mac
  `script/verify_swift.sh --core`, `script/verify_static_gates.sh` and the
  release scripts.
- After publishing the Mac DMG, run
  `gh workflow run mac-release-runtime.yml -f tag='v1.0.2+199'` with the
  published tag. A fresh Apple silicon runner on macOS 15 verifies the
  download, checks Gatekeeper, launches the installed app and verifies its
  widget extension registration.
- On the commit a release is cut from, run
  `gh workflow run ios-minimum-runtime.yml --ref <branch>` and look at the
  screenshots it keeps. It opens the iPhone app's main screens on iOS 18 and
  the Mac app's on macOS 15, the oldest systems they support, and on macOS 26
  (`docs/execution/CI_RELEASE_TRIGGER_POLICY.md`).
