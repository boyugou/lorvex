#!/usr/bin/env bash
# heavy.sh - run a command that keeps a Mac busy for minutes (a build of an app, a
# whole test suite, interface tests) so that the other work on this Mac goes on.
#
# Usage: script/heavy.sh swift test --filter TaskFactsTests
#
# One such command runs at a time on this Mac, whichever checkout or project starts
# it here. A second one waits, and says for what. The command has a low priority and
# JOBS says how many processes a build may use: 4 to 8, by how busy the Mac is, unless
# the caller sets it. The scripts here that build or test start themselves this way.
# On a CI machine this only runs the command.
#
# The owner's other projects have a copy of this script and use the same lock file:
# keep its name. See docs/development/WORKFLOW.md at the repository root.
set -euo pipefail
[[ $# -gt 0 ]] || { echo "usage: heavy.sh <command> [argument...]" >&2; exit 2; }
if [[ "${CI:-}" == true || -n "${HEAVY_LOCK_HELD:-}" ]]; then exec "$@"; fi

# This account's own folder for temporary files, also when a caller has another TMPDIR.
folder="$(getconf DARWIN_USER_TEMP_DIR)"
lock="$folder/heavy-build.lock"
holder="$folder/heavy-build.holder"
export HEAVY_LOCK_HELD=1

# lockf gives the lock back when the command ends, however it ends. -k keeps the file,
# so that everyone waits for the same one.
waited=""
if ! lockf -k -s -t 0 "$lock" true; then
  waited=1
  echo "heavy.sh: waiting for: $(cat "$holder" 2>/dev/null || echo "another heavy command")" >&2
fi
exec lockf -k "$lock" bash -c '
  printf "%s (process %s, since %s)\n" "$2" "$$" "$(date +%H:%M)" > "$1"
  # The wait is over: from here on the command reads the files of its checkout.
  [[ -z "$3" ]] || echo "heavy.sh: started at $(date +%H:%M)" >&2
  shift 3
  if [[ -z "${JOBS:-}" ]]; then
    spare=$(( $(sysctl -n hw.ncpu) - $(sysctl -n vm.loadavg | awk "{ print int(\$2) }") ))
    JOBS=$(( spare < 4 ? 4 : spare > 8 ? 8 : spare ))
  fi
  export JOBS
  exec nice -n 10 "$@"
' heavy "$holder" "$PWD: $*" "$waited" "$@"
