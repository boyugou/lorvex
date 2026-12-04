#!/usr/bin/env bash
# Archives, validates, and uploads one TestFlight build on both store channels
# (iOS with its watch app, and the Mac App Store), then polls App Store Connect
# until both builds are processed.
#
# Usage:
#   script/release_testflight.sh validate [log-dir]
#   script/release_testflight.sh upload [log-dir]
#   script/release_testflight.sh deliver [log-dir]
#   script/release_testflight.sh poll <ios-delivery-id> <mac-delivery-id> [log-dir]
#
# `validate` runs everything `upload` does except the two uploads: both archives,
# their signing, and App Store Connect's own validation of each package. Run it
# whenever the machine, the toolchain, or the signing changed. Both validate
# and upload verify app and extension UUIDs and save dSYM archives in log-dir.
#
# `deliver` uploads the packages that `validate` (or an earlier `upload`) left in
# dist/, without archiving again, so exactly the validated bits reach TestFlight;
# it checks the signed package identity and the validated SHA-256 on both platforms.
#
# RELEASE_CHANNELS=ios (or mac) runs one channel only, so a channel that failed
# can be redone without repeating the one that succeeded.
#
# `upload` runs the two channels in parallel and stops each one at its first
# failing step; it prints the delivery id of every upload that succeeded, which
# is what `poll` takes. A step that fails with a transient network error (a lost
# connection, a 502, 503, or 504) runs once more before its channel gives up.
# Bump the build number first (`script/bump_build.py`) and commit it, so the
# uploaded build matches a commit on main.
#
# Credentials come from `secrets/apple-developer.env` at the repository root,
# which git ignores. Define ASC_KEY_ID, ASC_ISSUER_ID, and ASC_KEY_PATH for API
# authentication, or APPLE_ID and APPLE_PASSWORD (an app-specific password).
# Signing needs APPLE_TEAM_ID, MAS_APP_SIGN_IDENTITY ("Apple Distribution: …"),
# and MAS_INSTALLER_SIGN_IDENTITY ("3rd Party Mac Developer Installer: …"). The Mac
# App Store provisioning profiles are read from `apps/apple/secrets/profiles/`.
# altool reads the password from the environment, so it never appears in `ps`,
# and every log line passes through a filter that masks passwords and email
# addresses.
#
# The schema-freeze tripwire gates archiving; never bypass it for a release.
set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SECRETS="$ROOT_DIR/../../secrets/apple-developer.env"
MODE="${1:-}"

if [[ ! -f "$SECRETS" ]]; then
  echo "release_testflight: $SECRETS is missing" >&2
  exit 2
fi
set -a
# shellcheck disable=SC1090
source "$SECRETS"
set +a
: "${APPLE_TEAM_ID:?APPLE_TEAM_ID is not set}"
source "$ROOT_DIR/script/lib_altool_auth.sh"
configure_altool_auth || exit $?

MASK='s/[a-z]{4}-[a-z]{4}-[a-z]{4}-[a-z]{4}/[redacted]/g; s/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/[email]/g'
cd "$ROOT_DIR" || exit 1
# shellcheck source=script/lib_run_masked.sh
source "$ROOT_DIR/script/lib_run_masked.sh"
source "$ROOT_DIR/script/app_metadata.sh"

delivery_id() {
  grep -Ei 'delivery[- ](uuid|id)"?[[:space:]]*:' "$1" | grep -ioE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' | tail -1
}

# ios_channel <log-dir> <validate|upload|deliver>
ios_channel() {
  local log="$1/ios.log" mode="$2" ipa=dist/ios-archive/LorvexMobileApp-export/LorvexMobileApp.ipa
  : > "$log"
  if [[ "$mode" != "deliver" ]]; then
    run_masked "$log" ./script/archive_ios.sh --scheme LorvexMobileApp --export \
      || { echo "IOS_ARCHIVE_FAILED" >> "$log"; return 1; }
    export LORVEX_RELEASE_SYMBOLS_DIR="$ROOT_DIR/dist/ios-archive/LorvexMobileApp.xcarchive/dSYMs"
    export LORVEX_RELEASE_SYMBOLS_OUTPUT="$1/ios-$MARKETING_VERSION+$BUILD_VERSION-dSYMs.tar.gz"
  fi
  local transfer_log="$log"
  if [[ "$mode" != "validate" ]]; then
    transfer_log="$1/ios_upload.log"
    : > "$transfer_log"
  fi
  run_masked "$transfer_log" python3 ./script/testflight_package.py ios "$mode" "$ipa" "${ALTOOL_AUTH_ARGS[@]}" \
    || { echo "IOS_$(echo "$mode" | tr '[:lower:]' '[:upper:]')_FAILED" >> "$log"; return 1; }
  if [[ "$mode" == "validate" ]]; then
    echo "IOS_VALIDATED" >> "$log"
  else
    echo "IOS_UPLOADED" >> "$log"
  fi
}

# mac_channel <log-dir> <validate|upload|deliver>
mac_channel() {
  local log="$1/mac.log" mode="$2"
  : "${MAS_APP_SIGN_IDENTITY:?MAS_APP_SIGN_IDENTITY is not set}"
  : "${MAS_INSTALLER_SIGN_IDENTITY:?MAS_INSTALLER_SIGN_IDENTITY is not set}"
  : > "$log"
  if [[ "$mode" != "deliver" ]]; then
    run_masked "$log" ./script/archive_mas.sh --package \
      || { echo "MAC_package_FAILED" >> "$log"; return 1; }
    export LORVEX_RELEASE_SYMBOLS_DIR="$ROOT_DIR/.build/release"
    export LORVEX_RELEASE_SYMBOLS_OUTPUT="$1/mac-$MARKETING_VERSION+$BUILD_VERSION-dSYMs.tar.gz"
  fi
  if [[ "$mode" == "validate" ]]; then
    run_masked "$log" ./script/archive_mas.sh --validate \
      || { echo "MAC_validate_FAILED" >> "$log"; return 1; }
    echo "MAC_VALIDATED" >> "$log"
    return 0
  fi
  local action=--upload
  if [[ "$mode" == "upload" ]]; then action=--validate-and-upload; fi
  : > "$1/mac_upload.log"
  run_masked "$1/mac_upload.log" ./script/archive_mas.sh "$action" \
    || { echo "MAC_UPLOAD_FAILED" >> "$log"; return 1; }
  echo "MAC_UPLOADED" >> "$log"
}

case "$MODE" in
  upload|validate|deliver)
    LOG_DIR="${2:-$(mktemp -d)}"
    mkdir -p "$LOG_DIR"
    # RELEASE_CHANNELS="ios" or "mac" runs one channel only, so a channel that
    # failed can be redone without repeating the one that succeeded.
    CHANNELS=" ${RELEASE_CHANNELS:-ios mac} "
    echo "release_testflight: $MODE, logs in $LOG_DIR"
    ios_pid="" mac_pid="" ios_rc=0 mac_rc=0
    if [[ "$CHANNELS" == *" ios "* ]]; then ios_channel "$LOG_DIR" "$MODE" & ios_pid=$!; fi
    if [[ "$CHANNELS" == *" mac "* ]]; then mac_channel "$LOG_DIR" "$MODE" & mac_pid=$!; fi
    if [[ -n "$ios_pid" ]]; then wait "$ios_pid"; ios_rc=$?; fi
    if [[ -n "$mac_pid" ]]; then wait "$mac_pid"; mac_rc=$?; fi
    for channel in ios mac; do
      [[ "$CHANNELS" == *" $channel "* ]] || continue
      rc_name="${channel}_rc"
      if [[ "${!rc_name}" -ne 0 ]]; then
        echo "$channel channel failed; see $LOG_DIR/$channel.log"
      elif [[ "$MODE" == "validate" ]]; then
        echo "$channel channel validated"
      else
        echo "$channel delivery: $(delivery_id "$LOG_DIR/${channel}_upload.log")"
      fi
    done
    [[ $ios_rc -eq 0 && $mac_rc -eq 0 ]]
    ;;
  poll)
    IOS_ID="${2:?ios delivery id}" MAC_ID="${3:?mac delivery id}"
    LOG="${4:-$(mktemp -d)}/poll.log"
    pending=("ios:$IOS_ID" "mac:$MAC_ID")
    # altool's first status call can take minutes or fail once; keep polling.
    for _ in $(seq 1 60); do
      still=()
      for pair in "${pending[@]}"; do
        out=$(xcrun altool --build-status --delivery-id "${pair#*:}" \
          "${ALTOOL_AUTH_ARGS[@]}" --output-format json 2>&1 | sed -E "$MASK")
        status=$(echo "$out" | grep -oE '"import-status" *: *"[A-Z_]+"' | head -1)
        if [[ -z "$status" ]]; then
          # altool's JSON writer crashes on a build that failed processing, which
          # hides the reason; its plain-text report names it.
          text=$(xcrun altool --build-status --delivery-id "${pair#*:}" \
            "${ALTOOL_AUTH_ARGS[@]}" 2>&1 | sed -E "$MASK")
          if grep -q 'IMPORT-STATUS: *FAILED' <<<"$text"; then
            echo "$(date +%H:%M:%S) ${pair%%:*} FAILED" | tee -a "$LOG"
            grep -A3 'PROCESSING-ERRORS' <<<"$text" | tee -a "$LOG"
            exit 1
          fi
        fi
        echo "$(date +%H:%M:%S) ${pair%%:*} $status" | tee -a "$LOG"
        echo "$status" | grep -qE '"(VALID|BETA_INTERNAL_TESTING)"' || still+=("$pair")
      done
      [[ ${#still[@]} -eq 0 ]] && { echo "both builds processed"; exit 0; }
      pending=("${still[@]}")
      sleep 30
    done
    echo "release_testflight: builds still processing after 30 minutes" >&2
    exit 1
    ;;
  *)
    sed -n '2,10p' "$0" >&2
    exit 2
    ;;
esac
