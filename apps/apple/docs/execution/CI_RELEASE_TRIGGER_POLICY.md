# CI and Release Trigger Policy

This document records the current repository truth for the Apple Swift app.
Release packaging workflows are not implemented yet; this file must not imply
that a `Release macOS` or `Release App Store` workflow exists until the
corresponding workflow file lands in `.github/workflows`.

## Current Workflows

| Workflow | Trigger | Scope | Release artifacts |
|---|---|---|---|
| `Apple CI` | Push to `main`, a pull request from a fork, `workflow_dispatch` | Both packages' tests, Apple static verifiers, schema/migration integrity, MCP stdio smoke, the packaged Mac app, the iOS Release link, the iPhone interface tests | No |
| `Mac release on Sequoia` | `workflow_dispatch` with a published release tag | Verify its DMG checksum, signature, notarization, cold launch and widget registration on macOS 15 | Runtime evidence logs |
| `Apps on iOS 18 and macOS 15` | `workflow_dispatch` only (manual), with a choice of app | Build both apps with Xcode 27 and run them on hosted runners: on macOS 15 the iPhone app's main screens on two iPhones and an iPad, and a dozen interface tests on an iPhone, with the oldest iOS 18 runtime there, and on macOS 15 and 26 every workspace, sheet and window of the Mac app over sample data. Fails if an app exits or a test fails | Screenshots |

`Apple CI` (`.github/workflows/apple-ci.yml`) is the whole gate. It verifies and
never releases. It runs by itself on each push to `main` and on a
contributor's pull request; a branch of this repository is judged when it
reaches `main`, or before that by hand:

```bash
gh workflow run apple-ci.yml --ref <branch>
```

A push to `main` lets the running check finish. Only the latest waiting revision runs next. How the gate
fits into a day of work is in
[How we work](../../../../docs/development/WORKFLOW.md).

Its jobs run side by side, each from a clean checkout without a cache. The
times are those of the run of 2026-12-22 on the hosted `xcode-27` runner (three
cores):

| Job | What it runs | Time |
|---|---|---|
| `Gate (tests)` | `script/verify_all.sh tests`: every product built, then the app package's tests | 29 min |
| `Gate (core)` | `script/verify_all.sh core`: the core package's tests | 7 min |
| `Gate (static)` | `script/verify_all.sh static`: the static verifiers and their own tests. Two of them need compiled code and take 11 minutes: the MCP tool manifest and the localized arguments | 14 min |
| `Gate (package)` | `script/verify_all.sh package`: the Mac app staged and its bundle audited, without signing | 13 min |
| `iOS Release link` | `script/verify_mobile_release_link.sh` | 25 min |
| `iPhone app and its tests` | The simulator build that the next job installs | 9 min |
| `iPhone interface tests` | `script/ios_ui_tests.sh --part`, a third of the tests on each of three `macos-26` runners, since the Xcode 27 runner has no simulator | 20 to 42 min a share |

GitHub starts two or three `xcode-27` jobs at a time and the others wait, so
every result but that of the interface tests arrived within 43 minutes of the
run's start. Those tests wait for the simulator build and then for a runner:
their last share ended 86 minutes after the start. One after another, as the gate
ran before, the parts took 80 minutes on 2026-11-23.

The hosted run checks what a developer's Mac cannot: a clean checkout, a
machine whose clock is UTC, and the interface on iOS 26, where a page can behave
differently from the same page on iOS 27. The first passing run needed about fifty tests
fixed that had passed only in the developer's own time zone. Between 00:00 and
08:00 UTC the runner's calendar day is one ahead of the day in
America/Los_Angeles, the time zone many fixtures set; a run in those hours
passed on 2026-12-22.

The workflows leave signing and publication to the release scripts. The
Sequoia check downloads the public DMG and retains diagnostic logs for seven days.

The same workflow compares how fast published builds start, each on a new store,
when `compare` names their tags:

```bash
gh workflow run mac-release-runtime.yml -f tag=v1.0.8+254 -f compare="v1.0.7+252 v1.0.8+254"
```

It prints the time from the start to the first window. Two runners start every build
in two passes. The same build differs by about 0.2 s between runs, so only a larger
difference says something.

The check of the oldest systems (`.github/workflows/ios-minimum-runtime.yml`)
covers iOS 18, which a Mac with Xcode 27 has no runtime for by default, and
macOS 15, which Xcode 27 does not run on. The Mac app also runs on macOS 26.
It catches a launch or a screen that crashes there. A layout fault does not fail the run, so look at the screenshots
it keeps for seven days:

```bash
gh workflow run ios-minimum-runtime.yml --ref <branch>            # both apps
gh workflow run ios-minimum-runtime.yml --ref <branch> -f app=mac # or iphone
gh workflow run ios-minimum-runtime.yml --ref <branch> -f app=mac-tests
gh run download <run id> --name ios-18-iphone-screens --dir <folder> # or -iphone-se-, -ipad-
gh run download <run id> --name macos-15-screens --dir <folder>   # or macos-26-screens
```

`mac-tests` builds the Mac app's tests with Xcode 27 and runs them on macOS 15
and 26. Its first run, on 2026-12-23, found a clock label and a Telugu date that
were wrong only there. A test that draws a view must give macOS 15 a turn of the
run loop after a change: `layoutSubtreeIfNeeded()` alone does not bring the change
to the views there.

`-f locales='["de_DE","ar_EG"]'` runs them in those languages and regions instead of
in English. Such a run fails, since many tests compare English text; read it for a
failure with another cause, such as a wrong day or a number in other digits. The
German and Arabic runs of 2026-12-23 held none.

The file keeps the name it had when it tried the iPhone app alone: a manual run
needs a workflow of that name on `main`.

## Implemented Checks

The `Gate` jobs of `Apple CI` run:

- `swift build` in `apps/apple`
- `swift test` in `apps/apple`
- `swift test` in `apps/apple/core`
- Apple static verifiers for metadata, strategy, build matrix, CloudKit
  readiness, MCP catalog, localization, system entrypoints, core service
  coverage, hotspots, repo hygiene, and user docs
- `script/mcp_stdio_smoke.py` — MCP host stdio round-trip against the Swift core

The static set also includes `script/verify_sync_payload_contract.py`, which
pins field-set changes to an explicit Apple payload-schema version.

The Apple gate also runs the schema-integrity checks over the bundled
`LorvexCore` schema resources: `script/verify_schema_embed.sh` asserts they stay
byte-identical to the `schema/` authority, and `script/verify_migration_ladder.py`
plus `script/verify_schema_freeze.py` enforce the Apple-only migration ladder and
freeze. `script/verify_sync_payload_contract.py` separately enforces the
contiguous Apple wire-field manifest ladder and its released hashes. These are
Apple-only integrity checks.

## Planned Release Workflows

The target release shape is:

- macOS direct distribution: Developer ID signed and notarized `.dmg`
- macOS App Store: App Store signed macOS archive/upload
- iOS/iPadOS/watchOS: App Store Connect archive/upload from the Swift
  Apple targets

Planned artifact labels:

- Signed `.ipa` uploaded to workflow artifacts
- Signed `.ipa` uploaded to App Store Connect
- App Store Connect (App Store signed IPA)
- App Store distribution signed `.ipa` submitted to App Store Connect

Those workflows still need to be implemented. When they land, add protected
GitHub environments, documented tag families, dry-run/artifact/publish modes,
and operator commands in the same commit as the workflow files. Until then,
release operators should use the local scripts in `apps/apple/script/` and the
distribution notes in `apps/apple/docs/DISTRIBUTION.md`.

## Non-Goals

- Commit messages and trailers do not select CI or release scope.
- There is no `ci:full` label behavior in the current workflows.
- There are no current `mac-v*` or `appstore-v*` GitHub release triggers for the
  Apple app.
