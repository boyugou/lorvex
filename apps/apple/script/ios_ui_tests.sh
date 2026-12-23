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
UDID="$(resolve_ios_sim_udid "$DEVICE")" || { echo "no available simulator named '$DEVICE'" >&2; exit 1; }
xcrun simctl bootstatus "$UDID" -b >/dev/null
rm -rf "$OUT/tests.xcresult"
STATUS=0
xcodebuild -xctestrun "$(ls "$DERIVED_DATA"/Build/Products/*.xctestrun | head -1)" \
  -destination "platform=iOS Simulator,id=$UDID" -parallel-testing-enabled NO \
  -resultBundlePath "$OUT/tests.xcresult" "${SELECTION[@]}" \
  test-without-building >"$OUT/tests.log" 2>&1 || STATUS=$?
PASSED="$(grep -cE "^Test Case .* passed \(" "$OUT/tests.log" || true)"
FAILED="$(grep -cE "^Test Case .* failed \(" "$OUT/tests.log" || true)"
grep -E "^Test Case .* failed \(|error:" "$OUT/tests.log" | cut -c1-300 | sort -u || true
echo "interface tests: $PASSED passed, $FAILED failed (log and recording: $OUT)"
# A run that ends before its tests must not read as a pass.
if [[ "$STATUS" -eq 0 && "$PASSED" -eq 0 ]]; then
  echo "no interface test ran" >&2
  exit 1
fi
exit "$STATUS"
