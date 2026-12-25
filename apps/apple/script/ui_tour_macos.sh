#!/usr/bin/env bash
# Capture every macOS workspace of the DEBUG build as PNGs without activating
# the app or stealing focus. Runs `LorvexApple --ui-preview -uiPreviewTour`,
# which renders the real main window over a seeded in-memory core (the
# production App Group store is never opened), then screenshots the window
# by its window number at each `LORVEX_UI_PREVIEW_STOP=<workspace>` marker.
# The tour holds each workspace on screen until this script acknowledges the
# stop, so a settle loop that runs longer than the app's own dwell time can
# never photograph the next workspace under the previous one's name.
#
# Usage: script/ui_tour_macos.sh <light|dark> <outdir>
# The tour seeds the day the preview's assistant planned (-uiPreviewPlannedDay):
# today's briefing and two timed tasks, 9:45 and 10:55. The product-day clock
# is pinned to LORVEX_PREVIEW_NOW (default 11:20, when the first task's time
# has passed and the second's is running) so the captures read the same at any
# hour. LORVEX_TOUR_EXTRA_ARGS appends launch arguments, e.g.
# `-uiPreviewUntimed` to seed the same day without its times, the state of
# anyone who never schedules, or `-lorvexPreviewDayState <state>` to open Today
# in a state the seeded day never reaches: `empty` (nothing listed, nothing
# done, no meetings), `allDone` (every listed task done; pair it with
# LORVEX_PREVIEW_NOW=17:45, after the day's meetings, for the done sentence),
# or `overbooked` (more estimated work than free time), or `-uiPreviewEmptyStore`
# to open every workspace on an empty store, as someone sees the app before
# adding anything (tasks-example previews an unsaved line and stops that
# need a task, habit, or list are skipped), or
# `-lorvexSeedStressData` to add the layout-stress content (very long titles and
# list names, ten tags, a 25-item checklist, overlapping, all-day and overnight
# events, a crowded day, long habit and memory text) on top of the seeded day.
# It adds the stops tasks-inspector-tags, tasks-inspector-checklist,
# tasks-inspector-dependencies, tasks-inspector-notes, and habits-inspector-long, and points the list
# stops (tasks-list, list-window, palette-jump, sheet-editList) at the list with
# the very long name. `-uiPreviewDumpAX` prints the accessibility tree that
# VoiceOver reads at every stop, between `AXDUMP STOP <name>` and `AXDUMP END
# <name>` lines in the log: one `AXDUMP E` line per element with its depth,
# frame, role, label, value, help text, identifier, and actions. It needs the
# terminal that runs this script to be trusted for Accessibility; otherwise
# each stop logs one `AXDUMP SKIPPED` line. `-uiPreviewWindowSize 1000x600`
# sizes the main window in points (default 1440x900, never larger than the
# roomiest display). 1000x600 is the two-column content minimum on a wide
# Mac. The toolbar adds to the height. Below 1320 points the inspector
# takes the sidebar’s place. Each LORVEX_UI_PREVIEW_SIZE line reports the main
# window frame, usable layout and live minimum at that stop.
# -uiPreviewSearchMiss <word> limits the tour to a search in a list, All
# Tasks, Calendar, Review and Memory. Choose a word absent from the seed.
# -uiPreviewBehindDesktop keeps the tour behind the desktop during capture.
# -uiPreviewScreenWidth 900 simulates the width policy of a portrait Mac.
# -uiPreviewSetupOnly captures the two first-launch pages.
# -uiPreviewTasksOnly limits the tour to task lists and inspectors.
# -uiPreviewReviewsOnly captures the week, a linked entry, and today.
# -uiPreviewHabitsOnly limits a run to Habits and its inspectors. With stress
# data it also captures habits-history at the bottom of the habit board.
# -uiPreviewMemoryOnly shows Memory, a deep search match and an open editor.
# -uiPreviewCalendarOnly limits a run to Calendar and its detail stops.
# -uiPreviewPaletteOnly limits a run to the places a line is typed: Quick
# Capture (also on many details, a long title, and with the title kept), the
# menu bar field, Today's quick-add, and the command palette, with four stops
# of its own (palette-launcher, palette-sentence, palette-none, palette-long)
# and then as the real sheet while its text changes (palette-sheet-0 to -4).
# The log names the sheet's frame at each of those stops; it has to stay put.
# LORVEX_TOUR_LAST_STOP=<stop> ends the tour once that stop is captured, for a
# quick look at the first few stops while working on one surface: the tour
# opens on today, today-suggestion and today-event.
# Requires a debug build first: `swift build -j 4 --product LorvexApple`.
# Output: <outdir>/<workspace>-<appearance>.png for today, today-suggestion
# (Today with suggested times waiting above its task list), today-event (a
# timed event from Today's schedule open in the inspector), tasks,
# today-selection and tasks-selection (multi-select),
# tasks-inspector, tasks-inspector-completed (the task finished last),
# tasks-inspector-waiting (a task that waits on an unfinished
# one, so its Start is unavailable), tasks-inspector-assistant (a task the
# assistant handed back, with its reply), tasks-list (Tasks scoped to the first list
# that is not the Inbox), tasks-search (Tasks searched for a word the notes
# hold, where the rows quote the notes), lists, calendar, calendar-day,
# calendar-month, calendar-rail (the week with the Unplanned Tasks rail open),
# calendar-rail-event and calendar-rail-restored (an event takes the same pane,
# then closing it restores the rail),
# calendar-task and calendar-event (the week with a timed task, or a timed
# event, open: its block selected and its resize grips drawn),
# calendar-search (the toolbar search over the grid, listing the matches by
# day) and calendar-search-open (the first match open in the inspector), habits,
# habits-inspector and habits-inspector-open (a habit done today and one
# still open), reviews, reviews-weekly, reviews-linked-day (a dated journal
# link opened from the weekly digest), memory, settings-<category> for
# each Settings category (general, permissions, calendar, cloudSync, mcpHost,
# data, diagnostics; the Settings window in its own window), and, each in a
# window of its own: menubar and menubar-week (the menu bar panel on Today
# and on Next 7 Days), menubar-capture (the panel with a capture line typed,
# its recognized details shown under the field), quick-capture (the Quick
# Capture window with a capture line typed) and quick-capture-done (the same
# window once the line is written, naming the list it landed in), list-window (a detached
# list window, on the list tasks-list scopes to), assistant-activity (the
# window that lists what assistants did; -event and -batch have such an entry
# opened), palette-jump and
# palette-search, palette-notes and palette-habits (the command palette on a
# list's name, on a word that names no destination, on a word only the notes
# hold, and on a word that tasks, a habit and events share),
# palette-capture (the palette on a capture line with details, where the
# New Task row names the task and its details),
# task-editor-doOn, task-editor-due,
# task-editor-estimate, task-editor-repeat, task-editor-reminders,
# task-editor-tags, and task-editor-dependencies (the task detail's field popovers, on a task that
# waits on another), habits-inspector-fields (a habit with ten weeks of
# history, reminders, and a goal), habit-editor-repeat, habit-editor-reminder,
# and habit-editor-goal
# (that habit's field popovers), sheet-createList, sheet-editList, and
# sheet-createHabit (the list and habit create sheets and the list edit
# sheet), sheet-createEvent and sheet-editEvent (the calendar event forms),
# and setup-welcome and setup-cloudSync (the first-run sheet's pages); plus
# tour-<appearance>.log. `-uiPreviewCalendarOffer` shows the Calendar page's
# offer to bring in the system calendar.
set -u
APPEARANCE="${1:-light}"
OUT="${2:?usage: ui_tour_macos.sh <light|dark> <outdir>}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT_DIR/.build/debug/LorvexApple"
if [[ ! -x "$APP" ]]; then
  echo "missing $APP — run: swift build -j 4 --product LorvexApple" >&2
  exit 1
fi
mkdir -p "$OUT"
LOG="$OUT/tour-$APPEARANCE.log"
: > "$LOG"
# Acknowledgement drop box for the stop handshake. Recreated each run: a stale
# ack from an earlier round would release a stop before it was photographed.
ACK="$OUT/.ack-$APPEARANCE"
rm -rf "$ACK"
mkdir -p "$ACK"

# The preview process is our own child; kill it by PID, never by name, so the
# owner's installed Lorvex.app is never touched.
# One screenshot attempt, retried: screencapture fails intermittently when it is
# called in quick succession, and silently dropping a workspace from the round
# is worse than taking a moment longer.
shoot() {
  local win="$1" dest="$2" try
  for try in 1 2 3 4; do
    if screencapture -x -o -l "$win" "$dest" 2>>"$LOG" && [[ -s "$dest" ]]; then
      return 0
    fi
    /bin/sleep 0.4
  done
  echo "warning: could not capture window $win for $(basename "$dest")" | tee -a "$LOG" >&2
  return 1
}

# A workspace can still be settling when its marker arrives: under load SwiftUI
# layout and insertion animations run past the app's own settle delay, and a
# half-laid-out frame is indistinguishable from a layout bug when the capture is
# reviewed later. Shoot until two consecutive frames are identical, so every PNG
# kept is a settled one.
capture_settled() {
  local win="$1" dest="$2" prev="$2.prev" attempt=0
  shoot "$win" "$dest" || return 1
  while (( attempt < 4 )); do
    mv "$dest" "$prev"
    if ! shoot "$win" "$dest"; then
      mv "$prev" "$dest"
      return 0
    fi
    if cmp -s "$prev" "$dest"; then
      rm -f "$prev"
      return 0
    fi
    attempt=$((attempt + 1))
  done
  rm -f "$prev"
  echo "warning: $(basename "$dest") never settled after $attempt recaptures" >&2
  return 0
}


# Launch as a real background job and stream its markers through a FIFO. With
# `exec 3< <(...)` the shell's `$!` does not name the substituted process, so the
# kill below silently hit nothing and every run left a preview app alive with an
# ordered-front window on the user's desktop. A background job's `$!` is exact,
# and the trap kills it even when the script exits early.
FIFO="$OUT/.tour-$APPEARANCE.fifo"
rm -f "$FIFO"
mkfifo "$FIFO"
# shellcheck disable=SC2086  # LORVEX_TOUR_EXTRA_ARGS is a space-separated argument list.
"$APP" --ui-preview -uiPreviewPlannedDay -uiPreviewTour \
  -uiPreviewAppearance "$APPEARANCE" -uiPreviewAckDir "$ACK" -lorvexPreviewNow "${LORVEX_PREVIEW_NOW:-11:20}" \
  ${LORVEX_TOUR_EXTRA_ARGS:-} >"$FIFO" 2>>"$LOG" &
APP_PID=$!
echo "Tour launched pid=$APP_PID" >> "$LOG"
trap 'kill "$APP_PID" 2>/dev/null; rm -f "$FIFO"; rm -rf "$ACK"' EXIT
exec 3< "$FIFO"
WIN=""
STOP="launch"
tour_done=false
capture_failed=false
while IFS= read -r -t 120 line <&3; do
  echo "$line" >> "$LOG"
  case "$line" in
    LORVEX_UI_PREVIEW_WINDOW=*) WIN="${line#*=}"; echo "window=$WIN" ;;
    LORVEX_UI_PREVIEW_STOP=*)
      STOP="${line#*=}"
      if [[ -z "$WIN" || "$WIN" == "-1" ]] || ! capture_settled "$WIN" "$OUT/$STOP-$APPEARANCE.png"; then
        echo "Missing capture for $STOP (window=$WIN)" | tee -a "$LOG" >&2
        capture_failed=true
      else
        echo "captured $STOP"
      fi
      : > "$ACK/$STOP.ack"
      if [[ -n "${LORVEX_TOUR_LAST_STOP:-}" && "$STOP" == "$LORVEX_TOUR_LAST_STOP" ]]; then
        tour_done=true
        echo "stopped after $STOP"
        break
      fi ;;
    LORVEX_UI_PREVIEW_TOUR_DONE) tour_done=true; echo "tour done"; break ;;
  esac
done
# A run that went quiet with the app still alive is stuck somewhere: keep its
# main-thread stack, which is the only evidence once the process is killed.
if [[ "$tour_done" != true ]] && kill -0 "$APP_PID" 2>/dev/null; then
  echo "Preview still alive after 120 seconds without a marker at $STOP" >> "$LOG"
  STUCK="$OUT/tour-$APPEARANCE-stuck.txt"
  sample "$APP_PID" 3 -file "$STUCK" >/dev/null 2>&1 \
    && echo "the app was alive but silent; its stack is in $STUCK" >&2
fi
kill "$APP_PID" 2>/dev/null
wait "$APP_PID" 2>/dev/null
app_status=$?
trap - EXIT
exec 3<&-
rm -f "$FIFO"
rm -rf "$ACK"

if [[ "$tour_done" != true ]]; then
  echo "Tour ended after $STOP without a completion marker (exit=$app_status). See $LOG" | tee -a "$LOG" >&2
  exit 1
fi

if [[ "$capture_failed" == true ]]; then
  echo "Incomplete tour. See $LOG" >&2
  exit 1
fi

# Two byte-identical PNGs mean one capture landed on a workspace that had
# already moved on. Reviewed one at a time the pair looks fine, so the round
# says so itself.
shasum -a 256 "$OUT"/*-"$APPEARANCE".png 2>/dev/null |
  awk '{ name = $2; sub(/.*\//, "", name); names[$1] = names[$1] " " name; count[$1]++ }
       END { for (hash in count) if (count[hash] > 1)
               print "warning: identical captures —" names[hash] }' >&2

echo "finished $APPEARANCE → $OUT"
