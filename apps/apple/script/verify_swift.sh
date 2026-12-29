#!/usr/bin/env bash
# verify_swift.sh - builds every target and test target, compiles the string catalogs
# into the resource bundles, and runs the Swift suite. While working, run the tests of
# what changed; the whole suite runs on every push (docs/development/WORKFLOW.md at the
# repository root) and here before a release build.
#
# Usage:
#   script/verify_swift.sh                       build, compile catalogs, run every test
#   script/verify_swift.sh --changed             the tests that name what differs from
#                                                `main` (script/changed_suites.py)
#   script/verify_swift.sh --filter MobileHabit  extra arguments go to `swift test`
#   script/verify_swift.sh --core                also run the core package's own suite
#
# Why not `swift build && swift test`: the native SwiftPM build system
# (`--build-system native`) copies the string catalogs without compiling them, so
# about thirty localization tests fail on a plain run. Swift Build, the default in
# Xcode 27, compiles them itself. The compile step is idempotent, so this script is
# correct under either system.
#
# It starts no app and reads or writes no Lorvex data. The exit status is the first
# failing stage's.
set -euo pipefail
# One heavy command at a time on this Mac (script/heavy.sh).
[[ -n "${HEAVY_LOCK_HELD:-}" || "${CI:-}" == true ]] ||
  exec "$(dirname "${BASH_SOURCE[0]}")/heavy.sh" "${BASH_SOURCE[0]}" "$@"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

RUN_CORE=0
if [[ "${1:-}" == "--core" ]]; then
  RUN_CORE=1
  shift
fi
if [[ "${1:-}" == "--changed" ]]; then
  shift
  CHANGED="$(./script/changed_suites.py)"
  if [[ -z "$CHANGED" ]]; then
    echo "verify_swift: no test names what differs from origin/main; building only"
    set -- --filter '^$'
  else
    echo "verify_swift: running $(tr '|' '\n' <<<"$CHANGED" | wc -l | tr -d ' ') suites that name what differs from origin/main"
    set -- --filter "$CHANGED" "$@"
  fi
fi
JOBS="${LORVEX_JOBS:-${JOBS:-4}}"

swift build -j "$JOBS" --build-tests
./script/compile_xcstrings.sh
# Bound concurrently running test cases as well as compiler jobs. Thousands
# of cases competing for the main actor can exhaust a silent push's real deadline.
# Match verify_all.sh for a full run. Filtered runs still honor the caller's selection.
if (( $# == 0 )); then
  swift test --skip-build --no-parallel --filter CalendarAllDayInteractionTests
  set -- --skip CalendarAllDayInteractionTests
fi
swift test --skip-build -j "$JOBS" --experimental-maximum-parallelization-width "$JOBS" "$@"
if (( RUN_CORE )); then
  (cd core && swift test -j "$JOBS")
fi
