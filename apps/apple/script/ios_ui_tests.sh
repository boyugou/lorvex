#!/usr/bin/env bash
# Run the iPhone interface tests, headlessly: builds the app and its tests, boots a
# simulator without Simulator.app and lists the tests that failed. Every test starts
# with an empty store (Tests/LorvexMobileUITests/LorvexApp.swift), so any choice of
# tests can run, in any order.
#
# Usage: script/ios_ui_tests.sh [class[/test] ...]
#        script/ios_ui_tests.sh TaskPlanningTests ReviewRecentDayTests/testWriteYesterdayAndReturnToToday
#        script/ios_ui_tests.sh --build-only
#        script/ios_ui_tests.sh --part 2/3
#        The second of three shares of about the same number of tests, for machines
#        that run them side by side.
#        With no argument, every test that checks behavior. The classes that measure,
#        record or change the simulator's own settings have scripts of their own.
# Env:   LORVEX_SIM_DEVICE     simulator device name (default: iPhone 17 Pro)
#        LORVEX_SIM_UDID       exact device UDID, overriding the name lookup
#        LORVEX_XCODE_JOBS     xcodebuild -jobs (default: heavy.sh chooses)
#        LORVEX_UI_SKIP_BUILD  1 to run what an earlier call built
#        LORVEX_UI_STALL_SECONDS  how long the run may print nothing before it is
#                              stopped (default: 480)
# On a hosted runner a failed test runs once more: one element query there has taken
# as long as a whole wait. A test that needed the second run is named as a warning.
# Writes dist/ui-tests/tests.log and dist/ui-tests/tests.xcresult, which holds the
#        screen recording and the element tree of each failure.
set -euo pipefail
# One heavy command at a time on this Mac (script/heavy.sh).
[[ -n "${HEAVY_LOCK_HELD:-}" || "${CI:-}" == true ]] ||
  exec "$(dirname "${BASH_SOURCE[0]}")/heavy.sh" "${BASH_SOURCE[0]}" "$@"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
source script/lib_xcode_package_lock.sh
source script/lib_ios_sim_device.sh
DEVICE="${LORVEX_SIM_DEVICE:-iPhone 17 Pro}"
JOBS="${LORVEX_XCODE_JOBS:-${JOBS:-4}}"
PROJECT_DIR="$ROOT_DIR/dist/xcode-LorvexMobileApp"
PROJECT_PATH="$PROJECT_DIR/LorvexAppleNative.xcodeproj"
DERIVED_DATA="$ROOT_DIR/dist/DerivedData-LorvexMobileApp"
OUT="$ROOT_DIR/dist/ui-tests"
OTHER_CLASSES=(
  AccessibilityAuditTests CaptureVoiceOverTests HomeScreenQuickActionTests
  ResponsivenessTests SheetDismissalRecordingTests
)
mkdir -p "$OUT" "$PROJECT_DIR"
BUILD_ONLY=0
if [[ "${1:-}" == --build-only ]]; then BUILD_ONLY=1; shift; fi
if [[ "${1:-}" == --part ]]; then
  CLASSES="$(python3 script/ui_test_part.py "${2:?--part needs a share such as 2/3}" "${OTHER_CLASSES[@]}")"
  shift 2
  # Class names hold no spaces.
  # shellcheck disable=SC2086
  set -- $CLASSES "$@"
fi

if [[ "${LORVEX_UI_SKIP_BUILD:-}" != 1 ]]; then
  xcodegen --spec "$ROOT_DIR/Config/XcodeGen/project.yml" --project "$PROJECT_DIR" \
    --project-root "$ROOT_DIR" --quiet
  seed_xcode_package_lock "$ROOT_DIR" "$PROJECT_PATH"
  xcodebuild -project "$PROJECT_PATH" -scheme LorvexMobileUITests \
    -destination "generic/platform=iOS Simulator" -derivedDataPath "$DERIVED_DATA" \
    -jobs "$JOBS" "${XCODE_PINNED_RESOLUTION_FLAGS[@]}" ARCHS=arm64 \
    build-for-testing >"$OUT/build.log" 2>&1 || {
    grep -E "error:|FAILED" "$OUT/build.log" | sort -u | head -20 >&2
    exit 1
  }
fi
(( BUILD_ONLY )) && exit 0

SELECTION=()
if (( $# )); then
  for name in "$@"; do SELECTION+=("-only-testing:LorvexMobileUITests/$name"); done
else
  for name in "${OTHER_CLASSES[@]}"; do SELECTION+=("-skip-testing:LorvexMobileUITests/$name"); done
fi
STARTED="$(date '+%Y-%m-%d %H:%M:%S')"
UDID="$(resolve_ios_sim_udid "$DEVICE")" || { echo "no available simulator named '$DEVICE'" >&2; exit 1; }
AGAIN=()
[[ "${CI:-}" != true ]] || AGAIN=(-retry-tests-on-failure -test-iterations 2)
STALL_SECONDS="${LORVEX_UI_STALL_SECONDS:-480}"
STALLED=124
TESTS_PID=""
trap '[[ -z "$TESTS_PID" ]] || kill "$TESTS_PID" 2>/dev/null || true' EXIT

# Every step of a test prints a line. A simulator can also leave the test process
# suspended at its launch, and the run would then wait, and hold the machine's
# one heavy place, for good.
run_tests() {
  local size last="" quiet=0
  rm -rf "$OUT/tests.xcresult"
  : >"$OUT/tests.log"
  xcrun simctl bootstatus "$UDID" -b >/dev/null || return 1
  require_ios_sim_launch "$UDID" || return 1
  xcodebuild -xctestrun "$(ls "$DERIVED_DATA"/Build/Products/*.xctestrun | head -1)" \
    -destination "platform=iOS Simulator,id=$UDID" -parallel-testing-enabled NO \
    -resultBundlePath "$OUT/tests.xcresult" "${SELECTION[@]}" ${AGAIN[@]+"${AGAIN[@]}"} \
    test-without-building >"$OUT/tests.log" 2>&1 &
  TESTS_PID=$!
  while kill -0 "$TESTS_PID" 2>/dev/null; do
    sleep 2
    size="$(stat -f %z "$OUT/tests.log")"
    if [[ "$size" != "$last" ]]; then
      last="$size"
      quiet=0
    elif (( (quiet += 2) >= STALL_SECONDS )); then
      echo "the interface tests printed nothing for $STALL_SECONDS s; stopping them" >&2
      kill "$TESTS_PID" 2>/dev/null || true
      wait "$TESTS_PID" 2>/dev/null || true
      TESTS_PID=""
      return "$STALLED"
    fi
  done
  local status=0
  wait "$TESTS_PID" || status=$?
  TESTS_PID=""
  return "$status"
}

STATUS=0
run_tests || STATUS=$?
if [[ "$STATUS" -eq "$STALLED" ]] && {
  ! grep -q "^Test Case .* started" "$OUT/tests.log" ||
    { [[ "${CI:-}" == true ]] && python3 script/ui_test_startup.py "$OUT/tests.log"; }
}; then
  echo "::warning::Simulator stalled before the first interaction. Restarting once." >&2
  mv "$OUT/tests.log" "$OUT/before-restart.log"
  if [[ -d "$OUT/tests.xcresult" ]]; then
    mv "$OUT/tests.xcresult" "$OUT/before-restart.xcresult"
  fi
  xcrun simctl shutdown "$UDID" || true
  STATUS=0
  run_tests || STATUS=$?
fi
# The app reports counts and timestamps only. Diagnostics must never
# change the verdict or extend the time allowed to find the task.
if grep -q 'SystemSearchTests testTaskIsFoundInSystemSearchAndOpens.* started' "$OUT/tests.log"; then
  xcrun simctl spawn "$UDID" log show --style compact --start "$STARTED" \
    --predicate 'subsystem == "com.lorvex.search-test"' | tee -a "$OUT/tests.log" || true
fi
ended() { sed -nE "s/^Test Case '-\[[^.]*\.(.*)\]' $1 \(.*/\1/p" "$OUT/tests.log" | sort -u; }
PASSED="$(ended passed | wc -l | tr -d ' ')"
FAILED="$(comm -13 <(ended passed) <(ended failed) | wc -l | tr -d ' ')"
SKIPPED="$(ended skipped | wc -l | tr -d ' ')"
grep -E "^Test Case .* failed \(|error:" "$OUT/tests.log" | cut -c1-300 | sort -u || true
comm -12 <(ended passed) <(ended failed) | sed 's/^/::warning title=Interface test passed on its second run::/'
ended skipped | sed 's/^/::notice title=Interface test skipped::/'
echo "interface tests: $PASSED passed, $FAILED failed, $SKIPPED skipped (log and recording: $OUT)"
# A run that ends before its tests must not read as a pass.
if [[ "$STATUS" -eq 0 && "$PASSED" -eq 0 ]]; then
  echo "no interface test ran" >&2
  exit 1
fi
exit "$STATUS"
