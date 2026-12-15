#!/usr/bin/env bash
# Photograph the Mac main window's inspector while it slides out, which a still
# capture of the tour cannot show. Runs the DEBUG build's
# `LorvexApple --ui-preview -uiPreviewSlideCapture <scenario>` over the seeded
# in-memory store (the production App Group store is never opened). The app
# opens the inspector and closes it four times; before each close it prints
# `LORVEX_SLIDE_READY=<step>` and waits until this script has started a burst
# of window captures, then closes 0, 70, 140 or 210 ms later, so the four
# bursts fall at different points of the slide. After each close settles it
# prints `LORVEX_SLIDE_SETTLED=<step>`, and the settled window is captured too.
# The app never activates; its window comes to the front over other windows,
# so run this when nobody is using the Mac.
#
# Scenarios (`LorvexUIPreviewSlideCapture.swift` describes each): close,
# close-habit, sidebar (a simulated narrow display, where showing the sidebar
# takes the inspector's place), workspace (Habits picked with a task open),
# workspace-rapid (the same pick while the task opens),
# and enter-calendar and enter-reviews (the workspace picked from Today, for
# what its toolbar and header draw as it arrives).
# LORVEX_SLIDE_APP runs another build of the app, such as a copy kept from
# before a change, to compare the two.
#
# Usage: script/ui_slide_capture_macos.sh <outdir> <scenario> [light|dark]
# Requires a debug build first: `swift build -j 4 --product LorvexApple`.
# Output: <outdir>/<scenario>-<round>-<frame>-<appearance>.png, frames 1 to 6
# of each burst, and <outdir>/<scenario>-<round>-end-<appearance>.png; plus
# slide-<scenario>-<appearance>.log. Read the frames of each round in order:
# while the inspector's column narrows it should show its subject, not an
# empty panel.
set -u
OUT="${1:?usage: ui_slide_capture_macos.sh <outdir> <scenario> [light|dark]}"
SCENARIO="${2:?usage: ui_slide_capture_macos.sh <outdir> <scenario> [light|dark]}"
APPEARANCE="${3:-light}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${LORVEX_SLIDE_APP:-$ROOT_DIR/.build/debug/LorvexApple}"
if [[ ! -x "$APP" ]]; then
  echo "missing $APP — run: swift build -j 4 --product LorvexApple" >&2
  exit 1
fi
mkdir -p "$OUT"
LOG="$OUT/slide-$SCENARIO-$APPEARANCE.log"
: > "$LOG"
ACK="$OUT/.ack-slide-$SCENARIO-$APPEARANCE"
rm -rf "$ACK"
mkdir -p "$ACK"

# A burst: the window as fast as screencapture can take it, six times. A failed
# frame is skipped rather than retried, since a retry would land later in the
# slide under an earlier frame's number.
burst() {
  local win="$1" step="$2" frame
  for frame in 1 2 3 4 5 6; do
    screencapture -x -o -l "$win" "$OUT/$step-$frame-$APPEARANCE.png" 2>>"$LOG" || true
  done
}

# The preview process is this script's own child; it is killed by PID, never
# by name, so an installed Lorvex.app is never touched.
FIFO="$OUT/.slide-$SCENARIO-$APPEARANCE.fifo"
rm -f "$FIFO"
mkfifo "$FIFO"
"$APP" --ui-preview -uiPreviewSlideCapture "$SCENARIO" -uiPreviewAppearance "$APPEARANCE" \
  -uiPreviewAckDir "$ACK" -lorvexPreviewNow "${LORVEX_PREVIEW_NOW:-11:20}" >"$FIFO" 2>>"$LOG" &
APP_PID=$!
trap 'kill "$APP_PID" 2>/dev/null; rm -f "$FIFO"; rm -rf "$ACK"' EXIT
exec 3< "$FIFO"
WIN=""
done=false
while IFS= read -r -t 120 line <&3; do
  echo "$line" >> "$LOG"
  case "$line" in
    LORVEX_UI_PREVIEW_WINDOW=*) WIN="${line#*=}"; echo "window=$WIN" ;;
    LORVEX_SLIDE_READY=*)
      STEP="${line#*=}"
      burst "$WIN" "$STEP" &
      BURST=$!
      : > "$ACK/$STEP.ack"
      wait "$BURST"
      echo "captured $STEP" ;;
    LORVEX_SLIDE_SETTLED=*)
      STEP="${line#*=}"
      screencapture -x -o -l "$WIN" "$OUT/$STEP-end-$APPEARANCE.png" 2>>"$LOG" || true
      : > "$ACK/$STEP-end.ack" ;;
    LORVEX_SLIDE_CAPTURE_ERROR=*) echo "the app stopped: ${line#*=}" >&2; break ;;
    LORVEX_SLIDE_CAPTURE_DONE) done=true; break ;;
  esac
done
kill "$APP_PID" 2>/dev/null
wait "$APP_PID" 2>/dev/null
exec 3<&-
if [[ "$done" != true ]]; then
  echo "The slide capture ended without a completion marker. See $LOG" >&2
  exit 1
fi
echo "finished $SCENARIO $APPEARANCE → $OUT"
