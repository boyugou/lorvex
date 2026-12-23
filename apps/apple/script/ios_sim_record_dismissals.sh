#!/usr/bin/env bash
# Record sheets and dialogs closing in the iOS simulator, headlessly: boots the
# simulator without Simulator.app, then for each SheetDismissalRecordingTests
# UI test resets the store, records the screen while the test runs, and tiles
# the frames after each mark the test prints into one image. The app runs its
# animations eight times slower, so a closing sheet spans about 25 frames.
#
# Usage: script/ios_sim_record_dismissals.sh <outdir> [test ...]
#        Tests are the method names in
#        Tests/LorvexMobileUITests/SheetDismissalRecordingTests.swift
#        (testCaptureAdd, testNewListCreateThenDeleteDialog, …); all of them
#        when none is given.
# Writes <outdir>/<test>.mp4 (the recording), <outdir>/<test>.log (xcodebuild),
#        and <outdir>/<test>-<mark>.png: 24 frames, 4 a second, from half a
#        second before the mark, in rows of six.
# Env:   LORVEX_SIM_DEVICE  simulator device name (default: iPhone 17 Pro)
#        LORVEX_SIM_UDID    exact device UDID, overriding the name lookup
#        LORVEX_XCODE_JOBS  xcodebuild -jobs (default: 4)
set -euo pipefail
# One heavy command at a time on this Mac (script/heavy.sh).
[[ -n "${HEAVY_LOCK_HELD:-}" || "${CI:-}" == true ]] ||
  exec "$(dirname "${BASH_SOURCE[0]}")/heavy.sh" "${BASH_SOURCE[0]}" "$@"
OUT="${1:?usage: ios_sim_record_dismissals.sh <outdir> [test ...]}"
shift
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE=com.lorvex.apple
DEVICE="${LORVEX_SIM_DEVICE:-iPhone 17 Pro}"
JOBS="${LORVEX_XCODE_JOBS:-4}"
PROJECT_DIR="$ROOT_DIR/dist/xcode-LorvexMobileApp"
PROJECT_PATH="$PROJECT_DIR/LorvexAppleNative.xcodeproj"
DERIVED_DATA="$ROOT_DIR/dist/DerivedData-LorvexMobileApp"
CLASS=SheetDismissalRecordingTests
TESTS=("$@")
if [[ ${#TESTS[@]} -eq 0 ]]; then
  while IFS= read -r test; do TESTS+=("$test"); done < <(
    sed -nE 's/^  func (test[A-Za-z]+)\(\).*/\1/p' "$ROOT_DIR/Tests/LorvexMobileUITests/$CLASS.swift")
fi
command -v ffmpeg >/dev/null || { echo "ffmpeg is required to tile the frames" >&2; exit 1; }
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
cd "$ROOT_DIR"
source script/lib_xcode_package_lock.sh
source script/lib_ios_sim_device.sh
UDID="$(resolve_ios_sim_udid "$DEVICE")" || { echo "no available simulator named '$DEVICE'" >&2; exit 1; }
mkdir -p "$PROJECT_DIR"
xcodegen --spec "$ROOT_DIR/Config/XcodeGen/project.yml" --project "$PROJECT_DIR" --project-root "$ROOT_DIR" --quiet
seed_xcode_package_lock "$ROOT_DIR" "$PROJECT_PATH"

xcrun simctl boot "$UDID" >/dev/null 2>&1 || true
xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1 || sleep 8
require_ios_sim_launch "$UDID" || exit 1
xcrun simctl ui "$UDID" appearance light >/dev/null 2>&1
xcrun simctl ui "$UDID" content_size large >/dev/null 2>&1

XCODEBUILD=(xcodebuild -project "$PROJECT_PATH" -scheme LorvexMobileUITests
  -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath "$DERIVED_DATA"
  -parallel-testing-enabled NO "${XCODE_PINNED_RESOLUTION_FLAGS[@]}")
"${XCODEBUILD[@]}" -jobs "$JOBS" build-for-testing >"$OUT/build.log" 2>&1 \
  || { echo "build failed; see $OUT/build.log" >&2; tail -20 "$OUT/build.log" >&2; exit 1; }

FAILED=0
for test in "${TESTS[@]}"; do
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  clear_ios_sim_seeded_store "$UDID" "$BUNDLE"
  video="$OUT/$test.mp4"
  rm -f "$video"
  started="$(date +%s)"
  xcrun simctl io "$UDID" recordVideo --codec=h264 --force "$video" >/dev/null 2>&1 &
  recorder=$!
  set +e
  "${XCODEBUILD[@]}" -only-testing:"LorvexMobileUITests/$CLASS/$test" test-without-building \
    >"$OUT/$test.log" 2>&1
  status=$?
  set -e
  kill -INT "$recorder" 2>/dev/null || true
  wait "$recorder" 2>/dev/null || true
  if [[ "$status" -ne 0 ]]; then
    FAILED=1
    echo "$test: xcodebuild exited $status; see $OUT/$test.log" >&2
  fi
  # The recording starts within a second of `started`; the tile window opens
  # half a second before each mark to cover that.
  # A test that failed before its mark prints none; grep then exits 1.
  { LC_ALL=C grep -ao 'DISMISSAL_MARK [a-z]* [0-9.]*' "$OUT/$test.log" || true; } | sort -u \
    | while read -r _ mark at; do
      offset="$(awk -v at="$at" -v t0="$started" 'BEGIN { o = at - t0 - 0.5; print (o > 0 ? o : 0) }')"
      ffmpeg -nostdin -loglevel error -y -ss "$offset" -t 6 -i "$video" \
        -vf "fps=4,scale=240:-1,tile=6x4:padding=4:color=gray" -frames:v 1 "$OUT/$test-$mark.png"
      echo "$test $mark → $OUT/$test-$mark.png"
    done
done
xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true
exit "$FAILED"
