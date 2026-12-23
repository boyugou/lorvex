#!/usr/bin/env bash
# Measure how the macOS main window answers its common interactions, without
# activating the app: runs `LorvexApple --ui-preview -uiPreviewFrameProbe
# <scenario>` once per scenario. The app performs the interaction itself in the
# real main window over a seeded in-memory core (the production App Group
# store is never opened) while DebugFrameProbe measures its main thread.
#
# Usage: script/macos_responsiveness.sh [--no-build] <outdir> [scenario ...]
#        A scenario is `<name>[:<workspace>]`: workspaces, sidebar, inspector,
#        complete, capture, or lists, on today (the default) or tasks, as
#        LorvexUIPreviewFrameProbe.swift describes them. Without any, it runs
#        workspaces, then sidebar, inspector, complete and capture on today
#        and on tasks.
#        The app is built with DEBUG and the Swift optimizer on (-O), into its
#        own build folder, so the preview mode exists and the views run at a
#        release build's speed. --no-build reuses that folder's last build.
# Writes <outdir>/frames.txt: one line per step and one `total` per scenario,
#        `FRAMEPROBE|<scenario>:<workspace>|<step>|response_ms=…|busy_ms=…|worst_busy_ms=…|long_busy=…|frames=…|late_frames=…|worst_frame_ms=…|hz=…|visible=<0|1>`
#        (DebugFrameProbe documents each figure), <outdir>/run.log, and for
#        `lists` <outdir>/shown.txt, one `LISTPROBE|<step>|shown_ms=…` line per
#        list opened.
# Prints one summary line per scenario and kind of step: the median and the
#        worst of each figure over the step's repeats.
# Keep the window uncovered while it runs: a covered window gets no frames,
#        which the lines report as visible=0 and the script as a failure. The
#        main-thread figures stay valid for a window that other windows
#        cover, but not on a locked screen, which covers every window and
#        whose runs give no usable figures (docs/development/VERIFICATION.md).
# Env:   LORVEX_JOBS                    compiler jobs (default: 4)
#        LORVEX_RESPONSIVENESS_BUILD    build folder (default: dist/SwiftPM-LorvexApple-optimized)
#        LORVEX_RESPONSIVENESS_ARGS     extra launch arguments, e.g. -lorvexSeedStressData
set -euo pipefail
BUILD=1
if [[ "${1:-}" == "--no-build" ]]; then
  BUILD=0
  shift
fi
OUT="${1:?usage: macos_responsiveness.sh [--no-build] <outdir> [scenario ...]}"
shift
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${LORVEX_RESPONSIVENESS_BUILD:-$ROOT_DIR/dist/SwiftPM-LorvexApple-optimized}"
JOBS="${LORVEX_JOBS:-4}"
SCENARIOS=("$@")
if [[ ${#SCENARIOS[@]} -eq 0 ]]; then
  SCENARIOS=(workspaces sidebar inspector complete capture
    sidebar:tasks inspector:tasks complete:tasks capture:tasks)
fi
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
cd "$ROOT_DIR"

if [[ "$BUILD" -eq 1 ]]; then
  script/heavy.sh swift build -c debug -Xswiftc -O --product LorvexApple --scratch-path "$BUILD_DIR" -j "$JOBS"
fi
APP="$(swift build -c debug --scratch-path "$BUILD_DIR" --show-bin-path)/LorvexApple"
if [[ ! -x "$APP" ]]; then
  echo "missing $APP; run without --no-build" >&2
  exit 1
fi

FRAMES="$OUT/frames.txt"
LOG="$OUT/run.log"
: >"$FRAMES"
: >"$OUT/shown.txt"
: >"$LOG"

# The preview process is our own child; kill it by PID, never by name, so the
# owner's installed Lorvex.app is never touched.
APP_PID=""
WATCHDOG_PID=""
cleanup() {
  [[ -n "$WATCHDOG_PID" ]] && pkill -P "$WATCHDOG_PID" 2>/dev/null || true
  [[ -n "$WATCHDOG_PID" ]] && kill "$WATCHDOG_PID" 2>/dev/null || true
  [[ -n "$APP_PID" ]] && kill "$APP_PID" 2>/dev/null || true
}
trap cleanup EXIT

status=0
for scenario in "${SCENARIOS[@]}"; do
  echo "== $scenario" >>"$LOG"
  RUN_OUT="$OUT/.run-$$.txt"
  # shellcheck disable=SC2086  # LORVEX_RESPONSIVENESS_ARGS is a space-separated argument list.
  "$APP" --ui-preview -uiPreviewPlannedDay -uiPreviewAppearance light \
    -lorvexPreviewNow "${LORVEX_PREVIEW_NOW:-11:20}" -uiPreviewFrameProbe "$scenario" \
    ${LORVEX_RESPONSIVENESS_ARGS:-} >"$RUN_OUT" 2>>"$LOG" &
  APP_PID=$!
  # A run takes under a minute; one that hangs must not hold the script. The
  # watchdog's output is detached and its sleep is stopped with it, so neither
  # keeps a pipe on this script open after the run.
  ( sleep 120; kill "$APP_PID" 2>/dev/null ) >/dev/null 2>&1 &
  WATCHDOG_PID=$!
  wait "$APP_PID" 2>/dev/null || true
  pkill -P "$WATCHDOG_PID" 2>/dev/null || true
  kill "$WATCHDOG_PID" 2>/dev/null || true
  wait "$WATCHDOG_PID" 2>/dev/null || true
  APP_PID=""
  WATCHDOG_PID=""
  cat "$RUN_OUT" >>"$LOG"
  grep '^FRAMEPROBE|' "$RUN_OUT" >>"$FRAMES" || true
  grep '^LISTPROBE|' "$RUN_OUT" >>"$OUT/shown.txt" || true
  if ! grep -q '^LORVEX_FRAME_PROBE_DONE$' "$RUN_OUT" || grep -q '^LORVEX_FRAME_PROBE_ERROR' "$RUN_OUT"; then
    echo "$scenario did not finish; see $LOG" >&2
    status=1
  fi
  rm -f "$RUN_OUT"
done

# One line per scenario and kind of step ("calendar.2" and "calendar.3" are
# the kind "calendar"). The first round is each workspace's first visit in the
# process (Today's excepted: the window opened on it), so it is summarized
# apart from the rest.
awk -F'|' '
  function field(name,   i, pair) {
    for (i = 4; i <= NF; i++) { split($i, pair, "="); if (pair[1] == name) return pair[2] + 0 }
    return 0
  }
  function median(key,   n, i, j, tmp, sorted) {
    n = count[key]
    for (i = 1; i <= n; i++) sorted[i] = values[key, i]
    for (i = 2; i <= n; i++) for (j = i; j > 1 && sorted[j - 1] > sorted[j]; j--) {
      tmp = sorted[j]; sorted[j] = sorted[j - 1]; sorted[j - 1] = tmp
    }
    return n % 2 ? sorted[(n + 1) / 2] : (sorted[n / 2] + sorted[n / 2 + 1]) / 2
  }
  function add(key, value) {
    values[key, ++count[key]] = value
    if (!(key in worst) || value > worst[key]) worst[key] = value
  }
  $1 == "FRAMEPROBE" && $3 != "total" {
    split($3, part, ".")
    kind = part[1]
    if ($2 ~ /^workspaces:/) kind = kind (part[2] == 1 ? " (first round)" : " (later rounds)")
    group = $2 "|" kind
    if (!(group in seen)) { seen[group] = 1; order[++groups] = group }
    add(group "|response", field("response_ms"))
    add(group "|busy", field("busy_ms"))
    add(group "|worst_busy", field("worst_busy_ms"))
    add(group "|long_busy", field("long_busy"))
    add(group "|late", field("late_frames"))
    add(group "|worst_frame", field("worst_frame_ms"))
    hz[group] = field("hz")
  }
  END {
    for (g = 1; g <= groups; g++) {
      group = order[g]
      split(group, name, "|")
      printf "%-18s %-26s n=%d  response %.0f ms (worst %.0f)  busy %.0f ms  longest stretch %.0f ms (worst %.0f)  stretches over a frame %.0f  late frames %.0f (worst %.0f)  longest frame gap %.0f ms (worst %.0f)  at %.0f Hz\n",
        name[1], name[2], count[group "|busy"],
        median(group "|response"), worst[group "|response"], median(group "|busy"),
        median(group "|worst_busy"), worst[group "|worst_busy"], median(group "|long_busy"),
        median(group "|late"), worst[group "|late"],
        median(group "|worst_frame"), worst[group "|worst_frame"], hz[group]
    }
  }' "$FRAMES"

if grep -q 'visible=0$' "$FRAMES"; then
  echo "the window was covered during a run, so its frame figures are not valid; see $FRAMES" >&2
  status=1
fi
echo "$(grep -c '^FRAMEPROBE' "$FRAMES" || true) frame probe lines → $FRAMES"
exit "$status"
