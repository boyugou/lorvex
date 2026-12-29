# How we work

Lorvex is developed over a long time, by sessions that share one Mac with the owner's
other projects. Work collects into versions that a person notices, the heavy checks run
on hosted machines, and what has to run on the Mac waits its turn.

## Branches

| Branch | What it holds |
| --- | --- |
| `main` | The latest verified work. Start here and merge here, even when a release is weeks away. |
| `v<version>+<build>` (tag) | The exact source of a public build. Never move a published tag. |
| Short-lived branch | One change. Open its pull request against `main` and remove it after merging. |
| `site`, `gh-pages` | The website (`CLAUDE.md`, "Where things are"). |

- **Bring a piece of work to `main` as soon as it works from end to end**, with its tests,
  its texts and its guides. Start the next piece from the new `main`. On 2026-12-22
  fourteen pull requests were stacked on each other and checked only at the top: a fault
  that `main` already had was found only then, and GitHub reported a conflict that git did
  not have. Two unmerged branches are the most a session keeps.
- Do not merge half of a feature.
- Fetch before you push. If another session was faster, merge `origin/main` and look at
  what it changed.
- Each session works in a worktree of its own,
  `git worktree add ../lorvex-<name> origin/main`, and stays in it from one piece of work
  to the next: with its build folders a rebuild takes about a minute. They also hold several
  gigabytes, so remove the worktree when the session ends.

## What runs where

From `apps/apple`:

| When | What | Where |
| --- | --- | --- |
| While you write | `script/typecheck.py`, and `script/typecheck.py --ios` for the iPhone and its interface tests: whether the changed code compiles | This Mac, without waiting |
| While you work | `script/verify_swift.sh --changed`: the tests that name what you changed | This Mac |
| After a change to a screen | Its captures, and `script/ios_ui_tests.sh <class>` for an iPhone screen that has a test | This Mac |
| Before each push | `script/verify_static_gates.sh` | This Mac |
| Each push to `main` | The whole gate: both test suites, the static checks, the packaged Mac app, the iOS Release link and the iPhone interface tests | Hosted, by itself |
| Before a release build | `script/verify_swift.sh --core`, the whole gate on that commit, and [the release steps](../../apps/apple/docs/release.md) | Both |

- **Push in batches.** Send one finished piece of work at a time. On `main` the running
  gate finishes. Only the newest waiting revision runs after it. Check which commit
  passed before relying on a result, especially when preparing a release.
- **Go on while the gate runs.** Read its result before the next merge. When it fails,
  fix that before anything else.
- **Do not repeat here what the hosted gate does.** The whole suite on this Mac is for a
  release, and for a time without the hosted machines.
- `gh workflow run apple-ci.yml --ref <branch>` runs the gate on a branch before it is
  merged. Do that for a large change.

## Several sessions on one Mac

- **Heavy work goes through one queue.** `script/heavy.sh <command>` runs one heavy command
  at a time on this Mac, whichever checkout or project starts it, with a low priority. A
  command that has to wait says for what, and says when it starts. Until it ends, leave
  the files of its checkout alone. The scripts that build, test or package start
  themselves this way, so call them directly; put `script/heavy.sh` before a bare
  `swift build`, `swift test` or `xcodebuild`.
- **Ask the compiler before you ask for a build.** `script/typecheck.py` checks the changed
  modules in one light process against the modules of an earlier build. It takes about a
  minute, also while another project has the queue, so a build that had to wait does not
  end at a misspelled name. On top of work that was already checked, `--since <commit>`
  leaves out the tests that only the earlier work can break.
- **Give each step that can hang a time limit.** On 2026-12-23 `simctl install` stopped
  answering in a script that had no limit, and it held the queue for 19 minutes.
- **One simulator at a time for each session**, with a name of its own, chosen with
  `LORVEX_SIM_UDID`. Starting two at once took the load average above 200. Shut it down
  afterward.
- **Look at the load before you believe a test that failed on time** (`uptime`). When it is
  above twice the number of processors, run that test again alone.
- **Never stop a process, a simulator or a build this session did not start**, and do not
  empty a cache that others use.

## Tests that hold on a busy machine

- Wait for the result, with a limit, instead of for a fixed time. A fixed wait is too short
  on a busy Mac and wasted on a quiet one.
- An interface test launches `LorvexApp`, which starts it with an empty store. It scrolls to
  a row before it taps it: a list builds only the rows near the screen.
- A failure is the product's or the test's. Look at the recording and the element tree in
  `dist/ui-tests/tests.xcresult` before deciding which. Twelve interface tests failed on
  2026-12-22: eight because of what earlier tests had left behind, two because the tests
  did not scroll, and two because typing one letter into the search field put the keyboard
  away, which had already reached `main`.

## When a version is released

**Merge when ready.** Fetch and integrate verified work into `main` even if nobody
needs a new binary. A local commit, a pushed topic branch or a green pull request
alone leaves the change unavailable to the next developer. Confirm the remote
commit and read its checks. Do not hold up a merge for a release date, signing
credential, beta review or store review.

**TestFlight** gets a build from a verified commit on `main` when there is a
meaningful change to try or the owner asks for one. Record the commit, version,
build and checksums. Confirm both platforms, notes and tester access following
[the release steps](../../apps/apple/docs/release.md#testflight-builds).
A beta does not reset the public release clock or change public downloads.

**Regular public releases** group finished changes that users will notice.
Keep at least three weeks between regular releases. Give the latest feature
a week on `main` with only fixes in the candidate after that. Check the exact
source, review the changed screens and resolve first-use defects before shipping.
Publish the annotated tag at the build commit even when `main` has advanced.
Verify GitHub downloads, Homebrew and the site against the public version.
Handle App Store submissions independently by platform. Leave queued or
active reviews in place unless the owner explicitly authorizes withdrawal.

**An urgent patch** can ship immediately for data loss, unauthorized behavior,
a broken primary workflow affecting many people, or a broken launch or update.
If `main` has unreleased features, branch from the affected release tag, verify
and tag the patch, then bring the fix back to `main`. Never reset the branch.

Replace expiring TestFlight builds in time
([standing maintenance](../../apps/apple/docs/release.md#standing-maintenance)).
